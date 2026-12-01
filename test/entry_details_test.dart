import 'dart:async';
import 'dart:typed_data';

import 'package:api_keychain/src/app.dart';
import 'package:api_keychain/src/backup_platform.dart';
import 'package:api_keychain/src/ui/dates.dart';
import 'package:api_keychain/src/vault/api_key_entry.dart';
import 'package:api_keychain/src/vault/vault_controller.dart';
import 'package:api_keychain/src/vault/vault_crypto.dart';
import 'package:api_keychain/src/vault/vault_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const fastKdf = KdfParams(memoryKiB: 64, iterations: 1, parallelism: 1);
const master = 'Master-pass-42';

/// Holds writes open while [gate] is set, like a slow disk.
class GatedStorage extends MemoryVaultStorage {
  Completer<void>? gate;

  @override
  Future<void> write(String contents) async {
    await gate?.future;
    await super.write(contents);
  }
}

void main() {
  late VaultController vault;
  late GatedStorage storage;
  late DeviceAuthResult authResult;
  late int authCalls;
  late String authReason;

  Future<void> openApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    authResult = DeviceAuthResult.verified;
    authCalls = 0;
    storage = GatedStorage();
    vault = VaultController(storage, kdfParams: fastKdf);
    await vault.init();
    await tester.settle(() async {
      await vault.create(master);
      await vault.upsert(
        ApiKeyEntry.create(
          name: 'Prod',
          service: 'OpenAI',
          secret: 'sk-proj-0123456789abcdef',
          spendingLimit: r'$50 / month',
          expiresAt: today().add(const Duration(days: 3)),
        ),
      );
    });
    await tester.pumpWidget(
      ApiKeychainApp(
        controller: vault,
        backup: BackupPlatform(
          authenticate: (reason) async {
            authCalls++;
            authReason = reason;
            return authResult;
          },
          saveFile: (_, _) async => false,
          pickFile: () async => null as Uint8List?,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  void detailsTest(String name, Future<void> Function(WidgetTester) body) =>
      testWidgets(name, (tester) async {
        await openApp(tester);
        await body(tester);
        vault.dispose();
      });

  Finder editButton() => find.byTooltip('Edit');

  detailsTest('long-pressing a key shows its details', (tester) async {
    expect(find.textContaining('Expires in 3 days'), findsOneWidget);
    await tester.longPress(find.text('Prod'));
    await tester.pumpAndSettle();

    expect(find.text('Key details'), findsOneWidget);
    expect(find.text(r'$50 / month'), findsOneWidget);
    expect(find.textContaining('in 3 days'), findsWidgets);
    expect(find.text('Not set'), findsNWidgets(2), reason: 'delete, notes');
    expect(find.textContaining('0123456789'), findsNothing);
    expect(
      tester
          .widget<FloatingActionButton>(find.byType(FloatingActionButton))
          .shape,
      isA<CircleBorder>(),
    );
    expect(authCalls, 0, reason: 'viewing is not gated');
  });

  detailsTest('editing needs the device check', (tester) async {
    await tester.longPress(find.text('Prod'));
    await tester.pumpAndSettle();

    authResult = DeviceAuthResult.cancelled;
    await tester.tap(editButton());
    await tester.pumpAndSettle();
    expect(authCalls, 1);
    expect(authReason, contains('edit “Prod”'));
    expect(find.text('Edit key'), findsNothing);

    authResult = DeviceAuthResult.verified;
    await tester.tap(editButton());
    await tester.pumpAndSettle();
    expect(find.text('Edit key'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Spending limit (optional)'),
      r'$200 / month',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Notes (optional)'),
      'Owned by billing',
    );
    await tester.tap(find.byTooltip('Clear Expires'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    // Back on the details page, showing the saved values.
    expect(find.text('Key details'), findsOneWidget);
    expect(find.text(r'$200 / month'), findsOneWidget);
    expect(find.text('Owned by billing'), findsOneWidget);
    final saved = vault.entries.single;
    expect(saved.spendingLimit, r'$200 / month');
    expect(saved.notes, 'Owned by billing');
    expect(saved.expiresAt, isNull);
  });

  detailsTest('without a device check, editing asks for the master password', (
    tester,
  ) async {
    authResult = DeviceAuthResult.unavailable;
    await tester.longPress(find.text('Prod'));
    await tester.pumpAndSettle();
    await tester.tap(editButton());
    await tester.pumpAndSettle();
    expect(find.textContaining('master password to edit'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Master password'),
      'wrong-password',
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
    await tester.pumpUntil(
      () => find.text('Wrong password').evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    expect(find.text('Edit key'), findsNothing);

    await tester.enterText(
      find.widgetWithText(TextField, 'Master password'),
      master,
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
    await tester.pumpUntil(() => find.text('Edit key').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(find.text('Edit key'), findsOneWidget);
  });

  detailsTest('deleting from the editor closes the details page', (
    tester,
  ) async {
    await tester.tap(find.text('Prod'));
    await tester.pumpAndSettle();
    await tester.tap(editButton());
    await tester.pumpAndSettle();
    // Unsaved edits must not turn the delete into a "Discard changes?" prompt.
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Notes (optional)'),
      'about to go',
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    // The save takes a few frames to finish.
    storage.gate = Completer();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pump();
    await tester.pump();
    storage.gate!.complete();
    storage.gate = null;
    await tester.pumpAndSettle();
    expect(vault.entries, isEmpty);
    expect(find.text('Discard changes?'), findsNothing);
    expect(find.text('Key details'), findsNothing);
    expect(find.text('No keys yet'), findsOneWidget);
  });

  detailsTest('new keys take the new fields', (tester) async {
    await tester.tap(find.text('Add key'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Stripe live');
    await tester.enterText(find.byType(TextFormField).at(2), 'sk_live_123');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Spending limit (optional)'),
      '€10 / day',
    );
    await tester.tap(find.byIcon(Icons.auto_delete_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final added = vault.entries.firstWhere((e) => e.name == 'Stripe live');
    expect(added.spendingLimit, '€10 / day');
    expect(added.deleteAt, today());
    expect(added.expiresAt, isNull);
    expect(find.textContaining('Due for deletion'), findsOneWidget);
  });

  detailsTest('picking a theme color recolors the app', (tester) async {
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    final before = Theme.of(
      tester.element(find.text('Theme color')),
    ).colorScheme;

    await tester.tap(find.bySemanticsLabel('Pink theme color'));
    await tester.pumpAndSettle();
    expect(vault.settings.themeColor, 0xFFD81B60);
    final after = Theme.of(
      tester.element(find.text('Theme color')),
    ).colorScheme;
    expect(after.primary, isNot(before.primary));
    expect(
      after.primary,
      ColorScheme.fromSeed(seedColor: const Color(0xFFD81B60)).primary,
    );
  });
}

extension on WidgetTester {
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
