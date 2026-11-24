import 'dart:math';

/// One stored secret.
class ApiKeyEntry {
  const ApiKeyEntry({
    required this.id,
    required this.name,
    required this.secret,
    this.service = '',
    this.notes = '',
    required this.createdAt,
    required this.updatedAt,
  });

  factory ApiKeyEntry.create({
    required String name,
    required String secret,
    String service = '',
    String notes = '',
  }) {
    final now = DateTime.now().toUtc();
    return ApiKeyEntry(
      id: _randomId(),
      name: name,
      secret: secret,
      service: service,
      notes: notes,
      createdAt: now,
      updatedAt: now,
    );
  }

  final String id;
  final String name;
  final String secret;
  final String service;
  final String notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  ApiKeyEntry copyWith({
    String? name,
    String? secret,
    String? service,
    String? notes,
  }) => ApiKeyEntry(
    id: id,
    name: name ?? this.name,
    secret: secret ?? this.secret,
    service: service ?? this.service,
    notes: notes ?? this.notes,
    createdAt: createdAt,
    updatedAt: DateTime.now().toUtc(),
  );

  bool matches(String query) {
    final q = query.toLowerCase();
    return name.toLowerCase().contains(q) ||
        service.toLowerCase().contains(q) ||
        notes.toLowerCase().contains(q);
  }

  /// A recognisable but non-revealing preview, e.g. `sk-p••••••••3f9a`.
  String get maskedSecret {
    const dots = '••••••••';
    if (secret.length < 16) return dots;
    return '${secret.substring(0, 4)}$dots${secret.substring(secret.length - 4)}';
  }

  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'secret': secret,
    'service': service,
    'notes': notes,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  static ApiKeyEntry fromJson(Map<String, dynamic> json) => ApiKeyEntry(
    id: json['id'] as String,
    name: json['name'] as String,
    secret: json['secret'] as String,
    service: (json['service'] as String?) ?? '',
    notes: (json['notes'] as String?) ?? '',
    createdAt: DateTime.parse(json['createdAt'] as String),
    updatedAt: DateTime.parse(json['updatedAt'] as String),
  );

  static String _randomId() {
    final rng = Random.secure();
    return List.generate(
      16,
      (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }
}

/// User preferences, stored inside the encrypted payload.
class VaultSettings {
  const VaultSettings({
    this.autoLockMinutes = 5,
    this.clipboardClearSeconds = 30,
  });

  final int autoLockMinutes;
  final int clipboardClearSeconds;

  static const autoLockChoices = [1, 5, 15, 60];
  static const clipboardChoices = [15, 30, 60, 120];

  VaultSettings copyWith({int? autoLockMinutes, int? clipboardClearSeconds}) =>
      VaultSettings(
        autoLockMinutes: autoLockMinutes ?? this.autoLockMinutes,
        clipboardClearSeconds:
            clipboardClearSeconds ?? this.clipboardClearSeconds,
      );

  Map<String, Object> toJson() => {
    'autoLockMinutes': autoLockMinutes,
    'clipboardClearSeconds': clipboardClearSeconds,
  };

  static VaultSettings fromJson(Map<String, dynamic>? json) => VaultSettings(
    autoLockMinutes: (json?['autoLockMinutes'] as int?) ?? 5,
    clipboardClearSeconds: (json?['clipboardClearSeconds'] as int?) ?? 30,
  );
}
