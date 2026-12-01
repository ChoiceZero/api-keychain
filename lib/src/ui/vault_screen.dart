import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../backup_platform.dart';
import '../secure_clipboard.dart';
import '../vault/api_key_entry.dart';
import '../vault/vault_controller.dart';
import 'entry_editor.dart';
import 'settings_screen.dart';

/// Copies [entry]'s secret and confirms with a snackbar.
Future<void> copySecret(
  BuildContext context,
  VaultController vault,
  ApiKeyEntry entry,
) async {
  final seconds = vault.settings.clipboardClearSeconds;
  await SecureClipboard.copy(
    entry.secret,
    clearAfter: Duration(seconds: seconds),
  );
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          'Copied “${entry.name}”. Clipboard clears in $seconds s.',
        ),
      ),
    );
}

class VaultScreen extends StatefulWidget {
  const VaultScreen({super.key, required this.vault, required this.backup});

  final VaultController vault;
  final BackupPlatform backup;

  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen> {
  String _query = '';

  VaultController get _vault => widget.vault;

  void _openEditor([ApiKeyEntry? entry]) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: entry == null,
        builder: (_) => EntryEditorPage(vault: _vault, entry: entry),
      ),
    );
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(vault: _vault, backup: widget.backup),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyL, control: true):
            _vault.lock,
        const SingleActivator(LogicalKeyboardKey.keyL, meta: true): _vault.lock,
        const SingleActivator(LogicalKeyboardKey.keyN, control: true):
            _openEditor,
        const SingleActivator(LogicalKeyboardKey.keyN, meta: true): _openEditor,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('API Keychain'),
            actions: [
              IconButton(
                tooltip: 'Lock (Ctrl+L)',
                icon: const Icon(Icons.lock_outline),
                onPressed: _vault.lock,
              ),
              IconButton(
                tooltip: 'Settings',
                icon: const Icon(Icons.settings_outlined),
                onPressed: _openSettings,
              ),
              const SizedBox(width: 8),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: _openEditor,
            // Flat: no shadow outlining the button in any state.
            elevation: 0,
            focusElevation: 0,
            hoverElevation: 0,
            highlightElevation: 0,
            icon: const Icon(Icons.add),
            label: const Text('Add key'),
          ),
          body: ListenableBuilder(
            listenable: _vault,
            builder: (context, _) {
              final all = _vault.entries;
              final shown = _query.isEmpty
                  ? all
                  : all.where((e) => e.matches(_query)).toList();
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Column(
                    children: [
                      if (all.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                          child: SearchBar(
                            hintText: 'Search ${all.length} keys',
                            leading: const Icon(Icons.search),
                            elevation: const WidgetStatePropertyAll(0),
                            onChanged: (q) => setState(() => _query = q.trim()),
                          ),
                        ),
                      Expanded(
                        child: all.isEmpty
                            ? const _EmptyState()
                            : shown.isEmpty
                            ? Center(child: Text('No keys match “$_query”'))
                            : ListView.builder(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  0,
                                  16,
                                  96,
                                ),
                                itemCount: shown.length,
                                itemBuilder: (context, i) => _EntryTile(
                                  entry: shown[i],
                                  onTap: () => _openEditor(shown[i]),
                                  onCopy: () =>
                                      copySecret(context, _vault, shown[i]),
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({
    required this.entry,
    required this.onTap,
    required this.onCopy,
  });

  final ApiKeyEntry entry;
  final VoidCallback onTap;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final label = entry.service.isNotEmpty ? entry.service : entry.name;
    return Card.filled(
      margin: const EdgeInsets.symmetric(vertical: 4),
      color: scheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: scheme.secondaryContainer,
          foregroundColor: scheme.onSecondaryContainer,
          child: Text(label.characters.first.toUpperCase()),
        ),
        title: Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text.rich(
          TextSpan(
            children: [
              if (entry.service.isNotEmpty)
                TextSpan(text: '${entry.service} · '),
              TextSpan(
                text: entry.maskedSecret,
                style: const TextStyle(fontFamily: 'monospace'),
              ),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: IconButton.filledTonal(
          tooltip: 'Copy key',
          icon: const Icon(Icons.content_copy_rounded),
          onPressed: onCopy,
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.vpn_key_outlined,
              size: 72,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text('No keys yet', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              'Add your first API key. It is encrypted before it touches disk.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
