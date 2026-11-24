import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Where the encrypted vault blob lives. The app only ever hands this layer
/// ciphertext, so a cloud-backed implementation can slot in here without
/// touching encryption or UI code. See docs/CLOUD_SYNC.md.
abstract interface class VaultStorage {
  /// Returns the vault file contents, or null if no vault exists yet.
  Future<String?> read();

  /// Atomically replaces the vault file contents.
  Future<void> write(String contents);

  /// Human-readable location, shown in Settings.
  String get description;
}

/// Stores the vault as a single file in the app's private support directory.
class FileVaultStorage implements VaultStorage {
  FileVaultStorage(this.file);

  final File file;

  static Future<FileVaultStorage> appDefault() async {
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    return FileVaultStorage(
      File('${dir.path}${Platform.pathSeparator}vault.akv'),
    );
  }

  @override
  String get description => file.path;

  @override
  Future<String?> read() async {
    if (!await file.exists()) return null;
    return file.readAsString();
  }

  @override
  Future<void> write(String contents) async {
    // Write to a temp file and rename so a crash never leaves a half-written
    // vault behind.
    final tmp = File('${file.path}.tmp');
    final raf = await tmp.open(mode: FileMode.writeOnly);
    try {
      await raf.writeString(contents);
      await raf.flush();
    } finally {
      await raf.close();
    }
    if (Platform.isLinux || Platform.isMacOS) {
      // Owner read/write only. Best effort: the contents are ciphertext
      // anyway, and Android/iOS sandboxes already restrict access.
      await Process.run('chmod', [
        '600',
        tmp.path,
      ]).catchError((_) => ProcessResult(0, 1, '', ''));
    }
    await tmp.rename(file.path);
  }
}

/// In-memory storage, used by tests.
class MemoryVaultStorage implements VaultStorage {
  String? contents;

  @override
  String get description => 'memory';

  @override
  Future<String?> read() async => contents;

  @override
  Future<void> write(String contents) async => this.contents = contents;
}
