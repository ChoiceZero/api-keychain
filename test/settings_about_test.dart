import 'package:api_keychain/src/backup_platform.dart';
import 'package:api_keychain/src/ui/settings_screen.dart';
import 'package:api_keychain/src/vault/vault_controller.dart';
import 'package:api_keychain/src/vault/vault_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late VaultController vault;

  Future<void> openSettings(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    vault = VaultController(MemoryVaultStorage());
    await vault.init();
    addTearDown(vault.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          vault: vault,
          backup: BackupPlatform(
            authenticate: (_) async => DeviceAuthResult.verified,
            saveFile: (_, _) async => true,
            pickFile: () async => null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('About shows the app name, version and source code link', (
    tester,
  ) async {
    await openSettings(tester);
    expect(find.text('API Keychain'), findsOneWidget);
    // Tests run without --dart-define=APP_VERSION, like local builds.
    expect(find.text('Development build'), findsOneWidget);
    expect(find.text('github.com/ChoiceZero/api-keychain'), findsOneWidget);
  });

  testWidgets('a source code link that cannot open says so', (tester) async {
    await openSettings(tester);
    // Tests have no url_launcher plugin, so opening the link fails.
    await tester.tap(find.text('Source code'));
    // The plugin call fails on a real platform channel, outside fake time.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(
      find.text("Couldn't open https://github.com/ChoiceZero/api-keychain"),
      findsOneWidget,
    );
  });

  testWidgets('About opens the open-source licenses', (tester) async {
    await openSettings(tester);
    await tester.tap(find.text('Open-source licenses'));
    await tester.pumpAndSettle();
    expect(find.byType(LicensePage), findsOneWidget);
  });
}
