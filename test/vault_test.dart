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

    test('theme color persists and stays set after locking', () async {
      await vault.create('pw-12345');
      expect(vault.themeColor, VaultSettings.systemThemeColor);
      await vault.updateSettings(
        vault.settings.copyWith(themeColor: 0xFF7E57C2),
      );
      expect(vault.themeColor, 0xFF7E57C2);
      vault.lock();
      expect(vault.themeColor, 0xFF7E57C2, reason: 'lock screen keeps it');

      final reopened = VaultController(storage, kdfParams: fastKdf);
      await reopened.init();
      await reopened.unlock('pw-12345');
      expect(reopened.settings.themeColor, 0xFF7E57C2);
      expect(reopened.themeColor, 0xFF7E57C2);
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

    test('export is encrypted under its own password', () async {
      await vault.create('master-pass');
      await vault.upsert(
        ApiKeyEntry.create(name: 'K', secret: 'sk-live-EXPORTED-SECRET'),
      );
      final file = await vault.exportEntries('export-pass');
      expect(file, isNot(contains('EXPORTED-SECRET')));
      expect(
        () => vault.readExport(file, 'master-pass'),
        throwsA(isA<WrongPasswordException>()),
      );
      final read = await vault.readExport(file, 'export-pass');
      expect(read.single.secret, 'sk-live-EXPORTED-SECRET');

      // Changing the master password leaves old exports readable.
      await vault.changePassword('master-pass', 'master-pass-2');
      expect(await vault.readExport(file, 'export-pass'), hasLength(1));
    });

    test('verifyPassword checks the master password', () async {
      await vault.create('master-pass');
      expect(await vault.verifyPassword('master-pass'), isTrue);
      expect(await vault.verifyPassword('master-pas'), isFalse);
      vault.lock();
      expect(() => vault.verifyPassword('master-pass'), throwsStateError);
      expect(() => vault.exportEntries('x' * 8), throwsStateError);
    });

    test(
      'import adds new keys, keeps the newer copy, deletes nothing',
      () async {
        await vault.create('master-pass');
        final shared = ApiKeyEntry.create(name: 'Shared', secret: 'old');
        final stale = ApiKeyEntry.create(name: 'Stale', secret: 'vault-newer');
        final onlyHere = ApiKeyEntry.create(name: 'Only here', secret: 'h');
        await vault.upsert(shared);
        await vault.upsert(onlyHere);

        // The export has a newer "Shared", an older "Stale" and a new key.
        final newerShared = ApiKeyEntry(
          id: shared.id,
          name: 'Shared',
          secret: 'new',
          createdAt: shared.createdAt,
          updatedAt: shared.updatedAt.add(const Duration(minutes: 1)),
        );
        final olderStale = ApiKeyEntry(
          id: stale.id,
          name: 'Stale',
          secret: 'export-older',
          createdAt: stale.createdAt,
          updatedAt: stale.updatedAt.subtract(const Duration(minutes: 1)),
        );
        await vault.upsert(stale);
        final fresh = ApiKeyEntry.create(name: 'Fresh', secret: 'f');
        final incoming = [newerShared, olderStale, fresh];

        final preview = vault.previewImport(incoming);
        expect(vault.entries, hasLength(3), reason: 'preview changes nothing');
        expect((preview.added, preview.updated, preview.unchanged), (1, 1, 1));

        final done = await vault.importEntries(incoming);
        expect((done.added, done.updated, done.unchanged), (1, 1, 1));
        String secretOf(String name) =>
            vault.entries.firstWhere((e) => e.name == name).secret;
        expect(vault.entries, hasLength(4));
        expect(secretOf('Shared'), 'new');
        expect(secretOf('Stale'), 'vault-newer');
        expect(secretOf('Only here'), 'h');
        expect(secretOf('Fresh'), 'f');

        // The merge was saved.
        vault.lock();
        await vault.unlock('master-pass');
        expect(vault.entries, hasLength(4));
      },
    );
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

  group('ApiKeyEntry details', () {
    test('spending limit and dates survive a JSON round trip', () {
      final e = ApiKeyEntry.create(
        name: 'Prod',
        secret: 'sk-1',
        notes: 'Billing team owns it',
        spendingLimit: r'$50 / month',
        expiresAt: DateTime.utc(2027, 3, 12),
        deleteAt: DateTime.utc(2027, 4, 1),
      );
      final back = ApiKeyEntry.fromJson(
        jsonDecode(jsonEncode(e.toJson())) as Map<String, dynamic>,
      );
      expect(back.notes, 'Billing team owns it');
      expect(back.spendingLimit, r'$50 / month');
      expect(back.expiresAt, DateTime.utc(2027, 3, 12));
      expect(back.deleteAt, DateTime.utc(2027, 4, 1));
    });

    test('entries saved before these fields existed still load', () {
      final old = ApiKeyEntry.fromJson({
        'id': 'abc',
        'name': 'Old',
        'secret': 's',
        'createdAt': '2026-01-01T00:00:00.000Z',
        'updatedAt': '2026-01-01T00:00:00.000Z',
      });
      expect(old.spendingLimit, '');
      expect(old.expiresAt, isNull);
      expect(old.deleteAt, isNull);
    });

    test('copyWith can set and clear dates', () {
      final e = ApiKeyEntry.create(
        name: 'K',
        secret: 's',
        expiresAt: DateTime.utc(2027, 1, 1),
      );
      expect(e.copyWith(name: 'L').expiresAt, DateTime.utc(2027, 1, 1));
      expect(e.copyWith(expiresAt: () => null).expiresAt, isNull);
      expect(
        e.copyWith(deleteAt: () => DateTime.utc(2027, 2, 2)).deleteAt,
        DateTime.utc(2027, 2, 2),
      );
    });

    test('unknown theme colors fall back to System', () {
      expect(
        VaultSettings.fromJson({'themeColor': 0xFF123456}).themeColor,
        VaultSettings.systemThemeColor,
      );
      expect(VaultSettings.fromJson(null).themeColor, 0);
    });
  });
}
