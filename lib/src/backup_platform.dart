import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

enum DeviceAuthResult {
  /// The OS confirmed the device owner (biometrics, PIN, pattern or password).
  verified,

  /// The person dismissed the prompt.
  cancelled,

  /// The OS could not check: no screen lock set, no support on this platform
  /// (Linux), a failed attempt or a lockout. Callers fall back to the master
  /// password, which is never a weaker proof than the OS check.
  unavailable,
}

/// Operating-system services that export and import need. Tests swap these
/// for fakes.
class BackupPlatform {
  const BackupPlatform({
    required this.authenticate,
    required this.saveFile,
    required this.pickFile,
  });

  /// Asks the OS to confirm the device owner, showing [reason].
  final Future<DeviceAuthResult> Function(String reason) authenticate;

  /// Lets the person choose where to save [bytes]. Returns false if they
  /// cancelled.
  final Future<bool> Function(String fileName, Uint8List bytes) saveFile;

  /// Lets the person pick a file. Returns null if they cancelled.
  final Future<Uint8List?> Function() pickFile;

  static final system = BackupPlatform(
    authenticate: _systemAuthenticate,
    saveFile: (name, bytes) async =>
        await FilePicker.saveFile(
          fileName: name,
          bytes: bytes,
          dialogTitle: 'Save encrypted export',
        ) !=
        null,
    pickFile: () async {
      final file = await FilePicker.pickFile(dialogTitle: 'Choose an export');
      return file?.readAsBytes();
    },
  );
}

final _localAuth = LocalAuthentication();

Future<DeviceAuthResult> _systemAuthenticate(String reason) async {
  // local_auth has no Linux implementation.
  if (Platform.isLinux) return DeviceAuthResult.unavailable;
  try {
    if (!await _localAuth.isDeviceSupported()) {
      return DeviceAuthResult.unavailable;
    }
    final ok = await _localAuth.authenticate(
      localizedReason: reason,
      persistAcrossBackgrounding: true,
    );
    return ok ? DeviceAuthResult.verified : DeviceAuthResult.unavailable;
  } on LocalAuthException catch (e) {
    return switch (e.code) {
      LocalAuthExceptionCode.userCanceled ||
      LocalAuthExceptionCode.systemCanceled ||
      LocalAuthExceptionCode.timeout => DeviceAuthResult.cancelled,
      _ => DeviceAuthResult.unavailable,
    };
  } on PlatformException {
    return DeviceAuthResult.unavailable;
  } on MissingPluginException {
    return DeviceAuthResult.unavailable;
  }
}
