import 'dart:convert';

enum PasswordCategory {
  google('Google'),
  social('Social'),
  banking('Banking'),
  work('Work'),
  shopping('Shopping'),
  other('Other');

  const PasswordCategory(this.wireName);
  final String wireName;

  static PasswordCategory fromString(String? value) {
    final normalized = (value ?? '').trim().toLowerCase();
    for (final cat in PasswordCategory.values) {
      if (cat.name == normalized || cat.wireName.toLowerCase() == normalized) {
        return cat;
      }
    }
    return PasswordCategory.other;
  }

  static PasswordCategory inferFromText(String title, String url) {
    final combined = '$title $url'.toLowerCase();
    if (combined.contains('google') ||
        combined.contains('gmail') ||
        combined.contains('youtube')) {
      return PasswordCategory.google;
    }
    if (combined.contains('instagram') ||
        combined.contains('facebook') ||
        combined.contains('whatsapp') ||
        combined.contains('twitter') ||
        combined.contains('x.com') ||
        combined.contains('telegram') ||
        combined.contains('snapchat') ||
        combined.contains('reddit') ||
        combined.contains('linkedin')) {
      return PasswordCategory.social;
    }
    if (combined.contains('bank') ||
        combined.contains('hdfc') ||
        combined.contains('sbi') ||
        combined.contains('icici') ||
        combined.contains('axis') ||
        combined.contains('kotak') ||
        combined.contains('paytm') ||
        combined.contains('phonepe') ||
        combined.contains('gpay') ||
        combined.contains('paypal') ||
        combined.contains('upi') ||
        combined.contains('card')) {
      return PasswordCategory.banking;
    }
    if (combined.contains('amazon') ||
        combined.contains('flipkart') ||
        combined.contains('myntra') ||
        combined.contains('meesho') ||
        combined.contains('ebay') ||
        combined.contains('shop') ||
        combined.contains('swiggy') ||
        combined.contains('zomato')) {
      return PasswordCategory.shopping;
    }
    if (combined.contains('github') ||
        combined.contains('gitlab') ||
        combined.contains('slack') ||
        combined.contains('jira') ||
        combined.contains('notion') ||
        combined.contains('microsoft') ||
        combined.contains('office') ||
        combined.contains('zoom') ||
        combined.contains('work')) {
      return PasswordCategory.work;
    }
    return PasswordCategory.other;
  }
}

enum VaultItemType {
  document('Documents'),
  photo('Photos'),
  video('Videos'),
  apk('APKs'),
  other('Other Files');

  const VaultItemType(this.defaultFolderName);
  final String defaultFolderName;

  static VaultItemType fromString(String? value) {
    final normalized = (value ?? '').trim().toLowerCase();
    for (final t in VaultItemType.values) {
      if (t.name == normalized ||
          t.defaultFolderName.toLowerCase() == normalized) {
        return t;
      }
    }
    return VaultItemType.other;
  }
}

enum VaultFolderScope {
  passwords,
  vault;

  static VaultFolderScope fromString(String? value) {
    return value == 'vault'
        ? VaultFolderScope.vault
        : VaultFolderScope.passwords;
  }
}

enum SyncStatus {
  localOnly,
  pendingUpload,
  synced,
  cloudOnly,
  error;

  static SyncStatus fromString(String? value) {
    for (final s in SyncStatus.values) {
      if (s.name == value) return s;
    }
    return SyncStatus.localOnly;
  }
}

enum AppThemeModePref {
  dark,
  light,
  system;

  static AppThemeModePref fromString(String? value) {
    for (final m in AppThemeModePref.values) {
      if (m.name == value) return m;
    }
    return AppThemeModePref.dark;
  }
}

enum AppLanguage {
  en,
  hi;

  static AppLanguage fromString(String? value) {
    return value == 'hi' ? AppLanguage.hi : AppLanguage.en;
  }
}

