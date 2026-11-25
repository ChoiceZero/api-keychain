import 'dart:convert';
import 'dart:typed_data';

import 'package:api_keychain/src/app.dart';
import 'package:api_keychain/src/backup_platform.dart';
import 'package:api_keychain/src/vault/api_key_entry.dart';
import 'package:api_keychain/src/vault/vault_controller.dart';
import 'package:api_keychain/src/vault/vault_crypto.dart';
import 'package:api_keychain/src/vault/vault_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const fastKdf = KdfParams(memoryKiB: 64, iterations: 1, parallelism: 1);
const master = 'Master-pass-42';
const exportPass = 'Export-pass-77';

class FakeBackup {
  DeviceAuthResult authResult = DeviceAuthResult.verified;
  int authCalls = 0;
  Uint8List? saved;
  String? savedName;
  Uint8List? toPick;

  late final platform = BackupPlatform(
    authenticate: (_) async {
      authCalls++;
      return authResult;
    },
    saveFile: (name, bytes) async {
      savedName = name;
      saved = bytes;
      return true;
    },
    pickFile: () async => toPick,
  );
}

void main() {
  late VaultController vault;
  late FakeBackup backup;

  Future<void> openSettings(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    vault = VaultController(MemoryVaultStorage(), kdfParams: fastKdf);
    await vault.init();
    await tester.settle(() async {
      await vault.create(master);
      await vault.upsert(
        ApiKeyEntry.create(name: 'Prod', secret: 'sk-live-TOP-SECRET-1'),
      );
      await vault.upsert(ApiKeyEntry.create(name: 'Dev', secret: 'sk-dev-2'));
    });
    backup = FakeBackup();
    await tester.pumpWidget(
      ApiKeychainApp(controller: vault, backup: backup.platform),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
  }

  void backupTest(String name, Future<void> Function(WidgetTester) body) =>
      testWidgets(name, (tester) async {
        await openSettings(tester);
        await body(tester);
        vault.dispose();
      });

  Finder field(String label) => find.widgetWithText(TextField, label);
  Finder button(String label) => find.widgetWithText(FilledButton, label);
  bool enabled(WidgetTester tester, Finder f) =>
      tester.widget<FilledButton>(f).onPressed != null;

  backupTest('export stops if the system check is cancelled', (tester) async {
    backup.authResult = DeviceAuthResult.cancelled;
    await tester.tap(find.text('Export encrypted backup'));
    await tester.pumpAndSettle();
    expect(backup.authCalls, 1);
    expect(field('Password for this file'), findsNothing);
    expect(find.text('Confirm it’s you'), findsNothing);
    expect(backup.saved, isNull);
  });

  backupTest('export needs the system check and an acknowledged warning', (
    tester,
  ) async {
    await tester.tap(find.text('Export encrypted backup'));
    await tester.pumpAndSettle();
    expect(backup.authCalls, 1);
    expect(find.text('This file contains all 2 keys'), findsOneWidget);
    expect(find.textContaining('no limit on attempts'), findsOneWidget);

    await tester.enterText(field('Password for this file'), exportPass);
    await tester.enterText(field('Confirm password'), exportPass);
    await tester.pump();
    expect(enabled(tester, button('Export')), isFalse);

    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    expect(enabled(tester, button('Export')), isTrue);
    await tester.tap(button('Export'));
    await tester.pumpUntil(() => backup.saved != null);
    await tester.pumpAndSettle();

    expect(backup.savedName, matches(RegExp(r'^api-keychain-export-.*\.akv$')));
    final contents = utf8.decode(backup.saved!);
    expect(contents, isNot(contains('TOP-SECRET')));
    final read = await tester.settle(
      () => vault.readExport(contents, exportPass),
    );
    expect(read.map((e) => e.name), ['Dev', 'Prod']);
    expect(find.textContaining('Exported 2 keys'), findsOneWidget);
  });

  backupTest('without a system check, export asks for the master password', (
    tester,
  ) async {
    backup.authResult = DeviceAuthResult.unavailable;
    await tester.tap(find.text('Export encrypted backup'));
    await tester.pumpAndSettle();
    expect(find.text('Confirm it’s you'), findsOneWidget);

    await tester.enterText(field('Master password'), 'not-the-password');
    await tester.pump();
    await tester.tap(button('Continue'));
    await tester.pumpUntil(
      () => find.text('Wrong password').evaluate().isNotEmpty,
    );
    expect(field('Password for this file'), findsNothing);

    await tester.enterText(field('Master password'), master);
    await tester.pump();
    await tester.tap(button('Continue'));
    await tester.pumpUntil(
      () => field('Password for this file').evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    expect(find.text('Confirm it’s you'), findsNothing);
  });

  backupTest('import merges an export after its password', (tester) async {
    final other = VaultController(MemoryVaultStorage(), kdfParams: fastKdf);
    await other.init();
    final file = await tester.settle(() async {
      await other.create('other-master');
      await other.upsert(ApiKeyEntry.create(name: 'Staging', secret: 'sk-s'));
      return other.exportEntries(exportPass);
    });
    other.dispose();
    backup.toPick = Uint8List.fromList(utf8.encode(file));

    await tester.tap(find.text('Import backup'));
    await tester.pumpAndSettle();
    await tester.enterText(field('File password'), 'wrong-pass');
    await tester.pump();
    await tester.tap(button('Open'));
    await tester.pumpUntil(
      () => find.text('Wrong password').evaluate().isNotEmpty,
    );

    await tester.enterText(field('File password'), exportPass);
    await tester.pump();
    await tester.tap(button('Open'));
    await tester.pumpUntil(
      () => find.text('Import 1 key?').evaluate().isNotEmpty,
    );
    expect(
      find.textContaining('Nothing in your vault will be deleted'),
      findsOneWidget,
    );
    expect(vault.entries, hasLength(2));

    await tester.tap(button('Import'));
    await tester.pumpUntil(() => vault.entries.length == 3);
    await tester.pumpAndSettle();
    expect(vault.entries.map((e) => e.name), ['Dev', 'Prod', 'Staging']);
    expect(find.textContaining('Imported 1 key: 1 new'), findsOneWidget);
    expect(backup.authCalls, 0, reason: 'import is not gated');
  });

  backupTest('import rejects files that are not exports', (tester) async {
    backup.toPick = Uint8List.fromList(utf8.encode('{"hello": "world"}'));
    await tester.tap(find.text('Import backup'));
    await tester.pumpAndSettle();
    expect(
      find.text('That file is not an API Keychain export.'),
      findsOneWidget,
    );
    expect(field('File password'), findsNothing);
  });
}

extension on WidgetTester {
  /// Runs [body] to completion under fake time.
  Future<T> settle<T>(Future<T> Function() body) async {
    late T value;
    var done = false;
    body().then((v) {
      value = v;
      done = true;
    });
    await pumpUntil(() => done);
    return value;
  }

  /// Advances fake time until [done] holds (Argon2 yields via timers).
  Future<void> pumpUntil(bool Function() done) async {
    for (var i = 0; i < 500 && !done(); i++) {
      await pump(const Duration(milliseconds: 20));
    }
    expect(done(), isTrue, reason: 'condition not reached');
  }
}
