import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Thrown when the master password is wrong (or the key wrapper was altered).
class WrongPasswordException implements Exception {
  const WrongPasswordException();
  @override
  String toString() => 'WrongPasswordException';
}

/// Thrown when the vault file is malformed, from an unknown version, or its
/// encrypted payload fails authentication.
class VaultFormatException implements Exception {
  const VaultFormatException(this.message);
  final String message;
  @override
  String toString() => 'VaultFormatException: $message';
}

/// Argon2id parameters. Stored in the vault file so they can be raised later
/// without breaking existing vaults.
class KdfParams {
  const KdfParams({
    required this.memoryKiB,
    required this.iterations,
    required this.parallelism,
  });

  /// RFC 9106's memory-constrained profile (m=64 MiB, t=3), with p=1 because
  /// the pure-Dart implementation runs single-threaded. Unlock takes ~0.35 s
  /// on a desktop CPU; expect a few times that on phones.
  static const recommended = KdfParams(
    memoryKiB: 65536,
    iterations: 3,
    parallelism: 1,
  );

  final int memoryKiB;
  final int iterations;
  final int parallelism;

  Map<String, Object> toJson() => {
    'alg': 'argon2id',
    'memoryKiB': memoryKiB,
    'iterations': iterations,
    'parallelism': parallelism,
  };

  static KdfParams fromJson(Map<String, dynamic> json) {
    if (json['alg'] != 'argon2id') {
      throw VaultFormatException('Unsupported KDF ${json['alg']}');
    }
    final params = KdfParams(
      memoryKiB: json['memoryKiB'] as int,
      iterations: json['iterations'] as int,
      parallelism: json['parallelism'] as int,
    );
    // Refuse absurd values so a crafted file cannot hang or OOM the app.
    if (params.memoryKiB < 8 * params.parallelism ||
        params.memoryKiB > 1024 * 1024 ||
        params.iterations < 1 ||
        params.iterations > 64 ||
        params.parallelism < 1 ||
        params.parallelism > 16) {
      throw const VaultFormatException('KDF parameters out of range');
    }
    return params;
  }
}

/// An unlocked vault: the data-encryption key plus the (non-secret) header
/// needed to write the file back out.
class VaultSession {
  VaultSession._(this._dek, this._kdf, this._salt, this._wrappedKey);

  final SecretKey _dek;
  final KdfParams _kdf;
  final List<int> _salt;
  final SecretBox _wrappedKey;
}

/// Encrypted vault file format, version 1.
///
/// ```text
/// password ──Argon2id(salt)──▶ KEK ──AES-256-GCM──▶ wrappedKey (DEK)
///                                      DEK ──AES-256-GCM──▶ payload (JSON)
/// ```
///
/// A random data-encryption key (DEK) encrypts the payload; the DEK itself is
/// wrapped by a key-encryption key (KEK) derived from the master password.
/// Changing the password only re-wraps the DEK, and future unlock methods
/// (biometrics, recovery key, cloud devices) can add more wrappers of the
/// same DEK. The whole file is opaque ciphertext plus public parameters, so it
/// can be synced to untrusted storage as-is.
class VaultCrypto {
  VaultCrypto._();

  static const formatId = 'api-keychain-vault';
  static const formatVersion = 1;

  static final _aead = AesGcm.with256bits();
  static const _wrapAad = 'api-keychain:v1:dek';

  static List<int> _payloadAad(int revision) =>
      utf8.encode('api-keychain:v1:payload:$revision');

  static Future<SecretKey> _deriveKek(
    String password,
    List<int> salt,
    KdfParams params,
  ) {
    final argon = Argon2id(
      parallelism: params.parallelism,
      memory: params.memoryKiB,
      iterations: params.iterations,
      hashLength: 32,
    );
    return argon.deriveKey(
      secretKey: SecretKey(utf8.encode(password)),
      nonce: salt,
    );
  }

  static Future<VaultSession> _newWrapper(
    SecretKey dek,
    String password,
    KdfParams params,
  ) async {
    final salt = SecretKeyData.random(length: 16).bytes;
    final kek = await _deriveKek(password, salt, params);
    final wrapped = await _aead.encrypt(
      await dek.extractBytes(),
      secretKey: kek,
      aad: utf8.encode(_wrapAad),
    );
    return VaultSession._(dek, params, salt, wrapped);
  }

