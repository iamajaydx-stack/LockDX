import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/vault_models.dart';

enum FileViewerKind { photo, video, pdf, text, apk, external }

/// Smart preview cache (`lockdx_cache/`, 200 MB LRU limit), viewer routing,
/// Google Workspace PDF export detection, and multi-account `authuser` Drive URL builder.
class PreviewCacheService {
  PreviewCacheService({this._cacheDirOverride});

  static const String cacheDirName = 'lockdx_cache';
  static const int maxCacheBytes = 200 * 1024 * 1024; // 200 MB

  static const Set<String> googleWorkspacePdfExportMimes = <String>{
    'application/vnd.google-apps.document',
    'application/vnd.google-apps.spreadsheet',
    'application/vnd.google-apps.presentation',
  };

  static const Set<String> _photoExts = <String>{
    'jpg',
    'jpeg',
    'png',
    'webp',
    'gif',
    'heic',
    'heif',
  };

  static const Set<String> _videoExts = <String>{
    'mp4',
    'mkv',
    'mov',
    'avi',
    'webm',
    '3gp',
    'm4v',
  };

  static const Set<String> _textExts = <String>{
    'txt',
    'csv',
    'json',
    'md',
    'log',
    'xml',
  };

  final Directory? _cacheDirOverride;
  Directory? _resolvedDir;

  static bool isGoogleWorkspaceDoc(String mimeType) =>
      googleWorkspacePdfExportMimes.contains(mimeType.toLowerCase());

  static String resolveDisplayFileName({
    required String name,
    required String mimeType,
  }) {
    final clean = FileNameHelper.sanitizeFileName(name);
    if (isGoogleWorkspaceDoc(mimeType) &&
        !clean.toLowerCase().endsWith('.pdf')) {
      return '$clean.pdf';
    }
    return clean;
  }

  static String resolveEffectiveMimeType({
    required String name,
    required String mimeType,
  }) {
    if (isGoogleWorkspaceDoc(mimeType)) {
      return 'application/pdf';
    }
    if (mimeType.trim().isNotEmpty && mimeType != 'application/octet-stream') {
      return mimeType;
    }
    final ext = FileNameHelper.extractExtension(name);
    return FileNameHelper.mimeTypeForExtension(ext);
  }

  static FileViewerKind classifyViewer({
    required String name,
    required String mimeType,
  }) {
    if (isGoogleWorkspaceDoc(mimeType)) return FileViewerKind.pdf;
    final lowerMime = mimeType.toLowerCase();
    final ext = FileNameHelper.extractExtension(name);

    if (ext == 'apk' ||
        lowerMime == 'application/vnd.android.package-archive') {
      return FileViewerKind.apk;
    }
    if (ext == 'pdf' || lowerMime == 'application/pdf') {
      return FileViewerKind.pdf;
    }
    if (_photoExts.contains(ext) || lowerMime.startsWith('image/')) {
      return FileViewerKind.photo;
    }
    if (_videoExts.contains(ext) || lowerMime.startsWith('video/')) {
      return FileViewerKind.video;
    }
    if (_textExts.contains(ext) || lowerMime.startsWith('text/')) {
      return FileViewerKind.text;
    }
    return FileViewerKind.external;
  }

  /// Builds a secondary "Open in Drive" URL pinned to [userEmail] via `authuser`
  /// / `AccountChooser` so Android does not hijack it with "Select an account".
  static String buildDriveAuthUserUrl({
    String? webViewLink,
    String? fileId,
    bool isFolder = false,
    String? userEmail,
  }) {
    String baseUrl;
    if (webViewLink != null && webViewLink.trim().isNotEmpty) {
      baseUrl = webViewLink.trim();
    } else if (fileId != null && fileId.trim().isNotEmpty) {
      baseUrl = isFolder
          ? 'https://drive.google.com/drive/folders/${fileId.trim()}'
          : 'https://drive.google.com/file/d/${fileId.trim()}/view';
    } else {
      baseUrl = 'https://drive.google.com/drive/my-drive';
    }

    final email = userEmail?.trim();
    if (email == null || email.isEmpty) return baseUrl;

    final baseUri = Uri.tryParse(baseUrl);
    if (baseUri == null) return baseUrl;
    final withAuthUser = baseUri.replace(
      queryParameters: <String, String>{
        ...baseUri.queryParameters,
        'authuser': email,
      },
    );
    return Uri.https('accounts.google.com', '/AccountChooser', <String, String>{
      'Email': email,
      'continue': withAuthUser.toString(),
    }).toString();
  }

  Future<Directory> getCacheDirectory() async {
    if (_resolvedDir != null) {
      if (!await _resolvedDir!.exists()) {
        await _resolvedDir!.create(recursive: true);
      }
      return _resolvedDir!;
    }
    final base = _cacheDirOverride ?? await getTemporaryDirectory();
    final dir = Directory('${base.path}/$cacheDirName');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _resolvedDir = dir;
    return dir;
  }

  Future<File> cacheFileFor({
    required String cacheKey,
    required String fileName,
  }) async {
    final dir = await getCacheDirectory();
    final safeKey = cacheKey.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final safeName = FileNameHelper.sanitizeFileName(fileName);
    return File('${dir.path}/${safeKey}_$safeName');
  }

  Future<File?> findValidCachedFile({
    required String cacheKey,
    required String fileName,
  }) async {
    final file = await cacheFileFor(cacheKey: cacheKey, fileName: fileName);
    if (await file.exists() && await file.length() > 0) {
      // Touch modified time for LRU ordering.
      try {
        await file.setLastModified(DateTime.now());
      } catch (_) {}
      return file;
    }
    return null;
  }

  Future<int> getCacheSizeBytes() async {
    final dir = await getCacheDirectory();
    var total = 0;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File) {
        try {
          total += await entity.length();
        } catch (_) {}
      }
    }
    return total;
  }

  Future<void> clearCache() async {
    final dir = await getCacheDirectory();
    await for (final entity in dir.list(followLinks: false)) {
      try {
        await entity.delete(recursive: true);
      } catch (_) {}
    }
  }

  /// Trims [dir] down to [maxBytes] by removing the oldest files first (LRU).
  static Future<int> trimDirectoryLru(
    Directory dir, {
    int maxBytes = maxCacheBytes,
  }) async {
    if (!await dir.exists()) return 0;
    final entries = <({File file, int size, DateTime modified})>[];
    var total = 0;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      // Clean stale temp partials left behind by aborted transfers.
      if (entity.path.endsWith('.part')) {
        try {
          final stat = await entity.stat();
          if (DateTime.now().difference(stat.modified).inMinutes > 10) {
            await entity.delete();
            continue;
          }
        } catch (_) {}
      }
      try {
        final stat = await entity.stat();
        entries.add((file: entity, size: stat.size, modified: stat.modified));
        total += stat.size;
      } catch (_) {}
    }
    if (total <= maxBytes) return total;

    entries.sort((a, b) => a.modified.compareTo(b.modified));
    for (final entry in entries) {
      if (total <= maxBytes) break;
      try {
        await entry.file.delete();
        total -= entry.size;
      } catch (_) {}
    }
    return total;
  }

  Future<void> trimCacheLru({int maxBytes = maxCacheBytes}) async {
    final dir = await getCacheDirectory();
    await trimDirectoryLru(dir, maxBytes: maxBytes);
  }
}
