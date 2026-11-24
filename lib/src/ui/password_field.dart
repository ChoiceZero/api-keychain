import 'package:flutter/material.dart';

/// Password input with a show/hide toggle and keyboard learning disabled.
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.label,
    this.autofocus = false,
    this.errorText,
    this.onChanged,
    this.onSubmitted,
    this.textInputAction,
  });

  final TextEditingController controller;
  final String label;
  final bool autofocus;
  final String? errorText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final TextInputAction? textInputAction;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _obscure = true;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: widget.controller,
      autofocus: widget.autofocus,
      obscureText: _obscure,
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      keyboardType: TextInputType.visiblePassword,
      textInputAction: widget.textInputAction,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      decoration: InputDecoration(
        labelText: widget.label,
        errorText: widget.errorText,
        prefixIcon: const Icon(Icons.password),
        suffixIcon: IconButton(
          tooltip: _obscure ? 'Show' : 'Hide',
          icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
          onPressed: () => setState(() => _obscure = !_obscure),
        ),
      ),
    );
  }
}

/// Rough 0–4 password strength score.
int passwordStrength(String password) {
  if (password.length < 8) return 0;
  var score = 1;
  if (password.length >= 12) score++;
  if (password.length >= 16) score++;
  final classes = [
    RegExp('[a-z]'),
    RegExp('[A-Z]'),
    RegExp('[0-9]'),
    RegExp(r'[^a-zA-Z0-9]'),
  ].where((r) => r.hasMatch(password)).length;
  if (classes >= 3) score++;
  return score.clamp(0, 4);
}

class PasswordStrengthMeter extends StatelessWidget {
  const PasswordStrengthMeter({super.key, required this.password});

  final String password;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final score = passwordStrength(password);
    final (label, color) = switch (score) {
      0 => ('At least 8 characters', scheme.error),
      1 => ('Weak', scheme.error),
      2 => ('Fair', scheme.tertiary),
      3 => ('Good', scheme.primary),
      _ => ('Strong', scheme.primary),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: password.isEmpty ? 0 : (score + 1) / 5,
            color: color,
            minHeight: 6,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          password.isEmpty ? 'Use a long passphrase you can remember' : label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: password.isEmpty ? scheme.onSurfaceVariant : color,
          ),
        ),
      ],
    );
  }
}
