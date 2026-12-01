import 'dart:math';

/// Wraps a value for [ApiKeyEntry.copyWith], so a field can be set to null.
typedef Nullable<T> = T? Function();

/// One stored secret.
class ApiKeyEntry {
  const ApiKeyEntry({
    required this.id,
    required this.name,
    required this.secret,
    this.service = '',
    this.notes = '',
    this.spendingLimit = '',
    this.expiresAt,
    this.deleteAt,
    required this.createdAt,
    required this.updatedAt,
  });

  factory ApiKeyEntry.create({
    required String name,
    required String secret,
    String service = '',
    String notes = '',
    String spendingLimit = '',
    DateTime? expiresAt,
    DateTime? deleteAt,
  }) {
    final now = DateTime.now().toUtc();
    return ApiKeyEntry(
      id: _randomId(),
      name: name,
      secret: secret,
      service: service,
      notes: notes,
      spendingLimit: spendingLimit,
      expiresAt: expiresAt,
      deleteAt: deleteAt,
      createdAt: now,
      updatedAt: now,
    );
  }

  final String id;
  final String name;
  final String secret;
  final String service;
  final String notes;

  /// Free text, e.g. `$50 / month`. Empty when not set.
  final String spendingLimit;

  /// The day the provider stops accepting the key. A date, kept at UTC
  /// midnight.
  final DateTime? expiresAt;

  /// The day the person plans to revoke and delete the key. A date, kept at
  /// UTC midnight. The app reminds; it never deletes on its own.
  final DateTime? deleteAt;

  final DateTime createdAt;
  final DateTime updatedAt;

  ApiKeyEntry copyWith({
    String? name,
    String? secret,
    String? service,
    String? notes,
    String? spendingLimit,
    Nullable<DateTime>? expiresAt,
    Nullable<DateTime>? deleteAt,
  }) => ApiKeyEntry(
    id: id,
    name: name ?? this.name,
    secret: secret ?? this.secret,
    service: service ?? this.service,
    notes: notes ?? this.notes,
    spendingLimit: spendingLimit ?? this.spendingLimit,
    expiresAt: expiresAt == null ? this.expiresAt : expiresAt(),
    deleteAt: deleteAt == null ? this.deleteAt : deleteAt(),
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
    if (spendingLimit.isNotEmpty) 'spendingLimit': spendingLimit,
    if (expiresAt != null) 'expiresAt': expiresAt!.toIso8601String(),
    if (deleteAt != null) 'deleteAt': deleteAt!.toIso8601String(),
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  static ApiKeyEntry fromJson(Map<String, dynamic> json) => ApiKeyEntry(
    id: json['id'] as String,
    name: json['name'] as String,
    secret: json['secret'] as String,
    service: (json['service'] as String?) ?? '',
    notes: (json['notes'] as String?) ?? '',
    spendingLimit: (json['spendingLimit'] as String?) ?? '',
    expiresAt: _date(json['expiresAt']),
    deleteAt: _date(json['deleteAt']),
    createdAt: DateTime.parse(json['createdAt'] as String),
    updatedAt: DateTime.parse(json['updatedAt'] as String),
  );

  static DateTime? _date(Object? value) =>
      value is String ? DateTime.parse(value) : null;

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
    this.themeColor = systemThemeColor,
  });

  final int autoLockMinutes;
  final int clipboardClearSeconds;

  /// ARGB seed of the app's color scheme, or [systemThemeColor] to follow the
  /// platform's accent color.
  final int themeColor;

  static const autoLockChoices = [1, 5, 15, 60];
  static const clipboardChoices = [15, 30, 60, 120];

  static const systemThemeColor = 0;
  static const themeColorChoices = {
    systemThemeColor: 'System',
    0xFF0D9488: 'Teal',
    0xFF1E88E5: 'Blue',
    0xFF3F51B5: 'Indigo',
    0xFF7E57C2: 'Purple',
    0xFFD81B60: 'Pink',
    0xFFE53935: 'Red',
    0xFFF4511E: 'Orange',
    0xFFFFB300: 'Amber',
    0xFF43A047: 'Green',
    0xFF607D8B: 'Slate',
  };

  VaultSettings copyWith({
    int? autoLockMinutes,
    int? clipboardClearSeconds,
    int? themeColor,
  }) => VaultSettings(
    autoLockMinutes: autoLockMinutes ?? this.autoLockMinutes,
    clipboardClearSeconds: clipboardClearSeconds ?? this.clipboardClearSeconds,
    themeColor: themeColor ?? this.themeColor,
  );

  Map<String, Object> toJson() => {
    'autoLockMinutes': autoLockMinutes,
    'clipboardClearSeconds': clipboardClearSeconds,
    'themeColor': themeColor,
  };

  static VaultSettings fromJson(Map<String, dynamic>? json) {
    final color = json?['themeColor'] as int?;
    return VaultSettings(
      autoLockMinutes: (json?['autoLockMinutes'] as int?) ?? 5,
      clipboardClearSeconds: (json?['clipboardClearSeconds'] as int?) ?? 30,
      themeColor: themeColorChoices.containsKey(color)
          ? color!
          : systemThemeColor,
    );
  }
}
