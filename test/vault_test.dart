import 'dart:convert';

import 'package:api_keychain/src/vault/api_key_entry.dart';
import 'package:api_keychain/src/vault/vault_controller.dart';
import 'package:api_keychain/src/vault/vault_crypto.dart';
import 'package:api_keychain/src/vault/vault_storage.dart';
import 'package:flutter_test/flutter_test.dart';

// Cheap KDF so tests run fast. Real vaults use KdfParams.recommended.
const fastKdf = KdfParams(memoryKiB: 64, iterations: 1, parallelism: 1);

void main() {
  group('VaultCrypto', () {
    test('round-trips a payload', () async {
      final session = await VaultCrypto.create('hunter22', params: fastKdf);
      final file = await VaultCrypto.seal(session, {
        'hello': 'world',
      }, revision: 3);
      final opened = await VaultCrypto.open(file, 'hunter22');
      expect(opened.payload, {'hello': 'world'});
      expect(opened.revision, 3);
    });

    test('file never contains the plaintext', () async {
      final session = await VaultCrypto.create('hunter22', params: fastKdf);
      final file = await VaultCrypto.seal(session, {
        'secret': 'sk-live-THIS-SHOULD-NOT-APPEAR',
      }, revision: 1);
      expect(file, isNot(contains('THIS-SHOULD-NOT-APPEAR')));
    });

    test('rejects the wrong password', () async {
      final session = await VaultCrypto.create('hunter22', params: fastKdf);
      final file = await VaultCrypto.seal(session, {}, revision: 1);
      expect(
        () => VaultCrypto.open(file, 'hunter23'),
        throwsA(isA<WrongPasswordException>()),
      );
    });

    test('detects tampered ciphertext', () async {
      final session = await VaultCrypto.create('pw-12345', params: fastKdf);
      final file = await VaultCrypto.seal(session, {'a': 1}, revision: 1);
      final json = jsonDecode(file) as Map<String, dynamic>;
      final ct = base64.decode(json['payload']['ct'] as String);
      ct[0] ^= 0xff;
      json['payload']['ct'] = base64.encode(ct);
      expect(
        () => VaultCrypto.open(jsonEncode(json), 'pw-12345'),
        throwsA(isA<VaultFormatException>()),
      );
    });

    test('detects a rolled-back revision number', () async {
      final session = await VaultCrypto.create('pw-12345', params: fastKdf);
      final file = await VaultCrypto.seal(session, {'a': 1}, revision: 5);
      final json = jsonDecode(file) as Map<String, dynamic>..['revision'] = 4;
      expect(
        () => VaultCrypto.open(jsonEncode(json), 'pw-12345'),
        throwsA(isA<VaultFormatException>()),
      );
    });

    test('rejects malformed files and hostile KDF params', () async {
      expect(
        () => VaultCrypto.open('not json', 'x'),
        throwsA(isA<VaultFormatException>()),
      );
      final session = await VaultCrypto.create('pw-12345', params: fastKdf);
      final file = await VaultCrypto.seal(session, {}, revision: 1);
      final json = jsonDecode(file) as Map<String, dynamic>;
      json['kdf']['memoryKiB'] = 1 << 30;
      expect(
        () => VaultCrypto.open(jsonEncode(json), 'pw-12345'),
        throwsA(isA<VaultFormatException>()),
      );
    });

    test('rewrap changes the password but keeps the data key', () async {
      final session = await VaultCrypto.create('old-pass', params: fastKdf);
      final rewrapped = await VaultCrypto.rewrap(
        session,
        'new-pass',
        params: fastKdf,
      );
      final file = await VaultCrypto.seal(rewrapped, {'k': 'v'}, revision: 2);
      expect((await VaultCrypto.open(file, 'new-pass')).payload, {'k': 'v'});
      expect(
        () => VaultCrypto.open(file, 'old-pass'),
        throwsA(isA<WrongPasswordException>()),
      );
    });
  });

  group('VaultController', () {
    late MemoryVaultStorage storage;
    late VaultController vault;

    setUp(() async {
      storage = MemoryVaultStorage();
      vault = VaultController(storage, kdfParams: fastKdf);
      await vault.init();
    });

    test('create, add, lock, unlock', () async {
      expect(vault.status, VaultStatus.noVault);
      await vault.create('correct horse');
      expect(vault.status, VaultStatus.unlocked);

      await vault.upsert(ApiKeyEntry.create(name: 'Zeta', secret: 'z' * 20));
      await vault.upsert(
        ApiKeyEntry.create(name: 'alpha', secret: 'sk-abc', service: 'OpenAI'),
      );
      expect(vault.entries.map((e) => e.name), ['alpha', 'Zeta']);

      vault.lock();
      expect(vault.status, VaultStatus.locked);
      expect(vault.entries, isEmpty);

      expect(await vault.unlock('wrong'), isFalse);
      expect(vault.status, VaultStatus.locked);

      // A fresh controller reading the same storage sees the saved data.
      final reopened = VaultController(storage, kdfParams: fastKdf);
      await reopened.init();
      expect(reopened.status, VaultStatus.locked);
      expect(await reopened.unlock('correct horse'), isTrue);
      expect(reopened.entries.first.service, 'OpenAI');
    });

    test('edit and delete persist', () async {
      await vault.create('pw-12345');
      final e = ApiKeyEntry.create(name: 'A', secret: 'one');
      await vault.upsert(e);
      await vault.upsert(e.copyWith(secret: 'two'));
      expect(vault.entries.single.secret, 'two');
      await vault.delete(e.id);
      vault.lock();
      await vault.unlock('pw-12345');
      expect(vault.entries, isEmpty);
    });

    test('settings persist and auto-lock fires', () async {
      await vault.create('pw-12345');
      await vault.updateSettings(
        vault.settings.copyWith(autoLockMinutes: 15, clipboardClearSeconds: 60),
      );
      vault.lock();
      await vault.unlock('pw-12345');
      expect(vault.settings.autoLockMinutes, 15);
      expect(vault.settings.clipboardClearSeconds, 60);

      vault.checkAutoLock();
      expect(vault.status, VaultStatus.unlocked);
    });

    test('change password', () async {
      await vault.create('first-pass');
      await vault.upsert(ApiKeyEntry.create(name: 'K', secret: 's'));
      expect(await vault.changePassword('nope', 'second-pass'), isFalse);
      expect(await vault.changePassword('first-pass', 'second-pass'), isTrue);
      vault.lock();
      expect(await vault.unlock('first-pass'), isFalse);
      expect(await vault.unlock('second-pass'), isTrue);
      expect(vault.entries.single.name, 'K');
    });
  });

  test('maskedSecret hides short secrets entirely', () {
    final short = ApiKeyEntry.create(name: 'x', secret: 'abc123');
    expect(short.maskedSecret, isNot(contains('abc')));
    final long = ApiKeyEntry.create(
      name: 'x',
      secret: 'sk-proj-0123456789abcdef',
    );
    expect(long.maskedSecret, startsWith('sk-p'));
    expect(long.maskedSecret, endsWith('cdef'));
    expect(long.maskedSecret, isNot(contains('0123')));
  });
}
