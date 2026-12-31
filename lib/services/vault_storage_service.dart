import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as hash_crypto;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../models/vault_models.dart';

class FileTooLargeException implements Exception {
  const FileTooLargeException(this.sizeBytes, this.maxBytes);
  final int sizeBytes;
  final int maxBytes;

  @override
  String toString() =>
      'File size ${FileNameHelper.formatBytes(sizeBytes)} exceeds ${FileNameHelper.formatBytes(maxBytes)} limit.';
}

/// Manages fast boot flags (`SharedPreferences`), atomic local storage of the
/// encrypted password vault, vault manifest, and unencrypted local media cache
/// under `getApplicationDocumentsDirectory()/vault_media/`.
class VaultStorageService {
  VaultStorageService({this._prefs});

  static const String _kIsSetup = 'is_vault_setup';
  static const String _kAppLock = 'app_lock_enabled';
  static const String _kThemeMode = 'theme_mode';
  static const String _kLanguage = 'language';
  static const String _kAutoLockSeconds = 'auto_lock_seconds';
  static const String _kClipboardClearSeconds = 'clipboard_clear_seconds';
  static const String _kScreenshotBlock = 'screenshot_block_enabled';
  static const String _kWifiOnlyMedia = 'wifi_only_media_uploads';
  static const String _kGoogleEmail = 'google_email';
  static const String _kGoogleDisplayName = 'google_display_name';
  static const String _kGooglePhotoUrl = 'google_photo_url';
  static const String _kDriveQuotaUsed = 'drive_quota_used_bytes';
  static const String _kDriveQuotaLimit = 'drive_quota_limit_bytes';
  static const String _kLastSyncedMs = 'last_synced_at_ms';
  static const String _kRootDriveFolderId = 'root_drive_folder_id';

  static const String manifestFileName = 'vault_manifest.json';
  static const String encryptedPasswordsFileName = 'passwords_store.enc';
  static const String mediaIndexFileName = 'vault_media_index.json';
  static const String vaultMediaDirName = 'vault_media';

  static const Uuid _uuid = Uuid();

  SharedPreferences? _prefs;
  Directory? _docsDir;

  Future<SharedPreferences> _ensurePrefs() async {
    return _prefs ??= await SharedPreferences.getInstance();
  }

  Future<Directory> _ensureDocsDir() async {
    return _docsDir ??= await getApplicationDocumentsDirectory();
  }

