import 'package:flutter/material.dart';

import '../vault/vault_controller.dart';
import 'password_field.dart';

class _AuthLayout extends StatelessWidget {
  const _AuthLayout({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.children,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 88,
                      height: 88,
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(28),
                      ),
                      child: Icon(
                        icon,
                        size: 44,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 32),
                  ...children,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BusyButton extends StatelessWidget {
  const _BusyButton({
    required this.busy,
    required this.label,
    required this.onPressed,
  });

  final bool busy;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
      onPressed: busy ? null : onPressed,
      child: busy
          ? const SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            )
          : Text(label),
    );
  }
}

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.vault});

  final VaultController vault;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  bool _showMismatch = false;

  bool get _valid =>
      passwordStrength(_password.text) > 0 && _password.text == _confirm.text;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (!_valid) {
      setState(() => _showMismatch = true);
      return;
    }
    setState(() => _busy = true);
    await widget.vault.create(_password.text);
  }

  @override
  Widget build(BuildContext context) {
    final mismatch =
        _showMismatch &&
        _confirm.text.isNotEmpty &&
        _confirm.text != _password.text;
    return _AuthLayout(
      icon: Icons.key_rounded,
      title: 'Create your vault',
      subtitle:
          'Your master password encrypts every key on this device. '
          'It cannot be recovered — if you forget it, your keys are gone.',
      children: [
        PasswordField(
          controller: _password,
          label: 'Master password',
          autofocus: true,
          textInputAction: TextInputAction.next,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        PasswordStrengthMeter(password: _password.text),
        const SizedBox(height: 20),
        PasswordField(
          controller: _confirm,
          label: 'Confirm password',
          errorText: mismatch ? "Passwords don't match" : null,
          onChanged: (_) => setState(() => _showMismatch = true),
          onSubmitted: (_) => _create(),
        ),
        const SizedBox(height: 28),
        _BusyButton(
          busy: _busy,
          label: 'Create vault',
          onPressed: _valid ? _create : null,
        ),
      ],
    );
  }
}

class UnlockScreen extends StatefulWidget {
  const UnlockScreen({super.key, required this.vault});

  final VaultController vault;

  @override
  State<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends State<UnlockScreen> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    if (_password.text.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await widget.vault.unlock(_password.text);
    if (!mounted) return;
    if (!ok) {
      _password.clear();
      setState(() {
        _busy = false;
        _error = 'Wrong password';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return _AuthLayout(
      icon: Icons.lock_rounded,
      title: 'API Keychain',
      subtitle: 'Enter your master password to unlock.',
      children: [
        PasswordField(
          controller: _password,
          label: 'Master password',
          autofocus: true,
          errorText: _error,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _unlock(),
        ),
        const SizedBox(height: 28),
        _BusyButton(
          busy: _busy,
          label: 'Unlock',
          onPressed: _password.text.isEmpty ? null : _unlock,
        ),
      ],
    );
  }
}
