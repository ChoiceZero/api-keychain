import 'package:flutter/material.dart';

import '../vault/api_key_entry.dart';
import '../vault/vault_controller.dart';
import 'dates.dart';
import 'vault_screen.dart';

class EntryEditorPage extends StatefulWidget {
  const EntryEditorPage({super.key, required this.vault, this.entry});

  final VaultController vault;

  /// Null when adding a new key.
  final ApiKeyEntry? entry;

  @override
  State<EntryEditorPage> createState() => _EntryEditorPageState();
}

class _EntryEditorPageState extends State<EntryEditorPage> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.entry?.name);
  late final _service = TextEditingController(text: widget.entry?.service);
  late final _secret = TextEditingController(text: widget.entry?.secret);
  late final _notes = TextEditingController(text: widget.entry?.notes);
  late final _spending = TextEditingController(
    text: widget.entry?.spendingLimit,
  );
  late DateTime? _expiresAt = widget.entry?.expiresAt;
  late DateTime? _deleteAt = widget.entry?.deleteAt;
  bool _obscure = true;
  bool _saving = false;

  bool get _isNew => widget.entry == null;

  bool get _dirty {
    final e = widget.entry;
    return _name.text != (e?.name ?? '') ||
        _service.text != (e?.service ?? '') ||
        _secret.text != (e?.secret ?? '') ||
        _notes.text != (e?.notes ?? '') ||
        _spending.text != (e?.spendingLimit ?? '') ||
        _expiresAt != e?.expiresAt ||
        _deleteAt != e?.deleteAt;
  }

  @override
  void dispose() {
    for (final c in [_name, _service, _secret, _notes, _spending]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final name = _name.text.trim();
    final service = _service.text.trim();
    final secret = _secret.text.trim();
    final notes = _notes.text.trim();
    final spending = _spending.text.trim();
    final entry = widget.entry == null
        ? ApiKeyEntry.create(
            name: name,
            secret: secret,
            service: service,
            notes: notes,
            spendingLimit: spending,
            expiresAt: _expiresAt,
            deleteAt: _deleteAt,
          )
        : widget.entry!.copyWith(
            name: name,
            secret: secret,
            service: service,
            notes: notes,
            spendingLimit: spending,
            expiresAt: () => _expiresAt,
            deleteAt: () => _deleteAt,
          );
    await widget.vault.upsert(entry);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.delete_outline),
        title: Text('Delete “${widget.entry!.name}”?'),
        content: const Text('This key will be permanently removed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.vault.delete(widget.entry!.id);
    if (mounted) Navigator.of(context).pop();
  }

  Future<bool> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard changes?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    return discard ?? false;
  }

  static String? _required(String? v) =>
      (v == null || v.trim().isEmpty) ? 'Required' : null;

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    return PopScope(
      canPop: _saving || !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        if (await _confirmDiscard()) {
          setState(() => _saving = true); // allow the pop through
          navigator.pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_isNew ? 'New key' : 'Edit key'),
          actions: [
            if (!_isNew)
              IconButton(
                tooltip: 'Delete',
                icon: const Icon(Icons.delete_outline),
                onPressed: _saving ? null : _delete,
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: const Text('Save'),
              ),
            ),
          ],
        ),
        body: Form(
          key: _formKey,
          onChanged: () => setState(() {}),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  TextFormField(
                    controller: _name,
                    autofocus: _isNew,
                    textInputAction: TextInputAction.next,
                    textCapitalization: TextCapitalization.sentences,
                    validator: _required,
                    decoration: const InputDecoration(
                      labelText: 'Name',
                      hintText: 'e.g. Production backend',
                      prefixIcon: Icon(Icons.label_outline),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _service,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Service (optional)',
                      hintText: 'e.g. OpenAI, Stripe, GitHub',
                      prefixIcon: Icon(Icons.cloud_outlined),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _secret,
                    obscureText: _obscure,
                    minLines: 1,
                    maxLines: _obscure ? 1 : 4,
                    autocorrect: false,
                    enableSuggestions: false,
                    enableIMEPersonalizedLearning: false,
                    keyboardType: _obscure
                        ? TextInputType.visiblePassword
                        : TextInputType.multiline,
                    validator: _required,
                    style: const TextStyle(fontFamily: 'monospace'),
                    decoration: InputDecoration(
                      labelText: 'API key',
                      prefixIcon: const Icon(Icons.key_outlined),
                      suffixIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: _obscure ? 'Reveal' : 'Hide',
                            icon: Icon(
                              _obscure
                                  ? Icons.visibility
                                  : Icons.visibility_off,
                            ),
                            onPressed: () =>
                                setState(() => _obscure = !_obscure),
                          ),
                          if (entry != null)
                            IconButton(
                              tooltip: 'Copy',
                              icon: const Icon(Icons.content_copy_rounded),
                              onPressed: () =>
                                  copySecret(context, widget.vault, entry),
                            ),
                          const SizedBox(width: 4),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _spending,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Spending limit (optional)',
                      hintText: r'e.g. $50 / month',
                      prefixIcon: Icon(Icons.payments_outlined),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _DateField(
                    label: 'Expires (optional)',
                    icon: Icons.event_outlined,
                    value: _expiresAt,
                    onChanged: (d) => setState(() => _expiresAt = d),
                  ),
                  const SizedBox(height: 16),
                  _DateField(
                    label: 'Delete on (optional)',
                    icon: Icons.auto_delete_outlined,
                    value: _deleteAt,
                    onChanged: (d) => setState(() => _deleteAt = d),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _notes,
                    minLines: 3,
                    maxLines: 8,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Notes (optional)',
                      alignLabelWithHint: true,
                      hintText: 'Scopes, owner, where it is used…',
                    ),
                  ),
                  if (entry != null) ...[
                    const SizedBox(height: 24),
                    Text(
                      'Created ${_fmt(entry.createdAt)} · '
                      'Updated ${_fmt(entry.updatedAt)}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _fmt(DateTime t) {
    final l = t.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
  }
}

/// A date picked from a calendar, with a button to clear it. Stores the day
/// as [dateOnly].
class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.icon,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final IconData icon;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;

  Future<void> _pick(BuildContext context) async {
    final now = today();
    final v = value ?? now;
    final initial = DateTime(v.year, v.month, v.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(
        initial.year < now.year ? initial.year : now.year - 1,
      ),
      lastDate: DateTime(now.year + 20),
      helpText: label.replaceFirst(' (optional)', ''),
    );
    if (picked != null) onChanged(dateOnly(picked));
  }

  @override
  Widget build(BuildContext context) {
    final value = this.value;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => _pick(context),
      child: InputDecorator(
        isEmpty: value == null,
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: Icon(icon),
          suffixIcon: value == null
              ? const Padding(
                  padding: EdgeInsets.only(right: 12),
                  child: Icon(Icons.calendar_month_outlined),
                )
              : IconButton(
                  tooltip: 'Clear ${label.replaceFirst(' (optional)', '')}',
                  icon: const Icon(Icons.close),
                  onPressed: () => onChanged(null),
                ),
        ),
        child: Text(
          value == null ? '' : '${formatDate(value)} · ${relativeDays(value)}',
        ),
      ),
    );
  }
}
