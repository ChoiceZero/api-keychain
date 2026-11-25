import 'package:flutter/material.dart';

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
    final theme = Theme.of(context);
    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
      child: Text(
        text,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: vault,
        builder: (context, _) {
          final s = vault.settings;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                children: [
                  header('Security'),
                  ListTile(
                    leading: const Icon(Icons.timer_outlined),
                    title: const Text('Auto-lock'),
                    subtitle: const Text('Lock after this much inactivity'),
                    trailing: DropdownButton<int>(
                      value: s.autoLockMinutes,
                      underline: const SizedBox(),
                      items: [
                        for (final m in VaultSettings.autoLockChoices)
                          DropdownMenuItem(
                            value: m,
                            child: Text(m == 60 ? '1 hour' : '$m min'),
                          ),
                      ],
                      onChanged: (m) =>
                          vault.updateSettings(s.copyWith(autoLockMinutes: m)),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.content_paste_off_outlined),
                    title: const Text('Clear clipboard'),
                    subtitle: const Text('Wipe a copied key after'),
                    trailing: DropdownButton<int>(
                      value: s.clipboardClearSeconds,
                      underline: const SizedBox(),
                      items: [
                        for (final sec in VaultSettings.clipboardChoices)
                          DropdownMenuItem(
                            value: sec,
                            child: Text(
                              sec >= 60 ? '${sec ~/ 60} min' : '$sec s',
                            ),
                          ),
                      ],
                      onChanged: (sec) => vault.updateSettings(
                        s.copyWith(clipboardClearSeconds: sec),
                      ),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.password),
                    title: const Text('Change master password'),
                    onTap: () => showDialog<void>(
                      context: context,
                      builder: (_) => _ChangePasswordDialog(vault: vault),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.lock_outline),
                    title: const Text('Lock now'),
                    onTap: vault.lock,
                  ),
                  header('Backup'),
                  ListTile(
                    enabled: vault.entries.isNotEmpty,
                    leading: const Icon(Icons.file_upload_outlined),
                    title: const Text('Export encrypted backup'),
                    subtitle: Text(
                      vault.entries.isEmpty
                          ? 'No keys to export yet'
                          : 'Needs your fingerprint, face, screen lock or '
                                'master password',
                    ),
                    onTap: () => exportVault(context, vault, backup),
                  ),
                  ListTile(
                    leading: const Icon(Icons.file_download_outlined),
                    title: const Text('Import backup'),
                    subtitle: const Text(
                      'Add keys from an export file. Nothing is deleted.',
                    ),
                    onTap: () => importVault(context, vault, backup),
                  ),
                  header('Storage'),
                  ListTile(
                    leading: const Icon(Icons.folder_outlined),
                    title: const Text('Vault file'),
                    subtitle: SelectableText(vault.storage.description),
                  ),
                  const ListTile(
                    enabled: false,
                    leading: Icon(Icons.cloud_sync_outlined),
                    title: Text('Cloud sync'),
                    subtitle: Text('Coming soon — end-to-end encrypted'),
                  ),
                  header('About'),
                  const ListTile(
                    leading: Icon(Icons.shield_outlined),
                    title: Text('Encryption'),
                    subtitle: Text(
                      'AES-256-GCM. Key derived from your master password '
                      'with Argon2id. Nothing leaves this device unless you '
                      'export it.',
                    ),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          );
        },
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
