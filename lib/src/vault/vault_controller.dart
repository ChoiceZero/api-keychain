import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api_key_entry.dart';
import 'vault_crypto.dart';
import 'vault_storage.dart';

enum VaultStatus { loading, noVault, locked, unlocked }

/// Owns the vault lifecycle: create, unlock, edit, persist and auto-lock.
/// Decrypted data only exists in memory while [status] is
/// [VaultStatus.unlocked].
class VaultController extends ChangeNotifier {
  VaultController(this.storage, {this.kdfParams = KdfParams.recommended});

  final VaultStorage storage;
  final KdfParams kdfParams;

  VaultStatus _status = VaultStatus.loading;
  VaultStatus get status => _status;

  VaultSession? _session;
  int _revision = 0;
  List<ApiKeyEntry> _entries = const [];
  VaultSettings _settings = const VaultSettings();
  String? _cachedFile;

  /// Entries sorted by name. Empty while locked.
  List<ApiKeyEntry> get entries => _entries;
  VaultSettings get settings => _settings;

  /// The color the app is themed with. Unlike [settings] it stays set after
  /// locking, so the lock screen keeps the person's color.
  int get themeColor => _themeColor;
  int _themeColor = VaultSettings.systemThemeColor;

  Future<void> _saveChain = Future.value();
  Timer? _lockTimer;
  DateTime _lastActivity = DateTime.now();

  Future<void> init() async {
    _cachedFile = await storage.read();
    _setStatus(_cachedFile == null ? VaultStatus.noVault : VaultStatus.locked);
  }

  Future<void> create(String password) async {
    assert(_status == VaultStatus.noVault);
    _session = await VaultCrypto.create(password, params: kdfParams);
    _revision = 0;
    _entries = [];
    _settings = const VaultSettings();
    await _persist();
    _onUnlocked();
  }

  /// Returns false if [password] is wrong.
  Future<bool> unlock(String password) async {
    final file = _cachedFile ?? await storage.read();
    if (file == null) {
      _setStatus(VaultStatus.noVault);
      return false;
    }
    try {
      final opened = await VaultCrypto.open(file, password);
      _session = opened.session;
      _revision = opened.revision;
      _settings = VaultSettings.fromJson(
        opened.payload['settings'] as Map<String, dynamic>?,
      );
      _entries = _sorted(
        (opened.payload['entries'] as List<dynamic>? ?? const []).map(
          (e) => ApiKeyEntry.fromJson(e as Map<String, dynamic>),
        ),
      );
    } on WrongPasswordException {
      return false;
    }
    _themeColor = _settings.themeColor;
    _onUnlocked();
    return true;
  }

  void lock() {
    if (_status != VaultStatus.unlocked) return;
    _lockTimer?.cancel();
    _session = null;
    _entries = const [];
    _settings = const VaultSettings();
    _setStatus(VaultStatus.locked);
  }

  Future<void> upsert(ApiKeyEntry entry) async {
    _requireUnlocked();
    _entries = _sorted([..._entries.where((e) => e.id != entry.id), entry]);
    notifyListeners();
    await _persist();
  }

  Future<void> delete(String id) async {
    _requireUnlocked();
    _entries = _entries.where((e) => e.id != id).toList();
    notifyListeners();
    await _persist();
  }

  Future<void> updateSettings(VaultSettings settings) async {
    _requireUnlocked();
    _settings = settings;
    _themeColor = settings.themeColor;
    notifyListeners();
    await _persist();
  }

  /// Whether [password] is the master password of the open vault.
  Future<bool> verifyPassword(String password) async {
    _requireUnlocked();
    await _saveChain;
    try {
      await VaultCrypto.open(_cachedFile!, password);
      return true;
    } on WrongPasswordException {
      return false;
    }
  }

  /// Returns false if [current] is wrong.
  Future<bool> changePassword(String current, String next) async {
    if (!await verifyPassword(current)) return false;
    _session = await VaultCrypto.rewrap(_session!, next, params: kdfParams);
    await _persist();
    return true;
  }

