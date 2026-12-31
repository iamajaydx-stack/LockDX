import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;

import '../models/vault_models.dart';

class DriveFolderSnapshot {
  const DriveFolderSnapshot({
    required this.rootFolderId,
    required this.rootWebViewLink,
    required this.defaultFolderIds,
    required this.folders,
    required this.files,
  });

  final String rootFolderId;
  final String? rootWebViewLink;
  final Map<String, String> defaultFolderIds;
  final List<VaultFolder> folders;
  final List<VaultMediaItem> files;
}

/// Pure, testable chunk-range math for Google Drive v3 resumable uploads.
/// All non-final chunks are strictly aligned to a multiple of 256 KB (262,144 bytes).
class ResumableUploadChunk {
  const ResumableUploadChunk({
    required this.start,
    required this.end,
    required this.totalBytes,
  });

  final int start;
  final int end;
  final int totalBytes;

  int get length => end - start + 1;
  bool get isFinal => end == totalBytes - 1;
  String get contentRangeHeader => 'bytes $start-$end/$totalBytes';
}

class ResumableUploadHelper {
  ResumableUploadHelper._();

  static const int chunkUnitBytes = 256 * 1024; // 262,144 bytes
  static const int defaultChunkSizeBytes = 2 * 1024 * 1024; // 2 MB (8 x 256 KB)
  static const int resumableThresholdBytes = 5 * 1024 * 1024; // 5 MB

  /// Rounds [requestedBytes] down to an exact positive multiple of 256 KB.
  static int alignChunkSize(int requestedBytes) {
    if (requestedBytes <= chunkUnitBytes) return chunkUnitBytes;
    return (requestedBytes ~/ chunkUnitBytes) * chunkUnitBytes;
  }

  static ResumableUploadChunk computeChunk({
    required int offset,
    required int totalBytes,
    int chunkSizeBytes = defaultChunkSizeBytes,
  }) {
    if (totalBytes <= 0) {
      throw ArgumentError.value(totalBytes, 'totalBytes', 'Must be positive');
    }
    if (offset < 0 || offset >= totalBytes) {
      throw RangeError.range(offset, 0, totalBytes - 1, 'offset');
    }
    final aligned = alignChunkSize(chunkSizeBytes);
    final remaining = totalBytes - offset;
    final length = remaining <= aligned ? remaining : aligned;
    return ResumableUploadChunk(
      start: offset,
      end: offset + length - 1,
      totalBytes: totalBytes,
    );
  }

  /// Parses Drive HTTP 308 `Range` header (e.g. `bytes=0-2097151`) and returns
  /// the next byte offset (`2097152`), or `fallbackOffset` if missing.
  static int parseNextOffsetFromRange(
    String? rangeHeader, {
    required int fallbackOffset,
  }) {
    if (rangeHeader == null || rangeHeader.trim().isEmpty) {
      return fallbackOffset;
    }
    final match = RegExp(r'bytes=\d+-(\d+)').firstMatch(rangeHeader.trim());
    if (match == null) return fallbackOffset;
    final lastByte = int.tryParse(match.group(1) ?? '');
    if (lastByte == null || lastByte < 0) return fallbackOffset;
    return lastByte + 1;
  }
}

class _BearerAuthClient extends http.BaseClient {
  _BearerAuthClient(this._accessToken, this._inner);

  final String _accessToken;
  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers['Authorization'] = 'Bearer $_accessToken';
    return _inner.send(request);
  }
}

class GoogleDriveAuthException implements Exception {
  const GoogleDriveAuthException(
    this.message, {
    this.isCanceled = false,
    this.statusCode,
    this.isReadOnlyDenied = false,
  });
  final String message;
  final bool isCanceled;
  final int? statusCode;
  final bool isReadOnlyDenied;

  @override
  String toString() => message;
}

class DriveBrowsePage {
  const DriveBrowsePage({required this.items, this.nextPageToken});
  final List<DriveBrowserItem> items;
  final String? nextPageToken;
}

class DriveAccountProfile {
  const DriveAccountProfile({
    this.email,
    this.displayName,
    this.photoUrl,
    this.quota,
  });

  final String? email;
  final String? displayName;
  final String? photoUrl;
  final DriveStorageQuota? quota;
}

/// Google Drive dual-storage service (zero custom backend server):
/// - Hidden `appDataFolder` (`drive.appdata`): encrypted manifest + passwords
/// - Visible `LockDX Vault` (`drive.file`): unencrypted Documents/Photos/Videos/APKs/Other Files
/// - Optional on-demand read-only browser (`drive.readonly`) ONLY when user taps "All Drive".
class GoogleDriveService {
  static const List<String> requiredScopes = <String>[
    'https://www.googleapis.com/auth/drive.appdata',
    'https://www.googleapis.com/auth/drive.file',
  ];
  static const String readOnlyScope =
      'https://www.googleapis.com/auth/drive.readonly';

  static const String appDataManifestName = 'vault_manifest.enc';
  static const String appDataPasswordsName = 'passwords_vault.enc';
  static const String rootVaultFolderName = 'LockDX Vault';
  static const String folderMimeType = 'application/vnd.google-apps.folder';
  static const String fileListFields =
      'nextPageToken, files(id, name, mimeType, size, modifiedTime, createdTime, parents, webViewLink, thumbnailLink, iconLink)';

  bool _initialized = false;
  String? _currentEmail;
  String? _currentDisplayName;
  String? _currentPhotoUrl;
  DriveStorageQuota? _lastQuota;
  String? _cachedAccessToken;
  String? _cachedReadOnlyToken;

