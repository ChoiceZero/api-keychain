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
    notifyListeners();
    await _persist();
  }

  /// Returns false if [current] is wrong.
  Future<bool> changePassword(String current, String next) async {
    _requireUnlocked();
    await _saveChain;
    try {
      await VaultCrypto.open(_cachedFile!, current);
    } on WrongPasswordException {
      return false;
    }
    _session = await VaultCrypto.rewrap(_session!, next, params: kdfParams);
    await _persist();
    return true;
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