  /// Encrypts every entry into a standalone export file protected by
  /// [password]. The export has its own data key, so it shares nothing with
  /// the live vault and stays readable after the master password changes.
  Future<String> exportEntries(String password) async {
    _requireUnlocked();
    final entries = _entries;
    final session = await VaultCrypto.create(password, params: kdfParams);
    return VaultCrypto.seal(session, {
      'entries': entries.map((e) => e.toJson()).toList(),
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
    }, revision: 1);
  }

  /// Decrypts an export (or a copy of a vault file). Throws
  /// [WrongPasswordException] or [VaultFormatException].
  Future<List<ApiKeyEntry>> readExport(String contents, String password) async {
    final opened = await VaultCrypto.open(contents, password);
    try {
      return (opened.payload['entries'] as List<dynamic>? ?? const [])
          .map((e) => ApiKeyEntry.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      throw const VaultFormatException('Export contains invalid entries');
    }
  }

  /// What [importEntries] would do with [incoming], without changing anything.
  ImportSummary previewImport(List<ApiKeyEntry> incoming) {
    _requireUnlocked();
    return _merge(incoming).$2;
  }

  /// Merges [incoming] into the vault. New entries are added; an entry that
  /// exists in both keeps whichever copy was edited last. Nothing is deleted.
  Future<ImportSummary> importEntries(List<ApiKeyEntry> incoming) async {
    _requireUnlocked();
    final (merged, summary) = _merge(incoming);
    if (summary.added + summary.updated == 0) return summary;
    _entries = _sorted(merged);
    notifyListeners();
    await _persist();
    return summary;
  }

  (List<ApiKeyEntry>, ImportSummary) _merge(List<ApiKeyEntry> incoming) {
    final byId = {for (final e in _entries) e.id: e};
    var added = 0, updated = 0, unchanged = 0;
    for (final e in incoming) {
      final current = byId[e.id];
      if (current == null) {
        added++;
      } else if (e.updatedAt.isAfter(current.updatedAt)) {
        updated++;
      } else {
        unchanged++;
        continue;
      }
      byId[e.id] = e;
    }
    return (
      byId.values.toList(),
      ImportSummary(added: added, updated: updated, unchanged: unchanged),
    );
  }

  /// Call on any user interaction to postpone auto-lock.
  void recordActivity() => _lastActivity = DateTime.now();

  /// Locks if the inactivity timeout has elapsed. Also call on app resume,
  /// since timers may not fire while the app is suspended.
  void checkAutoLock() {
    if (_status != VaultStatus.unlocked) return;
    final idle = DateTime.now().difference(_lastActivity);
    if (idle >= Duration(minutes: _settings.autoLockMinutes)) lock();
  }

  void _onUnlocked() {
    recordActivity();
    _lockTimer?.cancel();
    _lockTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => checkAutoLock(),
    );
    _setStatus(VaultStatus.unlocked);
  }

  Future<void> _persist() {
    final session = _session!;
    final payload = {
      'entries': _entries.map((e) => e.toJson()).toList(),
      'settings': _settings.toJson(),
    };
    final revision = ++_revision;
    return _saveChain = _saveChain.then((_) async {
      final file = await VaultCrypto.seal(session, payload, revision: revision);
      await storage.write(file);
      _cachedFile = file;
    });
  }

  void _requireUnlocked() {
    if (_status != VaultStatus.unlocked || _session == null) {
      throw StateError('Vault is locked');
    }
  }

  static List<ApiKeyEntry> _sorted(Iterable<ApiKeyEntry> entries) =>
      entries.toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  void _setStatus(VaultStatus status) {
    _status = status;
    notifyListeners();
  }

  @override
  void dispose() {
    _lockTimer?.cancel();
    super.dispose();
  }
}

class ImportSummary {
  const ImportSummary({
    required this.added,
    required this.updated,
    required this.unchanged,
  });
  final int added;
  final int updated;
  final int unchanged;
}
