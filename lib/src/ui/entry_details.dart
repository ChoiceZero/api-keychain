import 'package:flutter/material.dart';

import '../backup_platform.dart';
import '../vault/api_key_entry.dart';
import '../vault/vault_controller.dart';
import 'backup_flows.dart';
import 'dates.dart';
import 'entry_editor.dart';
import 'vault_screen.dart';

/// Read-only view of one key. Editing sits behind the pen button and needs
/// the device owner's fingerprint, face, screen lock or master password.
class EntryDetailsPage extends StatefulWidget {
  const EntryDetailsPage({
    super.key,
    required this.vault,
    required this.platform,
    required this.entryId,
  });

  final VaultController vault;
  final BackupPlatform platform;
  final String entryId;

  @override
  State<EntryDetailsPage> createState() => _EntryDetailsPageState();
}

class _EntryDetailsPageState extends State<EntryDetailsPage> {
  bool _closing = false;
  bool _checking = false;

  ApiKeyEntry? get _entry {
    for (final e in widget.vault.entries) {
      if (e.id == widget.entryId) return e;
    }
    return null;
  }

  Future<void> _edit(ApiKeyEntry entry) async {
    if (_checking) return;
    setState(() => _checking = true);
    final ok = await confirmOwner(
      context,
      widget.vault,
      widget.platform,
      action: 'edit “${entry.name}”',
    );
    if (!mounted) return;
    setState(() => _checking = false);
    if (!ok) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EntryEditorPage(vault: widget.vault, entry: entry),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.vault,
      builder: (context, _) {
        final entry = _entry;
        if (entry == null) {
          // Deleted from the editor: there is nothing left to show.
          if (!_closing) {
            _closing = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              // Remove this page itself, wherever it sits: the editor that
              // deleted the key may still be on top of it.
              final route = mounted ? ModalRoute.of(context) : null;
              if (route != null && route.isActive) {
                Navigator.of(context).removeRoute(route);
              }
            });
          }
          return const Scaffold();
        }
        return Scaffold(
          appBar: AppBar(title: const Text('Key details')),
          floatingActionButton: FloatingActionButton(
            tooltip: 'Edit',
            shape: const CircleBorder(),
            onPressed: _checking ? null : () => _edit(entry),
            child: const Icon(Icons.edit_outlined),
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                children: [
                  _Header(entry: entry),
                  const SizedBox(height: 24),
                  _SecretCard(vault: widget.vault, entry: entry),
                  const SizedBox(height: 16),
                  _InfoGroup(entry: entry),
                  const SizedBox(height: 16),
                  Text(
                    'Tap the pen to edit. You’ll confirm it’s you first.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.entry});

  final ApiKeyEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final label = entry.service.isNotEmpty ? entry.service : entry.name;
    final notice = entryNotice(entry);
    return Column(
      children: [
        CircleAvatar(
          radius: 36,
          backgroundColor: scheme.primaryContainer,
          foregroundColor: scheme.onPrimaryContainer,
          child: Text(
            label.characters.first.toUpperCase(),
            style: theme.textTheme.headlineMedium?.copyWith(
              color: scheme.onPrimaryContainer,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          entry.name,
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall,
        ),
        if (entry.service.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            entry.service,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
        if (notice != null) ...[
          const SizedBox(height: 12),
          Chip(
            avatar: Icon(
              Icons.schedule,
              color: urgencyColor(scheme, notice.$2),
            ),
            label: Text(notice.$1),
            side: BorderSide(color: urgencyColor(scheme, notice.$2)!),
            labelStyle: TextStyle(color: urgencyColor(scheme, notice.$2)),
          ),
        ],
      ],
    );
  }
}

class _SecretCard extends StatelessWidget {
  const _SecretCard({required this.vault, required this.entry});

  final VaultController vault;
  final ApiKeyEntry entry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card.filled(
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        leading: const Icon(Icons.key_outlined),
        title: const Text('API key'),
        subtitle: Text(
          entry.maskedSecret,
          style: const TextStyle(fontFamily: 'monospace'),
        ),
        trailing: IconButton.filledTonal(
          tooltip: 'Copy key',
          icon: const Icon(Icons.content_copy_rounded),
          onPressed: () => copySecret(context, vault, entry),
        ),
      ),
    );
  }
}

/// The optional fields, in one segmented group. Unset ones say so, so it's
/// clear they can be filled in.
class _InfoGroup extends StatelessWidget {
  const _InfoGroup({required this.entry});

  final ApiKeyEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    Widget date(DateTime? d) {
      if (d == null) return const _NotSet();
      final color = urgencyColor(scheme, urgencyOf(d));
      return Text(
        '${formatDate(d)} · ${relativeDays(d)}',
        style: color == null ? null : TextStyle(color: color),
      );
    }

    final rows = <(IconData, String, Widget)>[
      (
        Icons.payments_outlined,
        'Spending limit',
        entry.spendingLimit.isEmpty
            ? const _NotSet()
            : Text(entry.spendingLimit),
      ),
      (Icons.event_outlined, 'Expires', date(entry.expiresAt)),
      (Icons.auto_delete_outlined, 'Delete on', date(entry.deleteAt)),
      (
        Icons.notes_outlined,
        'Notes',
        entry.notes.isEmpty ? const _NotSet() : SelectableText(entry.notes),
      ),
      (
        Icons.history,
        'History',
        Text(
          'Created ${formatDate(dateOnly(entry.createdAt.toLocal()))} · '
          'Updated ${formatDate(dateOnly(entry.updatedAt.toLocal()))}',
        ),
      ),
    ];

    const outer = Radius.circular(24);
    const inner = Radius.circular(4);
    return Column(
      children: [
        for (final (i, (icon, title, value)) in rows.indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 2),
            child: Material(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.vertical(
                top: i == 0 ? outer : inner,
                bottom: i == rows.length - 1 ? outer : inner,
              ),
              child: ListTile(
                leading: Icon(icon),
                title: Text(
                  title,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                subtitle: DefaultTextStyle.merge(
                  style: theme.textTheme.bodyLarge,
                  child: value,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _NotSet extends StatelessWidget {
  const _NotSet();

  @override
  Widget build(BuildContext context) => Text(
    'Not set',
    style: TextStyle(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontStyle: FontStyle.italic,
    ),
  );
}
