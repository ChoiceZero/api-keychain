import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'backup_platform.dart';
import 'ui/auth_screens.dart';
import 'ui/vault_screen.dart';
import 'vault/api_key_entry.dart';
import 'vault/vault_controller.dart';

/// Used for "System" where the platform has no accent color.
const _fallbackSeed = Color(0xFF0D9488);

class ApiKeychainApp extends StatefulWidget {
  const ApiKeychainApp({super.key, required this.controller, this.backup});

  final VaultController controller;

  /// Defaults to [BackupPlatform.system].
  final BackupPlatform? backup;

  @override
  State<ApiKeychainApp> createState() => _ApiKeychainAppState();
}

class _ApiKeychainAppState extends State<ApiKeychainApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  late final AppLifecycleListener _lifecycle;
  VaultStatus _lastStatus = VaultStatus.loading;
  late int _themeColor = _vault.themeColor;

  VaultController get _vault => widget.controller;

  @override
  void initState() {
    super.initState();
    _vault.addListener(_onVaultChanged);
    _lifecycle = AppLifecycleListener(onResume: _vault.checkAutoLock);
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    _vault.removeListener(_onVaultChanged);
    _lifecycle.dispose();
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    _vault.recordActivity();
    return false;
  }

  void _onVaultChanged() {
    // On lock, drop every screen and dialog that might show decrypted data.
    if (_lastStatus == VaultStatus.unlocked &&
        _vault.status != VaultStatus.unlocked) {
      _navigatorKey.currentState?.popUntil((route) => route.isFirst);
    }
    _lastStatus = _vault.status;
    if (_vault.themeColor != _themeColor) {
      setState(() => _themeColor = _vault.themeColor);
    }
  }

  ThemeData _theme(ColorScheme? dynamicScheme, Brightness brightness) {
    final scheme = _themeColor != VaultSettings.systemThemeColor
        ? ColorScheme.fromSeed(
            seedColor: Color(_themeColor),
            brightness: brightness,
          )
        : dynamicScheme?.harmonized() ??
              ColorScheme.fromSeed(
                seedColor: _fallbackSeed,
                brightness: brightness,
              );
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      visualDensity: VisualDensity.adaptivePlatformDensity,
      inputDecorationTheme: _inputTheme(scheme),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Material 3 filled text fields in rounded containers. The bottom indicator
  /// only shows for focus and errors.
  InputDecorationTheme _inputTheme(ColorScheme scheme) {
    UnderlineInputBorder border([Color? color, double width = 1]) =>
        UnderlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: color == null
              ? BorderSide.none
              : BorderSide(color: color, width: width),
        );

    return InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHighest,
      border: border(),
      enabledBorder: border(),
      disabledBorder: border(),
      focusedBorder: border(scheme.primary, 2),
      errorBorder: border(scheme.error),
      focusedErrorBorder: border(scheme.error, 2),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DynamicColorBuilder(
      builder: (light, dark) => MaterialApp(
        title: 'API Keychain',
        debugShowCheckedModeBanner: false,
        navigatorKey: _navigatorKey,
        theme: _theme(light, Brightness.light),
        darkTheme: _theme(dark, Brightness.dark),
        builder: (context, child) => Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => _vault.recordActivity(),
          child: child,
        ),
        home: ListenableBuilder(
          listenable: _vault,
          builder: (context, _) => AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: switch (_vault.status) {
              VaultStatus.loading => const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              ),
              VaultStatus.noVault => SetupScreen(vault: _vault),
              VaultStatus.locked => UnlockScreen(vault: _vault),
              VaultStatus.unlocked => VaultScreen(
                vault: _vault,
                backup: widget.backup ?? BackupPlatform.system,
              ),
            },
          ),
        ),
      ),
    );
  }
}
