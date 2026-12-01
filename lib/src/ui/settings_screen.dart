import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_info.dart';
import '../backup_platform.dart';
import '../vault/api_key_entry.dart';
import '../vault/vault_controller.dart';
import 'backup_flows.dart';
import 'password_field.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.vault, required this.backup});

  final VaultController vault;
  final BackupPlatform backup;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListenableBuilder(
        listenable: vault,
        builder: (context, _) {
          final s = vault.settings;
          final hasKeys = vault.entries.isNotEmpty;
          return CustomScrollView(
            slivers: [
              const SliverAppBar.large(title: Text('Settings')),
              SliverSafeArea(
                top: false,
                sliver: SliverToBoxAdapter(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _SettingsGroup(
                              title: 'Appearance',
                              children: [
                                _ThemeColorSetting(
                                  selected: s.themeColor,
                                  onChanged: (c) => vault.updateSettings(
                                    s.copyWith(themeColor: c),
                                  ),
                                ),
                              ],
                            ),
                            _SettingsGroup(
                              title: 'Security',
                              children: [
                                _ChoiceSetting(
                                  icon: Icons.timer_outlined,
                                  title: 'Auto-lock',
                                  subtitle: 'Lock after this much inactivity',
                                  choices: VaultSettings.autoLockChoices,
                                  selected: s.autoLockMinutes,
                                  label: (m) => m == 60 ? '1 hour' : '$m min',
                                  onChanged: (m) => vault.updateSettings(
                                    s.copyWith(autoLockMinutes: m),
                                  ),
                                ),
                                _ChoiceSetting(
                                  icon: Icons.content_paste_off_outlined,
                                  title: 'Clear clipboard',
                                  subtitle: 'Wipe a copied key after',
                                  choices: VaultSettings.clipboardChoices,
                                  selected: s.clipboardClearSeconds,
                                  label: (sec) =>
                                      sec >= 60 ? '${sec ~/ 60} min' : '$sec s',
                                  onChanged: (sec) => vault.updateSettings(
                                    s.copyWith(clipboardClearSeconds: sec),
                                  ),
                                ),
                                ListTile(
                                  leading: const _SettingIcon(Icons.password),
                                  title: const Text('Change master password'),
                                  onTap: () => showDialog<void>(
                                    context: context,
                                    builder: (_) =>
                                        _ChangePasswordDialog(vault: vault),
                                  ),
                                ),
                                ListTile(
                                  leading: const _SettingIcon(
                                    Icons.lock_outline,
                                  ),
                                  title: const Text('Lock now'),
                                  onTap: vault.lock,
                                ),
                              ],
                            ),
                            _SettingsGroup(
                              title: 'Backup',
                              children: [
                                ListTile(
                                  enabled: hasKeys,
                                  leading: _SettingIcon(
                                    Icons.file_upload_outlined,
                                    enabled: hasKeys,
                                  ),
                                  title: const Text('Export encrypted backup'),
                                  subtitle: Text(
                                    hasKeys
                                        ? 'Needs your fingerprint, face, '
                                              'screen lock or master password'
                                        : 'No keys to export yet',
                                  ),
                                  onTap: () =>
                                      exportVault(context, vault, backup),
                                ),
                                ListTile(
                                  leading: const _SettingIcon(
                                    Icons.file_download_outlined,
                                  ),
                                  title: const Text('Import backup'),
                                  subtitle: const Text(
                                    'Add keys from an export file. '
                                    'Nothing is deleted.',
                                  ),
                                  onTap: () =>
                                      importVault(context, vault, backup),
                                ),
                              ],
                            ),
                            _SettingsGroup(
                              title: 'Storage',
                              children: [
                                ListTile(
                                  leading: const _SettingIcon(
                                    Icons.folder_outlined,
                                  ),
                                  title: const Text('Vault file'),
                                  subtitle: SelectableText(
                                    vault.storage.description,
                                  ),
                                ),
                                const ListTile(
                                  enabled: false,
                                  leading: _SettingIcon(
                                    Icons.cloud_sync_outlined,
                                    enabled: false,
                                  ),
                                  title: Text('Cloud sync'),
                                  subtitle: Text(
                                    'Coming soon — end-to-end encrypted',
                                  ),
                                ),
                              ],
                            ),
                            _SettingsGroup(
                              title: 'About',
                              children: [
                                const ListTile(
                                  leading: _SettingIcon(Icons.key_outlined),
                                  title: Text(AppInfo.name),
                                  subtitle: Text(AppInfo.versionLabel),
                                ),
                                ListTile(
                                  leading: const _SettingIcon(Icons.code),
                                  title: const Text('Source code'),
                                  subtitle: Text(
                                    AppInfo.repositoryUrl.replaceFirst(
                                      'https://',
                                      '',
                                    ),
                                  ),
                                  trailing: const Icon(Icons.open_in_new),
                                  onTap: () => _openRepository(context),
                                ),
                                const ListTile(
                                  leading: _SettingIcon(Icons.shield_outlined),
                                  title: Text('Encryption'),
                                  subtitle: Text(
                                    'AES-256-GCM. Key derived from your master '
                                    'password with Argon2id. Nothing leaves '
                                    'this device unless you export it.',
                                  ),
                                ),
                                ListTile(
                                  leading: const _SettingIcon(
                                    Icons.description_outlined,
                                  ),
                                  title: const Text('Open-source licenses'),
                                  onTap: () => showLicensePage(
                                    context: context,
                                    applicationName: AppInfo.name,
                                    applicationVersion: AppInfo.versionLabel,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

Future<void> _openRepository(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  var opened = false;
  try {
    opened = await launchUrl(
      Uri.parse(AppInfo.repositoryUrl),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {}
  if (!opened) {
    messenger.showSnackBar(
      const SnackBar(content: Text("Couldn't open ${AppInfo.repositoryUrl}")),
    );
  }
}

/// A titled Material 3 segmented list: each item sits on its own surface,
/// with large corners on the outside of the group and small ones inside.
class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const outer = Radius.circular(24);
    const inner = Radius.circular(4);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
          child: Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
        ),
        for (final (i, child) in children.indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 2),
            child: Material(
              color: theme.colorScheme.surfaceContainer,
              borderRadius: BorderRadius.vertical(
                top: i == 0 ? outer : inner,
                bottom: i == children.length - 1 ? outer : inner,
              ),
              clipBehavior: Clip.antiAlias,
              child: child,
            ),
          ),
      ],
    );
  }
}

/// Leading icon in a tonal circle.
class _SettingIcon extends StatelessWidget {
  const _SettingIcon(this.icon, {this.enabled = true});

  final IconData icon;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CircleAvatar(
      backgroundColor: enabled
          ? scheme.secondaryContainer
          : scheme.onSurface.withValues(alpha: 0.12),
      foregroundColor: enabled
          ? scheme.onSecondaryContainer
          : scheme.onSurface.withValues(alpha: 0.38),
      child: Icon(icon),
    );
  }
}

/// A setting with a few fixed choices, picked with a segmented button.
class _ChoiceSetting extends StatelessWidget {
  const _ChoiceSetting({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.choices,
    required this.selected,
    required this.label,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final List<int> choices;
  final int selected;
  final String Function(int) label;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ListTile(
          leading: _SettingIcon(icon),
          title: Text(title),
          subtitle: Text(subtitle),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: SegmentedButton<int>(
            expandedInsets: EdgeInsets.zero,
            showSelectedIcon: false,
            style: const ButtonStyle(
              padding: WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 4),
              ),
            ),
            segments: [
              for (final c in choices)
                ButtonSegment(value: c, label: Text(label(c))),
            ],
            selected: {selected},
            onSelectionChanged: (s) => onChanged(s.single),
          ),
        ),
      ],
    );
  }
}

/// A row of color swatches that pick the app's theme color.
class _ThemeColorSetting extends StatelessWidget {
  const _ThemeColorSetting({required this.selected, required this.onChanged});

  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          leading: const _SettingIcon(Icons.palette_outlined),
          title: const Text('Theme color'),
          subtitle: Text(VaultSettings.themeColorChoices[selected]!),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final MapEntry(key: color, value: name)
                  in VaultSettings.themeColorChoices.entries)
                Tooltip(
                  message: name,
                  child: Semantics(
                    label: '$name theme color',
                    selected: color == selected,
                    button: true,
                    child: InkResponse(
                      onTap: () => onChanged(color),
                      radius: 26,
                      child: _Swatch(
                        color: color == VaultSettings.systemThemeColor
                            ? null
                            : Color(color),
                        selected: color == selected,
                        scheme: scheme,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.color,
    required this.selected,
    required this.scheme,
  });

  /// Null for the system color, drawn as a color wheel.
  final Color? color;
  final bool selected;
  final ColorScheme scheme;

  static const _wheel = SweepGradient(
    colors: [
      Color(0xFF0D9488),
      Color(0xFF1E88E5),
      Color(0xFF7E57C2),
      Color(0xFFD81B60),
      Color(0xFFF4511E),
      Color(0xFFFFB300),
      Color(0xFF43A047),
      Color(0xFF0D9488),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final color = this.color;
    final onFill =
        color == null ||
            ThemeData.estimateBrightnessForColor(color) == Brightness.dark
        ? Colors.white
        : Colors.black;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: 44,
      height: 44,
      padding: EdgeInsets.all(selected ? 3 : 0),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? scheme.onSurface : Colors.transparent,
          width: 2,
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          gradient: color == null ? _wheel : null,
        ),
        child: Icon(
          selected
              ? Icons.check
              : color == null
              ? Icons.auto_awesome_outlined
              : null,
          size: 20,
          color: onFill,
        ),
      ),
    );
  }
}

class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog({required this.vault});

  final VaultController vault;

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _currentError;

  bool get _valid =>
      _current.text.isNotEmpty &&
      passwordStrength(_next.text) > 0 &&
      _next.text == _confirm.text;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _currentError = null;
    });
    final ok = await widget.vault.changePassword(_current.text, _next.text);
    if (!mounted) return;
    if (ok) {
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        const SnackBar(content: Text('Master password changed')),
      );
    } else {
      setState(() {
        _busy = false;
        _currentError = 'Wrong password';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final mismatch = _confirm.text.isNotEmpty && _confirm.text != _next.text;
    return AlertDialog(
      title: const Text('Change master password'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PasswordField(
                controller: _current,
                label: 'Current password',
                autofocus: true,
                errorText: _currentError,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 16),
              PasswordField(
                controller: _next,
                label: 'New password',
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              PasswordStrengthMeter(password: _next.text),
              const SizedBox(height: 16),
              PasswordField(
                controller: _confirm,
                label: 'Confirm new password',
                errorText: mismatch ? "Passwords don't match" : null,
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy || !_valid ? null : _submit,
          child: _busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Change'),
        ),
      ],
    );
  }
}