  String? get currentEmail => _currentEmail;
  String? get currentDisplayName => _currentDisplayName;
  String? get currentPhotoUrl => _currentPhotoUrl;
  DriveStorageQuota? get lastQuota => _lastQuota;
  bool get isSignedIn =>
      _cachedAccessToken != null && _cachedAccessToken!.isNotEmpty;
  bool get hasReadOnlyToken =>
      _cachedReadOnlyToken != null && _cachedReadOnlyToken!.isNotEmpty;

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    await GoogleSignIn.instance.initialize();
    _initialized = true;
  }

  /// Pure JSON parser for Google Drive v3 `files.list` REST responses.
  static DriveBrowsePage parseFilesListResponse(Map<String, dynamic> json) {
    final rawFiles = json['files'];
    final items = <DriveBrowserItem>[];
    if (rawFiles is List) {
      for (final raw in rawFiles) {
        if (raw is Map<String, dynamic>) {
          final item = DriveBrowserItem.fromJson(raw);
          if (item.id.isNotEmpty) items.add(item);
        }
      }
    }
    final nextToken = json['nextPageToken'] as String?;
    return DriveBrowsePage(
      items: items,
      nextPageToken: (nextToken == null || nextToken.isEmpty)
          ? null
          : nextToken,
    );
  }

  /// Checks silently for an already-authorized Drive token (no UI popup).
  Future<String?> restoreSessionSilently() async {
    try {
      await _ensureInitialized();
      final authz = await GoogleSignIn.instance.authorizationClient
          .authorizationForScopes(requiredScopes);
      if (authz == null || authz.accessToken.isEmpty) {
        return null;
      }
      _cachedAccessToken = authz.accessToken;
      if (_currentEmail == null ||
          _currentEmail!.isEmpty ||
          _lastQuota == null) {
        await _fetchUserProfileAndQuota(_cachedAccessToken!);
      }
      return _currentEmail ?? 'Google Drive';
    } catch (_) {
      return null;
    }
  }

  /// Interactive Google Drive OAuth authorization requesting strictly
  /// `drive.appdata` and `drive.file` scopes via Play Services `AuthorizationClient`.
  /// Never requests `drive.readonly` on initial sign-in.
  Future<DriveAccountProfile> signInInteractive() async {
    try {
      await _ensureInitialized();
      final authz = await GoogleSignIn.instance.authorizationClient
          .authorizeScopes(requiredScopes);
      if (authz.accessToken.isEmpty) {
        throw const GoogleDriveAuthException(
          'Google Drive did not return an access token. Check OAuth setup in README_GOOGLE_DRIVE_SETUP.md.',
        );
      }
      _cachedAccessToken = authz.accessToken;
      return await _fetchUserProfileAndQuota(authz.accessToken);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        throw const GoogleDriveAuthException(
          'Google Sign-In was canceled.',
          isCanceled: true,
        );
      }
      throw GoogleDriveAuthException(_friendlySignInError(e));
    } catch (e) {
      if (e is GoogleDriveAuthException) rethrow;
      throw GoogleDriveAuthException(
        'Google Sign-In failed. Check OAuth & SHA-1 setup in README_GOOGLE_DRIVE_SETUP.md. ($e)',
      );
    }
  }

  /// Signs out current session and opens Google account chooser to switch account.
  Future<DriveAccountProfile> switchAccount() async {
    await signOut();
    return signInInteractive();
  }

  /// Fetches fresh display name, email, profile photo URL, and Drive storageQuota.
  Future<DriveAccountProfile> fetchAccountProfileAndQuota({
    bool allowInteractiveAuth = false,
  }) async {
    final token = await _obtainValidToken(
      allowInteractiveAuth: allowInteractiveAuth,
    );
    return _fetchUserProfileAndQuota(token, rethrowErrors: true);
  }

  Future<DriveAccountProfile> _fetchUserProfileAndQuota(
    String accessToken, {
    bool rethrowErrors = false,
  }) async {
    final httpClient = http.Client();
    try {
      final api = drive.DriveApi(_BearerAuthClient(accessToken, httpClient));
      final about = await api.about.get(
        $fields: 'user(emailAddress,displayName,photoLink),storageQuota(usage,limit,usageInDrive)',
      );
      final email = about.user?.emailAddress;
      if (email != null && email.isNotEmpty) {
        _currentEmail = email;
      }
      final name = about.user?.displayName;
      if (name != null && name.isNotEmpty) {
        _currentDisplayName = name;
      }
      final photo = about.user?.photoLink;
      if (photo != null && photo.isNotEmpty) {
        _currentPhotoUrl = photo;
      }
      if (about.storageQuota != null) {
        _lastQuota = DriveStorageQuota(
          usageBytes: int.tryParse(about.storageQuota!.usage ?? '0') ?? 0,
          limitBytes: int.tryParse(about.storageQuota!.limit ?? '0') ?? 0,
          usageInDriveBytes:
              int.tryParse(about.storageQuota!.usageInDrive ?? '0') ?? 0,
        );
      }
      return DriveAccountProfile(
        email: _currentEmail,
        displayName: _currentDisplayName,
        photoUrl: _currentPhotoUrl,
        quota: _lastQuota,
      );
    } on drive.DetailedApiRequestError catch (e) {
      if (rethrowErrors) {
        throw _mapApiError(e, context: 'Drive quota/profile');
      }
      return DriveAccountProfile(
        email: _currentEmail,
        displayName: _currentDisplayName,
        photoUrl: _currentPhotoUrl,
        quota: _lastQuota,
      );
    } catch (e) {
      if (rethrowErrors) {
        throw GoogleDriveAuthException('Could not load Google Drive quota: $e');
      }
      return DriveAccountProfile(
        email: _currentEmail,
        displayName: _currentDisplayName,
        photoUrl: _currentPhotoUrl,
        quota: _lastQuota,
      );
    } finally {
      httpClient.close();
    }
  }

  /// On-demand scope upgrade for read-only "All Drive" browser.
  Future<String> ensureReadOnlyAccess({bool interactive = true}) async {
    await _ensureInitialized();
    if (_cachedReadOnlyToken != null && _cachedReadOnlyToken!.isNotEmpty) {
      return _cachedReadOnlyToken!;
    }
    const scopes = <String>[readOnlyScope];
    final silent = await GoogleSignIn.instance.authorizationClient
        .authorizationForScopes(scopes);
    if (silent != null && silent.accessToken.isNotEmpty) {
      _cachedReadOnlyToken = silent.accessToken;
      return silent.accessToken;
    }
    if (!interactive) {
      throw const GoogleDriveAuthException(
        'Enable drive.readonly access to browse all Google Drive files.',
        isReadOnlyDenied: true,
      );
    }
    try {
      final authz = await GoogleSignIn.instance.authorizationClient
          .authorizeScopes(<String>[...requiredScopes, readOnlyScope]);
      if (authz.accessToken.isEmpty) {
        throw const GoogleDriveAuthException(
          'drive.readonly permission was not granted.',
          isReadOnlyDenied: true,
        );
      }
      _cachedReadOnlyToken = authz.accessToken;
      _cachedAccessToken ??= authz.accessToken;
      return authz.accessToken;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        throw const GoogleDriveAuthException(
          'All Drive permission canceled.',
          isCanceled: true,
          isReadOnlyDenied: true,
        );
      }
      throw GoogleDriveAuthException(
        'All Drive requires the drive.readonly scope enabled in Google Cloud Console OAuth Consent Screen. (${e.description ?? e.code.name})',
        isReadOnlyDenied: true,
      );
    }
  }

  /// Lists pre-existing regular Google Drive files/folders (read-only view).
  Future<DriveBrowsePage> listAllDriveFiles({
    String? parentFolderId,
    String? pageToken,
  }) async {
    final token = await ensureReadOnlyAccess(interactive: true);
    final parentClause = (parentFolderId == null || parentFolderId.isEmpty)
        ? "'root' in parents and trashed = false"
        : "'$parentFolderId' in parents and trashed = false";
    final queryParams = <String, String>{
      'q': parentClause,
      'pageSize': '100',
      'orderBy': 'folder,name_natural',
      'fields': fileListFields,
      if (pageToken != null && pageToken.isNotEmpty) 'pageToken': pageToken,
    };
    final uri = Uri.https('www.googleapis.com', '/drive/v3/files', queryParams);

    final client = http.Client();
    try {
      final res = await client.get(
        uri,
        headers: <String, String>{'Authorization': 'Bearer $token'},
      );
      if (res.statusCode == 401) {
        try {
          await GoogleSignIn.instance.authorizationClient
              .clearAuthorizationToken(accessToken: token);
        } catch (_) {}
        _cachedReadOnlyToken = null;
        throw const GoogleDriveAuthException(
          'Drive session expired (401). Tap Retry to reconnect.',
          statusCode: 401,
        );
      }
      if (res.statusCode == 403) {
        _cachedReadOnlyToken = null;
        throw const GoogleDriveAuthException(
          'All Drive access denied (403). Enable https://www.googleapis.com/auth/drive.readonly in Google Cloud Console OAuth Consent Screen.',
          statusCode: 403,
          isReadOnlyDenied: true,
        );
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw GoogleDriveAuthException(
          'Google Drive returned HTTP ${res.statusCode}. Please try again.',
          statusCode: res.statusCode,
        );
      }
      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      return parseFilesListResponse(decoded);
    } on SocketException {
      throw const GoogleDriveAuthException(
        'No internet connection. Check network and tap Retry.',
      );
    } finally {
      client.close();
    }
  }

  Future<void> signOut() async {
    try {
      await _ensureInitialized();
      for (final tok in <String?>[_cachedAccessToken, _cachedReadOnlyToken]) {
        if (tok != null && tok.isNotEmpty) {
          try {
            await GoogleSignIn.instance.authorizationClient
                .clearAuthorizationToken(accessToken: tok);
          } catch (_) {}
        }
      }
      await GoogleSignIn.instance.signOut();
    } catch (_) {
      // Safe no-op.
    } finally {
      _currentEmail = null;
      _currentDisplayName = null;
      _currentPhotoUrl = null;
      _lastQuota = null;
      _cachedAccessToken = null;
      _cachedReadOnlyToken = null;
    }
  }

  Future<String> _obtainValidToken({bool allowInteractiveAuth = false}) async {
    await _ensureInitialized();
    if (_cachedAccessToken != null && _cachedAccessToken!.isNotEmpty) {
      return _cachedAccessToken!;
    }
    final silent = await GoogleSignIn.instance.authorizationClient
        .authorizationForScopes(requiredScopes);
    if (silent != null && silent.accessToken.isNotEmpty) {
      _cachedAccessToken = silent.accessToken;
      return silent.accessToken;
    }
    if (!allowInteractiveAuth) {
      throw const GoogleDriveAuthException(
        'Please sign in to Google Drive first.',
      );
    }
    await signInInteractive();
    if (_cachedAccessToken == null || _cachedAccessToken!.isEmpty) {
      throw const GoogleDriveAuthException(
        'Please sign in to Google Drive first.',
      );
    }
    return _cachedAccessToken!;
  }

  Future<T> _withDriveApi<T>(
    Future<T> Function(drive.DriveApi api) action, {
    bool allowInteractiveAuth = false,
  }) async {
    var token = await _obtainValidToken(
      allowInteractiveAuth: allowInteractiveAuth,
    );
    final httpClient = http.Client();
    try {
      try {
        final api = drive.DriveApi(_BearerAuthClient(token, httpClient));
        return await action(api);
      } on drive.DetailedApiRequestError catch (e) {
        if (e.status == 401) {
          try {
            await GoogleSignIn.instance.authorizationClient
                .clearAuthorizationToken(accessToken: token);
          } catch (_) {}
          _cachedAccessToken = null;
          token = await _obtainValidToken(
            allowInteractiveAuth: allowInteractiveAuth,
          );
          final retryApi = drive.DriveApi(_BearerAuthClient(token, httpClient));
          try {
            return await action(retryApi);
          } on drive.DetailedApiRequestError catch (retryError) {
            throw _mapApiError(retryError);
          }
        }
        throw _mapApiError(e);
      } on SocketException {
        throw const GoogleDriveAuthException(
          'No internet connection. Check network and tap Retry.',
        );
      }
    } finally {
      httpClient.close();
    }
  }

  GoogleDriveAuthException _mapApiError(
    drive.DetailedApiRequestError e, {
    String context = 'Google Drive',
  }) {
    final code = e.status;
    if (code == 401) {
      return GoogleDriveAuthException(
        '$context authorization expired (401). Tap Retry or sign in again.',
        statusCode: 401,
      );
    }
    if (code == 403) {
      return GoogleDriveAuthException(
        '$context access denied (403). Check Google Drive API & OAuth scopes.',
        statusCode: 403,
      );
    }
    if (code == 404) {
      return GoogleDriveAuthException(
        '$context file or folder was not found on Drive (404).',
        statusCode: 404,
      );
    }
    return GoogleDriveAuthException(
      '$context error ($code): ${e.message ?? 'Request failed'}',
      statusCode: code,
    );
  }

  // ---------------------------------------------------------------------------
  // Hidden appDataFolder (ENCRYPTED passwords, password folders, manifest)
  // ---------------------------------------------------------------------------

  Future<({String id, DateTime? modifiedTime})?> findAppDataFile(
    String fileName, {
    bool allowInteractiveAuth = false,
  }) {
    return _withDriveApi((api) async {
      final res = await api.files.list(
        spaces: 'appDataFolder',
        q: "name = '${_escapeQuery(fileName)}' and trashed = false",
        pageSize: 5,
        $fields: 'files(id, name, modifiedTime)',
      );
      final file = res.files?.isNotEmpty == true ? res.files!.first : null;
      if (file == null || file.id == null) return null;
      return (id: file.id!, modifiedTime: file.modifiedTime);
    }, allowInteractiveAuth: allowInteractiveAuth);
  }

  Future<String?> readAppDataText(
    String fileName, {
    bool allowInteractiveAuth = false,
  }) {
    return _withDriveApi((api) async {
      final res = await api.files.list(
        spaces: 'appDataFolder',
        q: "name = '${_escapeQuery(fileName)}' and trashed = false",
        pageSize: 5,
        $fields: 'files(id)',
      );
      final fileId = res.files?.isNotEmpty == true ? res.files!.first.id : null;
      if (fileId == null) return null;

      final media = await api.files.get(
        fileId,
        downloadOptions: drive.DownloadOptions.fullMedia,
      );
      if (media is! drive.Media) return null;
      final bytes = await media.stream.fold<List<int>>(
        <int>[],
        (acc, chunk) => acc..addAll(chunk),
      );
      return utf8.decode(bytes);
    }, allowInteractiveAuth: allowInteractiveAuth);
  }

  Future<String> writeAppDataText(
    String fileName,
    String textContent, {
    bool allowInteractiveAuth = false,
  }) {
    return _withDriveApi((api) async {
      final bytes = utf8.encode(textContent);
      final media = drive.Media(
        Stream<List<int>>.value(bytes),
        bytes.length,
        contentType: 'application/json',
      );

      final existing = await api.files.list(
        spaces: 'appDataFolder',
        q: "name = '${_escapeQuery(fileName)}' and trashed = false",
        pageSize: 5,
        $fields: 'files(id)',
      );
      final existingId = existing.files?.isNotEmpty == true
          ? existing.files!.first.id
          : null;

      if (existingId != null) {
        final updated = await api.files.update(
          drive.File(name: fileName),
          existingId,
          uploadMedia: media,
          $fields: 'id',
        );
        return updated.id ?? existingId;
      }

      final created = await api.files.create(
        drive.File(
          name: fileName,
          parents: const <String>['appDataFolder'],
          mimeType: 'application/json',
        ),
        uploadMedia: media,
        $fields: 'id',
      );
      return created.id ?? '';
    }, allowInteractiveAuth: allowInteractiveAuth);
  }

  // ---------------------------------------------------------------------------
  // Visible Google Drive -> LockDX Vault (UNENCRYPTED files & 5 default folders)
  // ---------------------------------------------------------------------------

  Future<({String id, String? webViewLink})> ensureRootVaultFolder({
    String? cachedFolderId,
    bool allowInteractiveAuth = false,
  }) {
    return _withDriveApi(
      (api) =>
          _ensureRootVaultFolderInternal(api, cachedFolderId: cachedFolderId),
      allowInteractiveAuth: allowInteractiveAuth,
    );
  }

  Future<({String id, String? webViewLink})> _ensureRootVaultFolderInternal(
    drive.DriveApi api, {
    String? cachedFolderId,
  }) async {
    if (cachedFolderId != null && cachedFolderId.isNotEmpty) {
      try {
        final existing = await api.files.get(
          cachedFolderId,
          $fields: 'id, name, trashed, mimeType, webViewLink',
        );
        if (existing is drive.File &&
            existing.id != null &&
            existing.trashed != true &&
            existing.mimeType == folderMimeType) {
          return (id: existing.id!, webViewLink: existing.webViewLink);
        }
      } on drive.DetailedApiRequestError catch (e) {
        if (e.status != 404) rethrow;
      }
    }

    final search = await api.files.list(
      q:
          "name = '${_escapeQuery(rootVaultFolderName)}' "
          "and mimeType = '$folderMimeType' and trashed = false",
      pageSize: 10,
      $fields: 'files(id, name, webViewLink)',
    );
    if (search.files != null && search.files!.isNotEmpty) {
      final f = search.files!.first;
      return (id: f.id!, webViewLink: f.webViewLink);
    }

    final created = await api.files.create(
      drive.File(name: rootVaultFolderName, mimeType: folderMimeType),
      $fields: 'id, webViewLink',
    );
    return (
      id: created.id!,
      webViewLink:
          created.webViewLink ??
          'https://drive.google.com/drive/folders/${created.id}',
    );
  }

  Future<String> _ensureChildFolder(
    drive.DriveApi api, {
    required String parentId,
    required String name,
    String? cachedId,
  }) async {
    if (cachedId != null && cachedId.isNotEmpty) {
      try {
        final existing = await api.files.get(
          cachedId,
          $fields: 'id, trashed, mimeType',
        );
        if (existing is drive.File &&
            existing.id != null &&
            existing.trashed != true &&
            existing.mimeType == folderMimeType) {
          return existing.id!;
        }
      } on drive.DetailedApiRequestError catch (e) {
        if (e.status != 404) rethrow;
      }
    }

    final search = await api.files.list(
      q:
          "'$parentId' in parents and name = '${_escapeQuery(name)}' "
          "and mimeType = '$folderMimeType' and trashed = false",
      pageSize: 5,
      $fields: 'files(id)',
    );
    if (search.files != null &&
        search.files!.isNotEmpty &&
        search.files!.first.id != null) {
      return search.files!.first.id!;
    }

    final created = await api.files.create(
      drive.File(
        name: name,
        mimeType: folderMimeType,
        parents: <String>[parentId],
      ),
      $fields: 'id',
    );
    return created.id!;
  }

  Future<Map<String, String>> _ensureAllDefaultSubfoldersInternal(
    drive.DriveApi api, {
    required String rootFolderId,
    Map<String, String> cachedIds = const <String, String>{},
  }) async {
    final ids = <String, String>{};
    for (final type in VaultItemType.values) {
      ids[type.name] = await _ensureChildFolder(
        api,
        parentId: rootFolderId,
        name: type.defaultFolderName,
        cachedId: cachedIds[type.name],
      );
    }
    return ids;
  }

  /// Ensures `Documents`, `Photos`, `Videos`, `APKs`, and `Other Files` exist
  /// inside `LockDX Vault` without duplicating existing folders.
  Future<Map<String, String>> ensureDefaultSubfolders({
    required String rootFolderId,
    Map<String, String> cachedIds = const <String, String>{},
    bool allowInteractiveAuth = false,
  }) {
    return _withDriveApi(
      (api) => _ensureAllDefaultSubfoldersInternal(
        api,
        rootFolderId: rootFolderId,
        cachedIds: cachedIds,
      ),
      allowInteractiveAuth: allowInteractiveAuth,
    );
  }

  Future<String> createDriveFolder(
    String name, {
    required String parentFolderId,
  }) {
    return _withDriveApi((api) async {
      final created = await api.files.create(
        drive.File(
          name: name,
          mimeType: folderMimeType,
          parents: <String>[parentFolderId],
        ),
        $fields: 'id',
      );
      return created.id!;
    });
  }

  Future<void> renameDriveItem(String driveFileId, String newName) {
    return _withDriveApi((api) async {
      await api.files.update(
        drive.File(name: newName),
        driveFileId,
        $fields: 'id, name',
      );
    });
  }

  Future<void> moveDriveItem(
    String driveFileId, {
    required String newParentId,
    String? previousParentId,
  }) {
    return _withDriveApi((api) async {
      String? removeParents = previousParentId;
      if (removeParents == null) {
        final meta = await api.files.get(driveFileId, $fields: 'parents');
        if (meta is drive.File &&
            meta.parents != null &&
            meta.parents!.isNotEmpty) {
          removeParents = meta.parents!.join(',');
        }
      }
      await api.files.update(
        drive.File(),
        driveFileId,
        addParents: newParentId,
        removeParents: removeParents,
        $fields: 'id, parents',
      );
    });
  }

  Future<void> trashDriveItem(String driveFileId, {required bool trashed}) {
    return _withDriveApi((api) async {
      await api.files.update(
        drive.File(trashed: trashed),
        driveFileId,
        $fields: 'id, trashed',
      );
    });
  }

  Future<void> deleteDriveItemPermanently(String driveFileId) {
    return _withDriveApi((api) async {
      try {
        await api.files.delete(driveFileId);
      } on drive.DetailedApiRequestError catch (e) {
        if (e.status != 404) rethrow;
      }
    });
  }

  /// Fetches lightweight metadata only for `LockDX Vault` — NEVER auto-downloads media.
  Future<DriveFolderSnapshot> fetchVaultMetadataTree({
    String? cachedRootId,
    Map<String, String> cachedDefaultIds = const <String, String>{},
    bool allowInteractiveAuth = false,
  }) {
    return _withDriveApi((api) async {
      final root = await _ensureRootVaultFolderInternal(
        api,
        cachedFolderId: cachedRootId,
      );
      final defaultIds = await _ensureAllDefaultSubfoldersInternal(
        api,
        rootFolderId: root.id,
        cachedIds: cachedDefaultIds,
      );

      final defaultIdSet = defaultIds.values.toSet();
      final folders = <VaultFolder>[];
      final files = <VaultMediaItem>[];
      final queue = <String>[root.id];
      final visited = <String>{};

      while (queue.isNotEmpty) {
        final parentId = queue.removeAt(0);
        if (!visited.add(parentId)) continue;

        String? pageToken;
        do {
          final res = await api.files.list(
            q: "'$parentId' in parents and trashed = false",
            pageSize: 100,
            pageToken: pageToken,
            $fields: fileListFields,
          );
          for (final f in res.files ?? const <drive.File>[]) {
            final id = f.id;
            final name = f.name ?? 'Untitled';
            if (id == null) continue;
            final created = (f.createdTime ?? DateTime.now()).toUtc();
            final updated = (f.modifiedTime ?? created).toUtc();

            if (f.mimeType == folderMimeType) {
              queue.add(id);
              if (!defaultIdSet.contains(id)) {
                folders.add(
                  VaultFolder(
                    id: 'drive_folder_$id',
                    name: name,
                    scope: VaultFolderScope.vault,
                    driveFolderId: id,
                    colorKey: _colorKeyForIndex(folders.length),
                    createdAt: created,
                    updatedAt: updated,
                  ),
                );
              }
            } else {
              final ext = FileNameHelper.extractExtension(name);
              final type = _inferTypeFromParentOrExt(parentId, defaultIds, ext);
              final folderId =
                  defaultIdSet.contains(parentId) || parentId == root.id
                  ? null
                  : 'drive_folder_$parentId';
              files.add(
                VaultMediaItem(
                  id: 'drive_file_$id',
                  name: name,
                  originalFileName: name,
                  extension: ext,
                  mimeType:
                      f.mimeType ?? FileNameHelper.mimeTypeForExtension(ext),
                  type: type,
                  folderId: folderId,
                  driveFileId: id,
                  webViewLink:
                      f.webViewLink ??
                      'https://drive.google.com/file/d/$id/view',
                  sizeBytes: int.tryParse(f.size ?? '0') ?? 0,
                  syncStatus: SyncStatus.cloudOnly,
                  createdAt: created,
                  updatedAt: updated,
                ),
              );
            }
          }
          pageToken = res.nextPageToken;
        } while (pageToken != null);
      }

      return DriveFolderSnapshot(
        rootFolderId: root.id,
        rootWebViewLink:
            root.webViewLink ??
            'https://drive.google.com/drive/folders/${root.id}',
        defaultFolderIds: defaultIds,
        folders: folders,
        files: files,
      );
    }, allowInteractiveAuth: allowInteractiveAuth);
  }

  /// Uploads an unencrypted Vault file using resumable chunked upload for files
  /// larger than 5 MB (or when [forceResumable] is true), otherwise streaming upload.
  Future<({String driveFileId, String webViewLink})> uploadMediaStreaming({
    required File localFile,
    required String name,
    required String mimeType,
    required String parentFolderId,
    String? existingDriveFileId,
    bool forceResumable = false,
    void Function(double progress)? onProgress,
  }) async {
    final length = await localFile.length();
    if (forceResumable ||
        length > ResumableUploadHelper.resumableThresholdBytes) {
      return uploadMediaResumable(
        localFile: localFile,
        name: name,
        mimeType: mimeType,
        parentFolderId: parentFolderId,
        existingDriveFileId: existingDriveFileId,
        onProgress: onProgress,
      );
    }

    onProgress?.call(0.05);
    final res = await _withDriveApi((api) async {
      final media = drive.Media(
        localFile.openRead(),
        length,
        contentType: mimeType,
      );

      if (existingDriveFileId != null && existingDriveFileId.isNotEmpty) {
        try {
          final updated = await api.files.update(
            drive.File(name: name, mimeType: mimeType),
            existingDriveFileId,
            uploadMedia: media,
            $fields: 'id, webViewLink',
          );
          final id = updated.id ?? existingDriveFileId;
          return (
            driveFileId: id,
            webViewLink:
                updated.webViewLink ??
                'https://drive.google.com/file/d/$id/view',
          );
        } on drive.DetailedApiRequestError catch (e) {
          if (e.status != 404) rethrow;
        }
      }

      final freshMedia = drive.Media(
        localFile.openRead(),
        length,
        contentType: mimeType,
      );
      final created = await api.files.create(
        drive.File(
          name: name,
          mimeType: mimeType,
          parents: <String>[parentFolderId],
        ),
        uploadMedia: freshMedia,
        $fields: 'id, webViewLink',
      );
      final id = created.id!;
      return (
        driveFileId: id,
        webViewLink:
            created.webViewLink ?? 'https://drive.google.com/file/d/$id/view',
      );
    });
    onProgress?.call(1.0);
    return res;
  }

  /// Google Drive REST API v3 `uploadType=resumable` using `RandomAccessFile`
  /// chunks aligned strictly to multiples of 256 KB (262,144 bytes).
  /// Zero full-file `readAsBytes()` in RAM — safe for APKs & videos up to 500 MB!
  Future<({String driveFileId, String webViewLink})> uploadMediaResumable({
    required File localFile,
    required String name,
    required String mimeType,
    required String parentFolderId,
    String? existingDriveFileId,
    int chunkSizeBytes = ResumableUploadHelper.defaultChunkSizeBytes,
    void Function(double progress)? onProgress,
  }) async {
    final token = await _obtainValidToken();
    final totalBytes = await localFile.length();
    final client = http.Client();
    RandomAccessFile? raf;

    try {
      final isUpdate =
          existingDriveFileId != null && existingDriveFileId.isNotEmpty;
      final initUri = isUpdate
          ? Uri.parse(
              'https://www.googleapis.com/upload/drive/v3/files/$existingDriveFileId'
              '?uploadType=resumable&fields=id,webViewLink',
            )
          : Uri.parse(
              'https://www.googleapis.com/upload/drive/v3/files'
              '?uploadType=resumable&fields=id,webViewLink',
            );

      final metadata = isUpdate
          ? <String, dynamic>{'name': name, 'mimeType': mimeType}
          : <String, dynamic>{
              'name': name,
              'mimeType': mimeType,
              'parents': <String>[parentFolderId],
            };

      var initResponse = await _sendResumableInit(
        client: client,
        uri: initUri,
        method: isUpdate ? 'PATCH' : 'POST',
        token: token,
        mimeType: mimeType,
        totalBytes: totalBytes,
        metadata: metadata,
      );

      // If user deleted the file externally on Drive, recreate cleanly via POST.
      if (isUpdate && initResponse.statusCode == 404) {
        initResponse = await _sendResumableInit(
          client: client,
          uri: Uri.parse(
            'https://www.googleapis.com/upload/drive/v3/files'
            '?uploadType=resumable&fields=id,webViewLink',
          ),
          method: 'POST',
          token: token,
          mimeType: mimeType,
          totalBytes: totalBytes,
          metadata: <String, dynamic>{
            'name': name,
            'mimeType': mimeType,
            'parents': <String>[parentFolderId],
          },
        );
      }

      if (initResponse.statusCode < 200 || initResponse.statusCode >= 300) {
        throw GoogleDriveAuthException(
          'Could not start resumable Drive upload (HTTP ${initResponse.statusCode}).',
        );
      }

      final sessionLocation = initResponse.headers['location'];
      if (sessionLocation == null || sessionLocation.isEmpty) {
        throw const GoogleDriveAuthException(
          'Google Drive did not return a resumable upload session URI.',
        );
      }
      final sessionUri = Uri.parse(sessionLocation);

      if (totalBytes == 0) {
        final emptyRes = await client.put(
          sessionUri,
          headers: const <String, String>{
            'Content-Length': '0',
            'Content-Range': 'bytes */0',
          },
        );
        return _parseDriveFileResult(emptyRes, fallbackId: existingDriveFileId);
      }

      raf = await localFile.open(mode: FileMode.read);
      var offset = 0;
      onProgress?.call(0.0);

      while (offset < totalBytes) {
        final chunk = ResumableUploadHelper.computeChunk(
          offset: offset,
          totalBytes: totalBytes,
          chunkSizeBytes: chunkSizeBytes,
        );

        await raf.setPosition(chunk.start);
        final chunkBytes = await raf.read(chunk.length);

        http.Response? response;
        var attempt = 0;
        while (attempt < 3) {
          attempt++;
          try {
            response = await client.put(
              sessionUri,
              headers: <String, String>{
                'Content-Type': mimeType,
                'Content-Length': '${chunkBytes.length}',
                'Content-Range': chunk.contentRangeHeader,
              },
              body: chunkBytes,
            );
            if (response.statusCode == 308 ||
                (response.statusCode >= 200 && response.statusCode < 300)) {
              break;
            }
            if (response.statusCode >= 500 && attempt < 3) {
              await Future<void>.delayed(Duration(milliseconds: 500 * attempt));
              continue;
            }
            break;
          } catch (_) {
            if (attempt >= 3) rethrow;
            await Future<void>.delayed(Duration(milliseconds: 500 * attempt));
          }
        }

        if (response == null) {
          throw const GoogleDriveAuthException(
            'Resumable upload chunk failed.',
          );
        }

        if (response.statusCode == 308) {
          final nextOffset = ResumableUploadHelper.parseNextOffsetFromRange(
            response.headers['range'],
            fallbackOffset: chunk.end + 1,
          );
          offset = nextOffset > offset ? nextOffset : chunk.end + 1;
          onProgress?.call((offset / totalBytes).clamp(0.0, 0.99));
          continue;
        }

        if (response.statusCode >= 200 && response.statusCode < 300) {
          onProgress?.call(1.0);
          return _parseDriveFileResult(
            response,
            fallbackId: existingDriveFileId,
          );
        }

        throw GoogleDriveAuthException(
          'Drive upload failed (HTTP ${response.statusCode}): ${response.body}',
        );
      }

      throw const GoogleDriveAuthException(
        'Resumable upload ended before completion.',
      );
    } finally {
      await raf?.close();
      client.close();
    }
  }

  Future<http.Response> _sendResumableInit({
    required http.Client client,
    required Uri uri,
    required String method,
    required String token,
    required String mimeType,
    required int totalBytes,
    required Map<String, dynamic> metadata,
  }) {
    final headers = <String, String>{
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json; charset=UTF-8',
      'X-Upload-Content-Type': mimeType,
      'X-Upload-Content-Length': '$totalBytes',
    };
    final body = jsonEncode(metadata);
    return method == 'PATCH'
        ? client.patch(uri, headers: headers, body: body)
        : client.post(uri, headers: headers, body: body);
  }

  ({String driveFileId, String webViewLink}) _parseDriveFileResult(
    http.Response response, {
    String? fallbackId,
  }) {
    if (response.body.trim().isNotEmpty) {
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final id = (decoded['id'] as String?) ?? fallbackId ?? '';
      final link =
          (decoded['webViewLink'] as String?) ??
          'https://drive.google.com/file/d/$id/view';
      return (driveFileId: id, webViewLink: link);
    }
    final id = fallbackId ?? '';
    return (
      driveFileId: id,
      webViewLink: 'https://drive.google.com/file/d/$id/view',
    );
  }

  /// Streams a Drive file directly to a `.download` temp file and atomically
  /// renames it into [destinationFile] to prevent OOM or half-written corrupt files.
  Future<File> downloadMediaStreaming({
    required String driveFileId,
    required File destinationFile,
    int expectedBytes = 0,
    void Function(double progress)? onProgress,
  }) {
    return _withDriveApi((api) async {
      final result = await api.files.get(
        driveFileId,
        downloadOptions: drive.DownloadOptions.fullMedia,
      );
      if (result is! drive.Media) {
        throw const GoogleDriveAuthException(
          'Could not stream file from Google Drive.',
        );
      }

      final tmp = File('${destinationFile.path}.download');
      final sink = tmp.openWrite();
      var received = 0;
      try {
        await for (final chunk in result.stream) {
          sink.add(chunk);
          received += chunk.length;
          if (expectedBytes > 0 && onProgress != null) {
            onProgress((received / expectedBytes).clamp(0.0, 0.99));
          }
        }
        await sink.flush();
        await sink.close();
        if (await destinationFile.exists()) {
          await destinationFile.delete();
        }
        onProgress?.call(1.0);
        return await tmp.rename(destinationFile.path);
      } catch (e) {
        await sink.close();
        if (await tmp.exists()) await tmp.delete();
        rethrow;
      }
    });
  }

  /// Streams a regular Drive file (or exports a Google Doc/Sheet/Slide as PDF)
  /// directly to [destinationFile] via authenticated OAuth Bearer token.
  /// Supports cancellation, inline progress callbacks, and 1 automatic token
  /// refresh on HTTP `401`. Never triggers an Android account-picker popup.
  Future<File> downloadOrExportToFile({
    required String driveFileId,
    required String mimeType,
    required File destinationFile,
    bool useReadOnlyToken = false,
    int expectedBytes = 0,
    void Function(double progress)? onProgress,
    bool Function()? isCanceled,
  }) async {
    Future<String> getToken({bool forceRefresh = false}) async {
      if (forceRefresh) {
        final prev = useReadOnlyToken
            ? _cachedReadOnlyToken
            : _cachedAccessToken;
        if (prev != null && prev.isNotEmpty) {
          try {
            await GoogleSignIn.instance.authorizationClient
                .clearAuthorizationToken(accessToken: prev);
          } catch (_) {}
        }
        if (useReadOnlyToken) {
          _cachedReadOnlyToken = null;
        } else {
          _cachedAccessToken = null;
        }
      }
      if (useReadOnlyToken) {
        try {
          return await ensureReadOnlyAccess(interactive: forceRefresh);
        } catch (_) {
          // Fall back to regular drive.file token for files created by LockDX.
          return _obtainValidToken(allowInteractiveAuth: forceRefresh);
        }
      }
      return _obtainValidToken(allowInteractiveAuth: false);
    }

    final isWorkspaceDoc =
        mimeType == 'application/vnd.google-apps.document' ||
        mimeType == 'application/vnd.google-apps.spreadsheet' ||
        mimeType == 'application/vnd.google-apps.presentation';

    final uri = isWorkspaceDoc
        ? Uri.https(
            'www.googleapis.com',
            '/drive/v3/files/$driveFileId/export',
            const <String, String>{'mimeType': 'application/pdf'},
          )
        : Uri.https(
            'www.googleapis.com',
            '/drive/v3/files/$driveFileId',
            const <String, String>{'alt': 'media'},
          );

    var token = await getToken();
    final client = http.Client();
    final tmp = File('${destinationFile.path}.part');
    try {
      http.StreamedResponse response;
      Future<http.StreamedResponse> sendOnce(String accessToken) {
        final req = http.Request('GET', uri);
        req.headers['Authorization'] = 'Bearer $accessToken';
        return client.send(req);
      }

      response = await sendOnce(token);
      if (response.statusCode == 401) {
        await response.stream.drain<void>();
        token = await getToken(forceRefresh: true);
        response = await sendOnce(token);
      }

      if (response.statusCode == 403) {
        await response.stream.drain<void>();
        throw const GoogleDriveAuthException(
          'Access denied (403). Check Google Drive permissions and retry.',
          statusCode: 403,
        );
      }
      if (response.statusCode == 404) {
        await response.stream.drain<void>();
        throw const GoogleDriveAuthException(
          'File not found on Google Drive (404).',
          statusCode: 404,
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.stream.drain<void>();
        throw GoogleDriveAuthException(
          'Google Drive returned HTTP ${response.statusCode}.',
          statusCode: response.statusCode,
        );
      }

      final total = (response.contentLength ?? 0) > 0
          ? response.contentLength!
          : expectedBytes;

      if (!await destinationFile.parent.exists()) {
        await destinationFile.parent.create(recursive: true);
      }
      final sink = tmp.openWrite();
      var received = 0;
      try {
        await for (final chunk in response.stream) {
          if (isCanceled?.call() == true) {
            throw const GoogleDriveAuthException(
              'Download canceled.',
              isCanceled: true,
            );
          }
          sink.add(chunk);
          received += chunk.length;
          if (total > 0 && onProgress != null) {
            onProgress((received / total).clamp(0.0, 0.99));
          }
        }
        await sink.flush();
        await sink.close();
        if (await destinationFile.exists()) {
          await destinationFile.delete();
        }
        onProgress?.call(1.0);
        return await tmp.rename(destinationFile.path);
      } catch (e) {
        await sink.close();
        if (await tmp.exists()) await tmp.delete();
        rethrow;
      }
    } on SocketException {
      if (await tmp.exists()) await tmp.delete();
      throw const GoogleDriveAuthException(
        'No internet connection. Check network and try again.',
      );
    } finally {
      client.close();
    }
  }

  VaultItemType _inferTypeFromParentOrExt(
    String parentId,
    Map<String, String> defaultIds,
    String ext,
  ) {
    for (final entry in defaultIds.entries) {
      if (entry.value == parentId) {
        return VaultItemType.fromString(entry.key);
      }
    }
    return FileNameHelper.inferVaultType(ext);
  }

  String _colorKeyForIndex(int index) {
    const keys = <String>['blue', 'purple', 'cyan', 'pink'];
    return keys[index % keys.length];
  }

  String _escapeQuery(String value) {
    return value.replaceAll('\\', '\\\\').replaceAll("'", "\\'");
  }

  String _friendlySignInError(
    GoogleSignInException e, {
    String signingSha1 = '',
  }) {
    return formatSignInError(
      code: e.code,
      description: e.description,
      signingSha1: signingSha1,
    );
  }

  /// Decodes Android Play Services `ApiException` / `SDK reported an exception`
  /// messages into clear actionable diagnostics (including `com.ajaydx.lockdx` + SHA-1).
  static String formatSignInError({
    required GoogleSignInExceptionCode code,
    String? description,
    String signingSha1 = '',
  }) {
    final raw = (description ?? '').trim();
    final lower = raw.toLowerCase();
    final shaLine = signingSha1.isNotEmpty
        ? '\nInstalled APK SHA-1: $signingSha1'
        : '';

    if (code == GoogleSignInExceptionCode.clientConfigurationError ||
        lower.contains('developer_error') ||
        lower.contains('unknown calling package') ||
        RegExp(r'\b10\s*:').hasMatch(lower) ||
        lower.contains('status code: 10')) {
      return 'OAuth config mismatch (ApiException 10).\n'
          'Register package com.ajaydx.lockdx + this exact SHA-1 in Google Cloud Console '
          '(Android OAuth Client ID).$shaLine\nRaw: $raw';
    }
    if (lower.contains('12500') || lower.contains('access_denied')) {
      return 'OAuth consent / scope rejected (12500).\n'
          'Enable Google Drive API, add scopes drive.appdata + drive.file, '
          'and add your Gmail under Test Users in Google Cloud Console.$shaLine\nRaw: $raw';
    }
    if (lower.contains('12501') || code == GoogleSignInExceptionCode.canceled) {
      return 'Google Sign-In was canceled.';
    }
    if (RegExp(r'\b7\s*:').hasMatch(lower) || lower.contains('network_error')) {
      return 'Network error during Google Sign-In (code 7). Check internet and retry.';
    }
    if (RegExp(r'\b16\s*:').hasMatch(lower) ||
        lower.contains('cannot find a matching credential')) {
      return 'Google Play Services account/credential error (code 16). '
          'Confirm package com.ajaydx.lockdx + SHA-1 match in Google Cloud Console.$shaLine\nRaw: $raw';
    }
    if (code == GoogleSignInExceptionCode.providerConfigurationError) {
      return 'Google Play Services or OAuth provider error. '
          'Check README_GOOGLE_DRIVE_SETUP.md.$shaLine\nRaw: $raw';
    }
    return raw.isNotEmpty
        ? '$raw$shaLine'
        : 'Google Sign-In failed (${code.name}).$shaLine';
  }
}