  /// Creates a brand-new vault key protected by [password].
  static Future<VaultSession> create(
    String password, {
    KdfParams params = KdfParams.recommended,
  }) async {
    final dek = await _aead.newSecretKey();
    return _newWrapper(dek, password, params);
  }

  /// Re-wraps the existing DEK under [newPassword] with a fresh salt.
  static Future<VaultSession> rewrap(
    VaultSession session,
    String newPassword, {
    KdfParams params = KdfParams.recommended,
  }) => _newWrapper(session._dek, newPassword, params);

  /// Encrypts [payload] and returns the full vault file contents.
  static Future<String> seal(
    VaultSession session,
    Map<String, dynamic> payload, {
    required int revision,
  }) async {
    final box = await _aead.encrypt(
      utf8.encode(jsonEncode(payload)),
      secretKey: session._dek,
      aad: _payloadAad(revision),
    );
    return const JsonEncoder.withIndent('  ').convert({
      'format': formatId,
      'version': formatVersion,
      'revision': revision,
      'kdf': {...session._kdf.toJson(), 'salt': base64.encode(session._salt)},
      'wrappedKey': _boxToJson(session._wrappedKey),
      'payload': _boxToJson(box),
    });
  }

  /// Decrypts a vault file. Throws [WrongPasswordException] or
  /// [VaultFormatException].
  static Future<OpenedVault> open(String fileContents, String password) async {
    final Map<String, dynamic> json;
    final KdfParams kdf;
    final List<int> salt;
    final SecretBox wrapped;
    final SecretBox payloadBox;
    final int revision;
    try {
      json = jsonDecode(fileContents) as Map<String, dynamic>;
      if (json['format'] != formatId) {
        throw const VaultFormatException('Not an API Keychain vault');
      }
      if (json['version'] != formatVersion) {
        throw VaultFormatException('Unsupported version ${json['version']}');
      }
      revision = json['revision'] as int;
      final kdfJson = json['kdf'] as Map<String, dynamic>;
      kdf = KdfParams.fromJson(kdfJson);
      salt = base64.decode(kdfJson['salt'] as String);
      wrapped = _boxFromJson(json['wrappedKey'] as Map<String, dynamic>);
      payloadBox = _boxFromJson(json['payload'] as Map<String, dynamic>);
    } on VaultFormatException {
      rethrow;
    } catch (_) {
      throw const VaultFormatException('Corrupted vault file');
    }

    final kek = await _deriveKek(password, salt, kdf);
    final List<int> dekBytes;
    try {
      dekBytes = await _aead.decrypt(
        wrapped,
        secretKey: kek,
        aad: utf8.encode(_wrapAad),
      );
    } on SecretBoxAuthenticationError {
      throw const WrongPasswordException();
    }
    final dek = SecretKey(dekBytes);

    final Map<String, dynamic> payload;
    try {
      final clear = await _aead.decrypt(
        payloadBox,
        secretKey: dek,
        aad: _payloadAad(revision),
      );
      payload = jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
    } on SecretBoxAuthenticationError {
      throw const VaultFormatException('Vault data failed integrity check');
    }
    return OpenedVault(
      VaultSession._(dek, kdf, salt, wrapped),
      payload,
      revision,
    );
  }

  static Map<String, String> _boxToJson(SecretBox box) => {
    'nonce': base64.encode(box.nonce),
    'ct': base64.encode(box.cipherText),
    'mac': base64.encode(box.mac.bytes),
  };

  static SecretBox _boxFromJson(Map<String, dynamic> json) => SecretBox(
    Uint8List.fromList(base64.decode(json['ct'] as String)),
    nonce: base64.decode(json['nonce'] as String),
    mac: Mac(base64.decode(json['mac'] as String)),
  );
}

class OpenedVault {
  const OpenedVault(this.session, this.payload, this.revision);
  final VaultSession session;
  final Map<String, dynamic> payload;
  final int revision;
}
