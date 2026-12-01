import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../backup_platform.dart';
import '../vault/api_key_entry.dart';
import '../vault/vault_controller.dart';
import '../vault/vault_crypto.dart';
import 'password_field.dart';

/// Largest file import will read. Real exports are a few KiB per hundred keys.
const _maxImportBytes = 16 * 1024 * 1024;

void _snack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

String _keys(int n) => n == 1 ? '1 key' : '$n keys';

/// Confirms the device owner before a sensitive action: the OS check
/// (biometrics or the device PIN/password) where there is one, otherwise the
/// master password. [action] completes "Confirm it’s you to …".
Future<bool> confirmOwner(
  BuildContext context,
  VaultController vault,
  BackupPlatform platform, {
  required String action,
}) async {
  final result = await platform.authenticate('Confirm it’s you to $action');
  if (!context.mounted || vault.status != VaultStatus.unlocked) return false;
  return switch (result) {
    DeviceAuthResult.verified => true,
    DeviceAuthResult.cancelled => false,
    DeviceAuthResult.unavailable =>
      await showDialog<bool>(
            context: context,
            builder: (_) => _MasterPasswordDialog(vault: vault, action: action),
          ) ??
          false,
  };
}

Future<void> exportVault(
  BuildContext context,
  VaultController vault,
  BackupPlatform platform,
) async {
  if (!await confirmOwner(
        context,
        vault,
        platform,
        action: 'export your API keys',
      ) ||
      !context.mounted) {
    return;
  }
  final count = vault.entries.length;
  final contents = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ExportDialog(vault: vault),
  );
  if (contents == null || !context.mounted) return;

  final date = DateTime.now().toIso8601String().substring(0, 10);
  final saved = await platform.saveFile(
    'api-keychain-export-$date.akv',
    Uint8List.fromList(utf8.encode(contents)),
  );
  if (!context.mounted) return;
  _snack(
    context,
    saved
        ? 'Exported ${_keys(count)}. Keep the file and its password apart.'
        : 'Export cancelled. Nothing was saved.',
  );
}

Future<void> importVault(
  BuildContext context,
  VaultController vault,
  BackupPlatform platform,
) async {
  final bytes = await platform.pickFile();
  if (bytes == null || !context.mounted) return;

  String? contents;
  if (bytes.length <= _maxImportBytes) {
    try {
      contents = utf8.decode(bytes);
      final json = jsonDecode(contents);
      if (json is! Map || json['format'] != VaultCrypto.formatId) {
        contents = null;
      }
    } on FormatException {
      contents = null;
    }
  }
  if (contents == null) {
    _snack(context, 'That file is not an API Keychain export.');
    return;
  }

  final entries = await showDialog<List<ApiKeyEntry>>(
    context: context,
    builder: (_) => _ImportPasswordDialog(vault: vault, contents: contents!),
  );
  if (entries == null ||
      !context.mounted ||
      vault.status != VaultStatus.unlocked) {
    return;
  }

  final preview = vault.previewImport(entries);
  if (preview.added + preview.updated == 0) {
    _snack(
      context,
      entries.isEmpty
          ? 'That export has no keys in it.'
          : 'Nothing to import: your vault already has all '
                '${_keys(entries.length)}.',
    );
    return;
  }
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (_) => _ImportConfirmDialog(summary: preview),
  );
  if (confirmed != true ||
      !context.mounted ||
      vault.status != VaultStatus.unlocked) {
    return;
  }
  final done = await vault.importEntries(entries);
  if (!context.mounted) return;
  _snack(
    context,
    'Imported ${_keys(done.added + done.updated)}: '
    '${done.added} new, ${done.updated} updated.',
  );
}

// ---- Dialogs ----------------------------------------------------------------

Widget _busyLabel(bool busy, String label) => busy
    ? const SizedBox.square(
        dimension: 18,
        child: CircularProgressIndicator(strokeWidth: 2),
      )
    : Text(label);

class _MasterPasswordDialog extends StatefulWidget {
  const _MasterPasswordDialog({required this.vault, required this.action});

  final VaultController vault;
  final String action;

  @override
  State<_MasterPasswordDialog> createState() => _MasterPasswordDialogState();
}