  Future<Directory> getVaultMediaDirectory() async {
    final docs = await _ensureDocsDir();
    final dir = Directory('${docs.path}/$vaultMediaDirName');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Fast startup read — zero network, zero crypto, zero heavy disk scans.
  Future<BootFlags> loadBootFlags() async {
    final prefs = await _ensurePrefs();
    return BootFlags(
      isVaultSetup: prefs.getBool(_kIsSetup) ?? false,
      appLockEnabled: prefs.getBool(_kAppLock) ?? true,
      themeMode: AppThemeModePref.fromString(prefs.getString(_kThemeMode)),
      language: AppLanguage.fromString(prefs.getString(_kLanguage)),
      autoLockSeconds: prefs.getInt(_kAutoLockSeconds) ?? 60,
      clipboardClearSeconds: prefs.getInt(_kClipboardClearSeconds) ?? 30,
      screenshotBlockEnabled: prefs.getBool(_kScreenshotBlock) ?? false,
      wifiOnlyMediaUploads: prefs.getBool(_kWifiOnlyMedia) ?? true,
      googleEmail: prefs.getString(_kGoogleEmail),
      googleDisplayName: prefs.getString(_kGoogleDisplayName),
      googlePhotoUrl: prefs.getString(_kGooglePhotoUrl),
      driveQuotaUsedBytes: prefs.getInt(_kDriveQuotaUsed),
      driveQuotaLimitBytes: prefs.getInt(_kDriveQuotaLimit),
      lastSyncedAtMs: prefs.getInt(_kLastSyncedMs),
      rootDriveFolderId: prefs.getString(_kRootDriveFolderId),
    );
  }

  Future<void> saveBootFlags(BootFlags flags) async {
    final prefs = await _ensurePrefs();
    await Future.wait<bool>(<Future<bool>>[
      prefs.setBool(_kIsSetup, flags.isVaultSetup),
      prefs.setBool(_kAppLock, flags.appLockEnabled),
      prefs.setString(_kThemeMode, flags.themeMode.name),
      prefs.setString(_kLanguage, flags.language.name),
      prefs.setInt(_kAutoLockSeconds, flags.autoLockSeconds),
      prefs.setInt(_kClipboardClearSeconds, flags.clipboardClearSeconds),
      prefs.setBool(_kScreenshotBlock, flags.screenshotBlockEnabled),
      prefs.setBool(_kWifiOnlyMedia, flags.wifiOnlyMediaUploads),
      if (flags.googleEmail != null && flags.googleEmail!.isNotEmpty)
        prefs.setString(_kGoogleEmail, flags.googleEmail!)
      else
        prefs.remove(_kGoogleEmail),
      if (flags.googleDisplayName != null &&
          flags.googleDisplayName!.isNotEmpty)
        prefs.setString(_kGoogleDisplayName, flags.googleDisplayName!)
      else
        prefs.remove(_kGoogleDisplayName),
      if (flags.googlePhotoUrl != null && flags.googlePhotoUrl!.isNotEmpty)
        prefs.setString(_kGooglePhotoUrl, flags.googlePhotoUrl!)
      else
        prefs.remove(_kGooglePhotoUrl),
      if (flags.driveQuotaUsedBytes != null)
        prefs.setInt(_kDriveQuotaUsed, flags.driveQuotaUsedBytes!)
      else
        prefs.remove(_kDriveQuotaUsed),
      if (flags.driveQuotaLimitBytes != null)
        prefs.setInt(_kDriveQuotaLimit, flags.driveQuotaLimitBytes!)
      else
        prefs.remove(_kDriveQuotaLimit),
      if (flags.lastSyncedAtMs != null)
        prefs.setInt(_kLastSyncedMs, flags.lastSyncedAtMs!)
      else
        prefs.remove(_kLastSyncedMs),
      if (flags.rootDriveFolderId != null &&
          flags.rootDriveFolderId!.isNotEmpty)
        prefs.setString(_kRootDriveFolderId, flags.rootDriveFolderId!)
      else
        prefs.remove(_kRootDriveFolderId),
    ]);
  }

  Future<void> _writeTextAtomic(String fileName, String content) async {
    final docs = await _ensureDocsDir();
    final target = File('${docs.path}/$fileName');
    final tmp = File('${docs.path}/$fileName.tmp');
    await tmp.writeAsString(content, flush: true);
    if (await target.exists()) {
      await target.delete();
    }
    await tmp.rename(target.path);
  }

  Future<String?> _readTextIfExists(String fileName) async {
    final docs = await _ensureDocsDir();
    final file = File('${docs.path}/$fileName');
    if (!await file.exists()) return null;
    return file.readAsString();
  }

  Future<VaultManifest?> loadManifest() async {
    final raw = await _readTextIfExists(manifestFileName);
    if (raw == null || raw.trim().isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return null;
    return VaultManifest.fromJson(decoded);
  }

  Future<void> saveManifest(VaultManifest manifest) async {
    await _writeTextAtomic(manifestFileName, jsonEncode(manifest.toJson()));
  }

  Future<String?> loadEncryptedPasswordsEnvelope() async {
    return _readTextIfExists(encryptedPasswordsFileName);
  }

  Future<void> saveEncryptedPasswordsEnvelope(String envelopeJson) async {
    await _writeTextAtomic(encryptedPasswordsFileName, envelopeJson);
  }

  Future<({List<VaultMediaItem> items, List<VaultFolder> vaultFolders})>
  loadMediaIndex() async {
    final raw = await _readTextIfExists(mediaIndexFileName);
    if (raw == null || raw.trim().isEmpty) {
      return (items: <VaultMediaItem>[], vaultFolders: <VaultFolder>[]);
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return (items: <VaultMediaItem>[], vaultFolders: <VaultFolder>[]);
      }
      final rawItems =
          (decoded['items'] as List<dynamic>?) ?? const <dynamic>[];
      final rawFolders =
          (decoded['vaultFolders'] as List<dynamic>?) ?? const <dynamic>[];
      return (
        items: rawItems
            .whereType<Map<String, dynamic>>()
            .map(VaultMediaItem.fromJson)
            .toList(),
        vaultFolders: rawFolders
            .whereType<Map<String, dynamic>>()
            .map(VaultFolder.fromJson)
            .toList(),
      );
    } catch (_) {
      return (items: <VaultMediaItem>[], vaultFolders: <VaultFolder>[]);
    }
  }

  Future<void> saveMediaIndex({
    required List<VaultMediaItem> items,
    required List<VaultFolder> vaultFolders,
  }) async {
    final payload = <String, dynamic>{
      'schemaVersion': 1,
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
      'items': items.map((e) => e.toJson()).toList(),
      'vaultFolders': vaultFolders.map((e) => e.toJson()).toList(),
    };
    await _writeTextAtomic(mediaIndexFileName, jsonEncode(payload));
  }

  /// Imports a picked file into app-private unencrypted `vault_media/` via streaming
  /// copy so large files never blow up RAM. Rejects files > 100 MB cleanly.
  Future<VaultMediaItem> importLocalFile({
    required Stream<List<int>> byteStream,
    required String originalFileName,
    required String customDisplayName,
    required int knownSizeBytes,
    String? folderId,
    VaultItemType? explicitType,
  }) async {
    if (knownSizeBytes > VaultMediaItem.maxSingleFileBytes) {
      throw FileTooLargeException(
        knownSizeBytes,
        VaultMediaItem.maxSingleFileBytes,
      );
    }

    final ext = FileNameHelper.extractExtension(originalFileName);
    final preservedName = FileNameHelper.renamePreservingExtension(
      customDisplayName.trim().isEmpty
          ? FileNameHelper.stripExtension(originalFileName)
          : customDisplayName,
      ext,
    );
    final id = _uuid.v4();
    final mediaDir = await getVaultMediaDirectory();
    final safeStoredName = ext.isEmpty ? id : '$id.$ext';
    final destFile = File('${mediaDir.path}/$safeStoredName');

    final sink = destFile.openWrite();
    var totalWritten = 0;
    try {
      await for (final chunk in byteStream) {
        totalWritten += chunk.length;
        if (totalWritten > VaultMediaItem.maxSingleFileBytes) {
          await sink.close();
          if (await destFile.exists()) await destFile.delete();
          throw FileTooLargeException(
            totalWritten,
            VaultMediaItem.maxSingleFileBytes,
          );
        }
        sink.add(chunk);
      }
      await sink.flush();
      await sink.close();
    } catch (e) {
      await sink.close();
      if (await destFile.exists()) await destFile.delete();
      rethrow;
    }

    final type = explicitType ?? FileNameHelper.inferVaultType(ext);
    final mime = FileNameHelper.mimeTypeForExtension(ext);
    final sha = await computeFileSha256(destFile);
    final now = DateTime.now().toUtc();

    return VaultMediaItem(
      id: id,
      name: preservedName,
      originalFileName: originalFileName,
      extension: ext,
      mimeType: mime,
      type: type,
      folderId: folderId,
      sizeBytes: totalWritten,
      localPath: destFile.path,
      syncStatus: SyncStatus.pendingUpload,
      sha256: sha,
      createdAt: now,
      updatedAt: now,
    );
  }

  Future<String> computeFileSha256(File file) async {
    final digest = await hash_crypto.sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  Future<String> buildDownloadDestinationPath(
    String itemId,
    String extension,
  ) async {
    final dir = await getVaultMediaDirectory();
    final ext = extension.replaceAll('.', '').toLowerCase();
    return ext.isEmpty ? '${dir.path}/$itemId' : '${dir.path}/$itemId.$ext';
  }

  Future<void> deleteLocalFileIfPresent(String? localPath) async {
    if (localPath == null || localPath.isEmpty) return;
    final file = File(localPath);
    if (await file.exists()) {
      await file.delete();
    }
  }

  Future<int> getLocalMediaCacheBytes() async {
    final dir = await getVaultMediaDirectory();
    if (!await dir.exists()) return 0;
    var total = 0;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File) {
        total += await entity.length();
      }
    }
    return total;
  }

  /// Wipes all local vault data, media cache, and resets boot flags.
  Future<void> wipeAllLocalVaultData() async {
    final docs = await _ensureDocsDir();
    for (final name in <String>[
      manifestFileName,
      encryptedPasswordsFileName,
      mediaIndexFileName,
    ]) {
      final f = File('${docs.path}/$name');
      if (await f.exists()) await f.delete();
    }
    final mediaDir = Directory('${docs.path}/$vaultMediaDirName');
    if (await mediaDir.exists()) {
      await mediaDir.delete(recursive: true);
    }
    final prefs = await _ensurePrefs();
    await prefs.clear();
  }
}
