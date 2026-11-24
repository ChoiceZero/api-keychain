import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Copies secrets and wipes them from the clipboard after a delay, but only
/// if the clipboard still holds the copied value (so it never clobbers
/// something the user copied afterwards).
class SecureClipboard {
  SecureClipboard._();

  static const _channel = MethodChannel('api_keychain/secure');
  static Timer? _clearTimer;

  static Future<void> copy(
    String secret, {
    required Duration clearAfter,
  }) async {
    var copied = false;
    if (Platform.isAndroid) {
      // Marks the clip as sensitive so Android 13+ hides it in the clipboard
      // preview overlay and keyboard suggestions.
      try {
        await _channel.invokeMethod<void>('copySensitive', {'text': secret});
        copied = true;
      } on PlatformException {
        // Fall through to the generic path.
      } on MissingPluginException {
        // Fall through to the generic path.
      }
    }
    if (!copied) await Clipboard.setData(ClipboardData(text: secret));

    _clearTimer?.cancel();
    _clearTimer = Timer(clearAfter, () => _clearIfUnchanged(secret));
  }

  static Future<void> _clearIfUnchanged(String secret) async {
    _clearTimer = null;
    try {
      final current = await Clipboard.getData(Clipboard.kTextPlain);
      // Background apps cannot read the clipboard on newer Android; in that
      // case the OS's own clipboard expiry applies.
      if (current?.text == secret) {
        await Clipboard.setData(const ClipboardData(text: ''));
      }
    } catch (_) {
      // Clipboard may be unavailable (e.g. no display on Linux); ignore.
    }
  }
}