class PasswordEntry {
  const PasswordEntry({
    required this.id,
    required this.title,
    this.url = '',
    this.username = '',
    required this.password,
    this.notes = '',
    this.folderId,
    this.category = PasswordCategory.other,
    this.isFavorite = false,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final String title;
  final String url;
  final String username;
  final String password;
  final String notes;
  final String? folderId;
  final PasswordCategory category;
  final bool isFavorite;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  bool get isDeleted => deletedAt != null;

  PasswordEntry copyWith({
    String? id,
    String? title,
    String? url,
    String? username,
    String? password,
    String? notes,
    Object? folderId = _sentinel,
    PasswordCategory? category,
    bool? isFavorite,
    DateTime? createdAt,
    DateTime? updatedAt,
    Object? deletedAt = _sentinel,
  }) {
    return PasswordEntry(
      id: id ?? this.id,
      title: title ?? this.title,
      url: url ?? this.url,
      username: username ?? this.username,
      password: password ?? this.password,
      notes: notes ?? this.notes,
      folderId: identical(folderId, _sentinel)
          ? this.folderId
          : folderId as String?,
      category: category ?? this.category,
      isFavorite: isFavorite ?? this.isFavorite,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: identical(deletedAt, _sentinel)
          ? this.deletedAt
          : deletedAt as DateTime?,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'url': url,
    'username': username,
    'password': password,
    'notes': notes,
    'folderId': folderId,
    'category': category.name,
    'isFavorite': isFavorite,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
    'deletedAt': deletedAt?.toUtc().toIso8601String(),
  };

  factory PasswordEntry.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now().toUtc();
    return PasswordEntry(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? 'Untitled',
      url: (json['url'] as String?) ?? '',
      username: (json['username'] as String?) ?? '',
      password: (json['password'] as String?) ?? '',
      notes: (json['notes'] as String?) ?? '',
      folderId: json['folderId'] as String?,
      category: PasswordCategory.fromString(json['category'] as String?),
      isFavorite: (json['isFavorite'] as bool?) ?? false,
      createdAt: _parseDate(json['createdAt'], fallback: now),
      updatedAt: _parseDate(json['updatedAt'], fallback: now),
      deletedAt: json['deletedAt'] == null
          ? null
          : _parseDate(json['deletedAt']),
    );
  }
}

class VaultFolder {
  const VaultFolder({
    required this.id,
    required this.name,
    required this.scope,
    this.driveFolderId,
    this.colorKey = 'blue',
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final VaultFolderScope scope;
  final String? driveFolderId;
  final String colorKey;
  final DateTime createdAt;
  final DateTime updatedAt;

  VaultFolder copyWith({
    String? id,
    String? name,
    VaultFolderScope? scope,
    Object? driveFolderId = _sentinel,
    String? colorKey,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return VaultFolder(
      id: id ?? this.id,
      name: name ?? this.name,
      scope: scope ?? this.scope,
      driveFolderId: identical(driveFolderId, _sentinel)
          ? this.driveFolderId
          : driveFolderId as String?,
      colorKey: colorKey ?? this.colorKey,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'scope': scope.name,
    'driveFolderId': driveFolderId,
    'colorKey': colorKey,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };

  factory VaultFolder.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now().toUtc();
    return VaultFolder(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? 'Folder',
      scope: VaultFolderScope.fromString(json['scope'] as String?),
      driveFolderId: json['driveFolderId'] as String?,
      colorKey: (json['colorKey'] as String?) ?? 'blue',
      createdAt: _parseDate(json['createdAt'], fallback: now),
      updatedAt: _parseDate(json['updatedAt'], fallback: now),
    );
  }
}

class VaultMediaItem {
  const VaultMediaItem({
    required this.id,
    required this.name,
    required this.originalFileName,
    required this.extension,
    required this.mimeType,
    required this.type,
    this.folderId,
    this.driveFileId,
    this.webViewLink,
    this.sizeBytes = 0,
    this.localPath,
    this.syncStatus = SyncStatus.localOnly,
    this.sha256,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  static const int autoSyncDocumentMaxBytes = 5 * 1024 * 1024; // 5 MB
  static const int maxSingleFileBytes = 500 * 1024 * 1024; // 500 MB

  final String id;
  final String name;
  final String originalFileName;
  final String extension;
  final String mimeType;
  final VaultItemType type;
  final String? folderId;
  final String? driveFileId;
  final String? webViewLink;
  final int sizeBytes;
  final String? localPath;
  final SyncStatus syncStatus;
  final String? sha256;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  bool get isDeleted => deletedAt != null;
  bool get hasLocalCopy => localPath != null && localPath!.isNotEmpty;
  bool get isAutoSyncEligible =>
      type == VaultItemType.document && sizeBytes <= autoSyncDocumentMaxBytes;

  VaultMediaItem copyWith({
    String? id,
    String? name,
    String? originalFileName,
    String? extension,
    String? mimeType,
    VaultItemType? type,
    Object? folderId = _sentinel,
    Object? driveFileId = _sentinel,
    Object? webViewLink = _sentinel,
    int? sizeBytes,
    Object? localPath = _sentinel,
    SyncStatus? syncStatus,
    Object? sha256 = _sentinel,
    DateTime? createdAt,
    DateTime? updatedAt,
    Object? deletedAt = _sentinel,
  }) {
    return VaultMediaItem(
      id: id ?? this.id,
      name: name ?? this.name,
      originalFileName: originalFileName ?? this.originalFileName,
      extension: extension ?? this.extension,
      mimeType: mimeType ?? this.mimeType,
      type: type ?? this.type,
      folderId: identical(folderId, _sentinel)
          ? this.folderId
          : folderId as String?,
      driveFileId: identical(driveFileId, _sentinel)
          ? this.driveFileId
          : driveFileId as String?,
      webViewLink: identical(webViewLink, _sentinel)
          ? this.webViewLink
          : webViewLink as String?,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      localPath: identical(localPath, _sentinel)
          ? this.localPath
          : localPath as String?,
      syncStatus: syncStatus ?? this.syncStatus,
      sha256: identical(sha256, _sentinel) ? this.sha256 : sha256 as String?,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: identical(deletedAt, _sentinel)
          ? this.deletedAt
          : deletedAt as DateTime?,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'originalFileName': originalFileName,
    'extension': extension,
    'mimeType': mimeType,
    'type': type.name,
    'folderId': folderId,
    'driveFileId': driveFileId,
    'webViewLink': webViewLink,
    'sizeBytes': sizeBytes,
    'localPath': localPath,
    'syncStatus': syncStatus.name,
    'sha256': sha256,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
    'deletedAt': deletedAt?.toUtc().toIso8601String(),
  };

  factory VaultMediaItem.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now().toUtc();
    return VaultMediaItem(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? 'file',
      originalFileName: (json['originalFileName'] as String?) ?? 'file',
      extension: (json['extension'] as String?) ?? '',
      mimeType: (json['mimeType'] as String?) ?? 'application/octet-stream',
      type: VaultItemType.fromString(json['type'] as String?),
      folderId: json['folderId'] as String?,
      driveFileId: json['driveFileId'] as String?,
      webViewLink: json['webViewLink'] as String?,
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      localPath: json['localPath'] as String?,
      syncStatus: SyncStatus.fromString(json['syncStatus'] as String?),
      sha256: json['sha256'] as String?,
      createdAt: _parseDate(json['createdAt'], fallback: now),
      updatedAt: _parseDate(json['updatedAt'], fallback: now),
      deletedAt: json['deletedAt'] == null
          ? null
          : _parseDate(json['deletedAt']),
    );
  }
}

class EncryptedVaultPayload {
  const EncryptedVaultPayload({
    this.schemaVersion = 1,
    required this.passwords,
    required this.passwordFolders,
    required this.updatedAt,
  });

  final int schemaVersion;
  final List<PasswordEntry> passwords;
  final List<VaultFolder> passwordFolders;
  final DateTime updatedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'schemaVersion': schemaVersion,
    'updatedAt': updatedAt.toUtc().toIso8601String(),
    'passwords': passwords.map((e) => e.toJson()).toList(),
    'passwordFolders': passwordFolders.map((e) => e.toJson()).toList(),
  };

  String toJsonString() => jsonEncode(toJson());

  factory EncryptedVaultPayload.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now().toUtc();
    final rawPasswords =
        (json['passwords'] as List<dynamic>?) ?? const <dynamic>[];
    final rawFolders =
        (json['passwordFolders'] as List<dynamic>?) ?? const <dynamic>[];
    return EncryptedVaultPayload(
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 1,
      passwords: rawPasswords
          .whereType<Map<String, dynamic>>()
          .map(PasswordEntry.fromJson)
          .toList(),
      passwordFolders: rawFolders
          .whereType<Map<String, dynamic>>()
          .map(VaultFolder.fromJson)
          .toList(),
      updatedAt: _parseDate(json['updatedAt'], fallback: now),
    );
  }
}

class VaultManifest {
  const VaultManifest({
    this.schemaVersion = 1,
    required this.saltBase64,
    this.pbkdf2Iterations = 120000,
    required this.wrappedDek,
    required this.verificationToken,
    this.rootDriveFolderId,
    this.defaultDriveFolders = const <String, String>{},
    required this.updatedAt,
    this.lastPayloadHash,
  });

  final int schemaVersion;
  final String saltBase64;
  final int pbkdf2Iterations;
  final Map<String, dynamic> wrappedDek;
  final Map<String, dynamic> verificationToken;
  final String? rootDriveFolderId;
  final Map<String, String> defaultDriveFolders;
  final DateTime updatedAt;
  final String? lastPayloadHash;

  VaultManifest copyWith({
    int? schemaVersion,
    String? saltBase64,
    int? pbkdf2Iterations,
    Map<String, dynamic>? wrappedDek,
    Map<String, dynamic>? verificationToken,
    Object? rootDriveFolderId = _sentinel,
    Map<String, String>? defaultDriveFolders,
    DateTime? updatedAt,
    Object? lastPayloadHash = _sentinel,
  }) {
    return VaultManifest(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      saltBase64: saltBase64 ?? this.saltBase64,
      pbkdf2Iterations: pbkdf2Iterations ?? this.pbkdf2Iterations,
      wrappedDek: wrappedDek ?? this.wrappedDek,
      verificationToken: verificationToken ?? this.verificationToken,
      rootDriveFolderId: identical(rootDriveFolderId, _sentinel)
          ? this.rootDriveFolderId
          : rootDriveFolderId as String?,
      defaultDriveFolders: defaultDriveFolders ?? this.defaultDriveFolders,
      updatedAt: updatedAt ?? this.updatedAt,
      lastPayloadHash: identical(lastPayloadHash, _sentinel)
          ? this.lastPayloadHash
          : lastPayloadHash as String?,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'schemaVersion': schemaVersion,
    'saltBase64': saltBase64,
    'pbkdf2Iterations': pbkdf2Iterations,
    'wrappedDek': wrappedDek,
    'verificationToken': verificationToken,
    'rootDriveFolderId': rootDriveFolderId,
    'defaultDriveFolders': defaultDriveFolders,
    'updatedAt': updatedAt.toUtc().toIso8601String(),
    'lastPayloadHash': lastPayloadHash,
  };

  factory VaultManifest.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now().toUtc();
    final rawDefaults = json['defaultDriveFolders'];
    final defaults = <String, String>{};
    if (rawDefaults is Map) {
      for (final entry in rawDefaults.entries) {
        if (entry.key is String && entry.value is String) {
          defaults[entry.key as String] = entry.value as String;
        }
      }
    }
    return VaultManifest(
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 1,
      saltBase64: (json['saltBase64'] as String?) ?? '',
      pbkdf2Iterations: (json['pbkdf2Iterations'] as num?)?.toInt() ?? 120000,
      wrappedDek: Map<String, dynamic>.from(
        (json['wrappedDek'] as Map?) ?? const <String, dynamic>{},
      ),
      verificationToken: Map<String, dynamic>.from(
        (json['verificationToken'] as Map?) ?? const <String, dynamic>{},
      ),
      rootDriveFolderId: json['rootDriveFolderId'] as String?,
      defaultDriveFolders: defaults,
      updatedAt: _parseDate(json['updatedAt'], fallback: now),
      lastPayloadHash: json['lastPayloadHash'] as String?,
    );
  }
}

class DriveStorageQuota {
  const DriveStorageQuota({
    required this.usageBytes,
    this.limitBytes = 0,
    this.usageInDriveBytes = 0,
  });

  final int usageBytes;
  final int limitBytes;
  final int usageInDriveBytes;

  bool get hasLimit => limitBytes > 0;
  double get fraction =>
      limitBytes > 0 ? (usageBytes / limitBytes).clamp(0.0, 1.0) : 0.0;

  String get formattedSummary {
    final used = FileNameHelper.formatBytes(usageBytes);
    if (limitBytes <= 0) return used;
    return '$used / ${FileNameHelper.formatBytes(limitBytes)}';
  }

  factory DriveStorageQuota.fromJson(Map<String, dynamic> json) {
    final rawQuota = json['storageQuota'];
    final map = rawQuota is Map<String, dynamic> ? rawQuota : json;
    return DriveStorageQuota(
      usageBytes: int.tryParse('${map['usage'] ?? 0}') ?? 0,
      limitBytes: int.tryParse('${map['limit'] ?? 0}') ?? 0,
      usageInDriveBytes: int.tryParse('${map['usageInDrive'] ?? 0}') ?? 0,
    );
  }
}

class DriveBrowserItem {
  const DriveBrowserItem({
    required this.id,
    required this.name,
    required this.mimeType,
    this.sizeBytes = 0,
    this.modifiedTime,
    this.webViewLink,
    this.thumbnailLink,
    this.iconLink,
    this.parents = const <String>[],
  });

  static const String folderMime = 'application/vnd.google-apps.folder';

  final String id;
  final String name;
  final String mimeType;
  final int sizeBytes;
  final DateTime? modifiedTime;
  final String? webViewLink;
  final String? thumbnailLink;
  final String? iconLink;
  final List<String> parents;

  bool get isFolder => mimeType == folderMime;
  String get extension => FileNameHelper.extractExtension(name);
  VaultItemType get inferredType => FileNameHelper.inferVaultType(extension);

  factory DriveBrowserItem.fromJson(Map<String, dynamic> json) {
    final rawParents = json['parents'];
    final parents = rawParents is List
        ? rawParents.whereType<String>().toList()
        : const <String>[];
    final modStr = json['modifiedTime'] as String?;
    return DriveBrowserItem(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? 'Untitled',
      mimeType: (json['mimeType'] as String?) ?? 'application/octet-stream',
      sizeBytes: int.tryParse('${json['size'] ?? 0}') ?? 0,
      modifiedTime: modStr == null ? null : DateTime.tryParse(modStr)?.toUtc(),
      webViewLink: json['webViewLink'] as String?,
      thumbnailLink: json['thumbnailLink'] as String?,
      iconLink: json['iconLink'] as String?,
      parents: parents,
    );
  }
}

class BootFlags {
  const BootFlags({
    this.isVaultSetup = false,
    this.appLockEnabled = true,
    this.themeMode = AppThemeModePref.dark,
    this.language = AppLanguage.en,
    this.autoLockSeconds = 60,
    this.clipboardClearSeconds = 30,
    this.screenshotBlockEnabled = false,
    this.wifiOnlyMediaUploads = true,
    this.googleEmail,
    this.googleDisplayName,
    this.googlePhotoUrl,
    this.driveQuotaUsedBytes,
    this.driveQuotaLimitBytes,
    this.lastSyncedAtMs,
    this.rootDriveFolderId,
  });

  final bool isVaultSetup;
  final bool appLockEnabled;
  final AppThemeModePref themeMode;
  final AppLanguage language;

  /// `0` means lock immediately on background.
  final int autoLockSeconds;

  /// `0` means off.
  final int clipboardClearSeconds;
  final bool screenshotBlockEnabled;
  final bool wifiOnlyMediaUploads;
  final String? googleEmail;
  final String? googleDisplayName;
  final String? googlePhotoUrl;
  final int? driveQuotaUsedBytes;
  final int? driveQuotaLimitBytes;
  final int? lastSyncedAtMs;
  final String? rootDriveFolderId;

  DateTime? get lastSyncedAt => lastSyncedAtMs == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(lastSyncedAtMs!, isUtc: true);

  DriveStorageQuota? get cachedQuota => driveQuotaUsedBytes == null
      ? null
      : DriveStorageQuota(
          usageBytes: driveQuotaUsedBytes!,
          limitBytes: driveQuotaLimitBytes ?? 0,
        );

  BootFlags copyWith({
    bool? isVaultSetup,
    bool? appLockEnabled,
    AppThemeModePref? themeMode,
    AppLanguage? language,
    int? autoLockSeconds,
    int? clipboardClearSeconds,
    bool? screenshotBlockEnabled,
    bool? wifiOnlyMediaUploads,
    Object? googleEmail = _sentinel,
    Object? googleDisplayName = _sentinel,
    Object? googlePhotoUrl = _sentinel,
    Object? driveQuotaUsedBytes = _sentinel,
    Object? driveQuotaLimitBytes = _sentinel,
    Object? lastSyncedAtMs = _sentinel,
    Object? rootDriveFolderId = _sentinel,
  }) {
    return BootFlags(
      isVaultSetup: isVaultSetup ?? this.isVaultSetup,
      appLockEnabled: appLockEnabled ?? this.appLockEnabled,
      themeMode: themeMode ?? this.themeMode,
      language: language ?? this.language,
      autoLockSeconds: autoLockSeconds ?? this.autoLockSeconds,
      clipboardClearSeconds:
          clipboardClearSeconds ?? this.clipboardClearSeconds,
      screenshotBlockEnabled:
          screenshotBlockEnabled ?? this.screenshotBlockEnabled,
      wifiOnlyMediaUploads: wifiOnlyMediaUploads ?? this.wifiOnlyMediaUploads,
      googleEmail: identical(googleEmail, _sentinel)
          ? this.googleEmail
          : googleEmail as String?,
      googleDisplayName: identical(googleDisplayName, _sentinel)
          ? this.googleDisplayName
          : googleDisplayName as String?,
      googlePhotoUrl: identical(googlePhotoUrl, _sentinel)
          ? this.googlePhotoUrl
          : googlePhotoUrl as String?,
      driveQuotaUsedBytes: identical(driveQuotaUsedBytes, _sentinel)
          ? this.driveQuotaUsedBytes
          : driveQuotaUsedBytes as int?,
      driveQuotaLimitBytes: identical(driveQuotaLimitBytes, _sentinel)
          ? this.driveQuotaLimitBytes
          : driveQuotaLimitBytes as int?,
      lastSyncedAtMs: identical(lastSyncedAtMs, _sentinel)
          ? this.lastSyncedAtMs
          : lastSyncedAtMs as int?,
      rootDriveFolderId: identical(rootDriveFolderId, _sentinel)
          ? this.rootDriveFolderId
          : rootDriveFolderId as String?,
    );
  }
}

class FileNameHelper {
  FileNameHelper._();

  static String extractExtension(String fileName) {
    final trimmed = fileName.trim();
    final lastDot = trimmed.lastIndexOf('.');
    if (lastDot <= 0 || lastDot == trimmed.length - 1) return '';
    return trimmed.substring(lastDot + 1).toLowerCase();
  }

  static String stripExtension(String fileName) {
    final trimmed = fileName.trim();
    final lastDot = trimmed.lastIndexOf('.');
    if (lastDot <= 0 || lastDot == trimmed.length - 1) return trimmed;
    return trimmed.substring(0, lastDot);
  }

  static String sanitizeFileName(String name) {
    final cleaned = name
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return cleaned.isEmpty ? 'Untitled' : cleaned;
  }

  /// Renames a Vault item while strictly preserving its original extension.
  static String renamePreservingExtension(
    String requestedName,
    String originalExtension,
  ) {
    final ext = originalExtension.replaceAll('.', '').trim().toLowerCase();
    var clean = sanitizeFileName(requestedName);
    if (ext.isEmpty) return clean;

    final suffix = '.$ext';
    if (clean.toLowerCase().endsWith(suffix)) {
      final base = clean.substring(0, clean.length - suffix.length).trim();
      if (base.isEmpty) return 'Untitled$suffix';
      return '$base$suffix';
    }
    // Strip any accidental trailing dot before appending canonical extension.
    clean = clean.replaceAll(RegExp(r'\.+$'), '').trim();
    if (clean.isEmpty) clean = 'Untitled';
    return '$clean$suffix';
  }

  static VaultItemType inferVaultType(String extension) {
    final ext = extension.replaceAll('.', '').trim().toLowerCase();
    if (ext == 'apk') return VaultItemType.apk;
    const photoExts = <String>{
      'jpg',
      'jpeg',
      'png',
      'webp',
      'gif',
      'heic',
      'heif',
      'bmp',
      'avif',
    };
    const videoExts = <String>{
      'mp4',
      'mkv',
      'mov',
      'avi',
      'webm',
      '3gp',
      'm4v',
      'wmv',
      'flv',
    };
    const documentExts = <String>{
      'pdf',
      'doc',
      'docx',
      'xls',
      'xlsx',
      'ppt',
      'pptx',
      'txt',
      'csv',
    };
    if (photoExts.contains(ext)) return VaultItemType.photo;
    if (videoExts.contains(ext)) return VaultItemType.video;
    if (documentExts.contains(ext)) return VaultItemType.document;
    return VaultItemType.other;
  }

  static String mimeTypeForExtension(String extension) {
    final ext = extension.replaceAll('.', '').trim().toLowerCase();
    switch (ext) {
      case 'apk':
        return 'application/vnd.android.package-archive';
      case 'pdf':
        return 'application/pdf';
      case 'txt':
        return 'text/plain';
      case 'csv':
        return 'text/csv';
      case 'md':
        return 'text/markdown';
      case 'json':
        return 'application/json';
      case 'xml':
        return 'application/xml';
      case 'doc':
        return 'application/msword';
      case 'docx':
        return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      case 'xls':
        return 'application/vnd.ms-excel';
      case 'xlsx':
        return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
      case 'ppt':
        return 'application/vnd.ms-powerpoint';
      case 'pptx':
        return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
      case 'zip':
        return 'application/zip';
      case 'rar':
        return 'application/vnd.rar';
      case '7z':
        return 'application/x-7z-compressed';
      case 'tar':
        return 'application/x-tar';
      case 'gz':
        return 'application/gzip';
      case 'mp3':
        return 'audio/mpeg';
      case 'wav':
        return 'audio/wav';
      case 'm4a':
        return 'audio/mp4';
      case 'ogg':
        return 'audio/ogg';
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      case 'gif':
        return 'image/gif';
      case 'heic':
      case 'heif':
        return 'image/heic';
      case 'bmp':
        return 'image/bmp';
      case 'avif':
        return 'image/avif';
      case 'mp4':
        return 'video/mp4';
      case 'mov':
        return 'video/quicktime';
      case 'mkv':
        return 'video/x-matroska';
      case 'webm':
        return 'video/webm';
      case 'avi':
        return 'video/x-msvideo';
      case '3gp':
        return 'video/3gpp';
      default:
        return 'application/octet-stream';
    }
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}

const Object _sentinel = Object();

DateTime _parseDate(dynamic value, {DateTime? fallback}) {
  if (value is String) {
    final parsed = DateTime.tryParse(value);
    if (parsed != null) return parsed.toUtc();
  }
  return (fallback ?? DateTime.now()).toUtc();
}