class _MasterPasswordDialogState extends State<_MasterPasswordDialog> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_password.text.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await widget.vault.verifyPassword(_password.text);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _busy = false;
        _error = 'Wrong password';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      icon: const Icon(Icons.verified_user_outlined),
      title: const Text('Confirm it’s you'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'This device can’t check your fingerprint, face or screen lock, '
              'so enter your master password to ${widget.action}.',
            ),
            const SizedBox(height: 16),
            PasswordField(
              controller: _password,
              label: 'Master password',
              autofocus: true,
              errorText: _error,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy || _password.text.isEmpty ? null : _submit,
          child: _busyLabel(_busy, 'Continue'),
        ),
      ],
    );
  }
}

class _ExportDialog extends StatefulWidget {
  const _ExportDialog({required this.vault});

  final VaultController vault;

  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _understood = false;
  bool _busy = false;

  bool get _valid =>
      _understood &&
      passwordStrength(_password.text) > 0 &&
      _password.text == _confirm.text;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _busy = true);
    final contents = await widget.vault.exportEntries(_password.text);
    if (mounted) Navigator.pop(context, contents);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final count = widget.vault.entries.length;
    final mismatch =
        _confirm.text.isNotEmpty && _confirm.text != _password.text;

    Widget warning(String text) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('•  ', style: TextStyle(color: scheme.onErrorContainer)),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onErrorContainer,
              ),
            ),
          ),
        ],
      ),
    );

    return AlertDialog(
      title: const Text('Export encrypted backup'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          color: scheme.onErrorContainer,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'This file contains all ${_keys(count)}',
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: scheme.onErrorContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                    warning(
                      'Only the password below protects it. Anyone who gets '
                      'the file can keep guessing that password offline, '
                      'with no limit on attempts.',
                    ),
                    warning(
                      'If you forget this password, the file can’t be '
                      'opened. Nobody can reset it.',
                    ),
                    warning(
                      'Changing your master password later doesn’t change '
                      'this file. Delete old exports you no longer need.',
                    ),
                    warning(
                      'Don’t send it by email or chat, or keep it in a '
                      'shared folder.',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              PasswordField(
                controller: _password,
                label: 'Password for this file',
                autofocus: true,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              PasswordStrengthMeter(password: _password.text),
              const SizedBox(height: 16),
              PasswordField(
                controller: _confirm,
                label: 'Confirm password',
                errorText: mismatch ? "Passwords don't match" : null,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                value: _understood,
                onChanged: _busy
                    ? null
                    : (v) => setState(() => _understood = v ?? false),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(
                  'I understand that anyone with this file and its password '
                  'can read all my keys.',
                ),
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
          child: _busyLabel(_busy, 'Export'),
        ),
      ],
    );
  }
}

class _ImportPasswordDialog extends StatefulWidget {
  const _ImportPasswordDialog({required this.vault, required this.contents});

  final VaultController vault;
  final String contents;

  @override
  State<_ImportPasswordDialog> createState() => _ImportPasswordDialogState();
}

class _ImportPasswordDialogState extends State<_ImportPasswordDialog> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_password.text.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    List<ApiKeyEntry>? entries;
    try {
      entries = await widget.vault.readExport(widget.contents, _password.text);
    } on WrongPasswordException {
      error = 'Wrong password';
    } on VaultFormatException catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    if (entries != null) {
      Navigator.pop(context, entries);
    } else {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Import backup'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Enter the password that was set when this file was exported. '
              'For a copy of a vault file, that’s its master password.',
            ),
            const SizedBox(height: 16),
            PasswordField(
              controller: _password,
              label: 'File password',
              autofocus: true,
              errorText: _error,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy || _password.text.isEmpty ? null : _submit,
          child: _busyLabel(_busy, 'Open'),
        ),
      ],
    );
  }
}

class _ImportConfirmDialog extends StatelessWidget {
  const _ImportConfirmDialog({required this.summary});

  final ImportSummary summary;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    return AlertDialog(
      icon: const Icon(Icons.file_download_outlined),
      title: Text('Import ${_keys(s.added + s.updated)}?'),
      content: SizedBox(
        width: 400,
        child: Text(
          [
            if (s.added > 0) '${_keys(s.added)} will be added.',
            if (s.updated > 0)
              '${_keys(s.updated)} will be replaced by a newer version from '
                  'the file.',
            if (s.unchanged > 0)
              '${_keys(s.unchanged)} already up to date will be left alone.',
            'Nothing in your vault will be deleted.',
          ].join('\n\n'),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Import'),
        ),
      ],
    );
  }
}
