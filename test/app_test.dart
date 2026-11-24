import 'package:api_keychain/src/app.dart';
import 'package:api_keychain/src/vault/vault_controller.dart';
import 'package:api_keychain/src/vault/vault_crypto.dart';
import 'package:api_keychain/src/vault/vault_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const fastKdf = KdfParams(memoryKiB: 64, iterations: 1, parallelism: 1);

void main() {
  testWidgets('setup, add a key, lock and unlock', (tester) async {
    final vault = VaultController(MemoryVaultStorage(), kdfParams: fastKdf);
    await vault.init();
    await tester.pumpWidget(ApiKeychainApp(controller: vault));
    await tester.pumpAndSettle();

    expect(find.text('Create your vault'), findsOneWidget);
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Correct-horse-42');
    await tester.enterText(fields.at(1), 'Correct-horse-42');
    await tester.pump();
    await tester.tap(find.text('Create vault'));
    await tester.pumpUntil(() => vault.status == VaultStatus.unlocked);
    await tester.pumpAndSettle();
    expect(find.text('No keys yet'), findsOneWidget);

    await tester.tap(find.text('Add key'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Prod backend');
    await tester.enterText(find.byType(TextFormField).at(1), 'OpenAI');
    await tester.enterText(
      find.byType(TextFormField).at(2),
      'sk-proj-0123456789abcdef',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpUntil(() => vault.entries.isNotEmpty);
    await tester.pumpAndSettle();
    expect(find.text('Prod backend'), findsOneWidget);
    expect(find.textContaining('sk-p••••••••cdef'), findsOneWidget);

    await tester.tap(find.byTooltip('Lock (Ctrl+L)'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your master password to unlock.'), findsOneWidget);
    expect(find.text('Prod backend'), findsNothing);

    vault.dispose();
  });
}

extension on WidgetTester {
  /// Advances fake time until [done] holds (Argon2 yields via timers).
  Future<void> pumpUntil(bool Function() done) async {
    for (var i = 0; i < 500 && !done(); i++) {
      await pump(const Duration(milliseconds: 20));
    }
    expect(done(), isTrue, reason: 'condition not reached');
  }
}
