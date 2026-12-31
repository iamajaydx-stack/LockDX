import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;

import '../models/vault_models.dart';

class GoogleDriveAuthException implements Exception {
  const GoogleDriveAuthException(this.message, {this.isCanceled = false});
  final String message;
  final bool isCanceled;

  @override
  String toString() => message;
}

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

/// Google Drive dual-storage service (zero custom backend server):
/// - Hidden `appDataFolder` (`drive.appdata`): encrypted manifest + passwords
/// - Visible `LockDX Vault` (`drive.file`): unencrypted Documents/Photos/Videos/APKs/Other Files
class GoogleDriveService {
  static const List<String> requiredScopes = <String>[
    'https://www.googleapis.com/auth/drive.appdata',
    'https://www.googleapis.com/auth/drive.file',
  ];

  static const String appDataManifestName = 'vault_manifest.enc';
  static const String appDataPasswordsName = 'passwords_vault.enc';
  static const String rootVaultFolderName = 'LockDX Vault';
  static const String folderMimeType = 'application/vnd.google-apps.folder';

  bool _initialized = false;
  String? _currentEmail;
  String? _currentDisplayName;
  String? _cachedAccessToken;

  String? get currentEmail => _currentEmail;
  String? get currentDisplayName => _currentDisplayName;
  bool get isSignedIn =>
      _cachedAccessToken != null && _cachedAccessToken!.isNotEmpty;

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    await GoogleSignIn.instance.initialize();
    _initialized = true;
  }

  /// Checks silently for an already-authorized Drive token (no UI popup, no serverClientId).
  Future<String?> restoreSessionSilently() async {
    try {
      await _ensureInitialized();
      final authz = await GoogleSignIn.instance.authorizationClient
          .authorizationForScopes(requiredScopes);
      if (authz == null || authz.accessToken.isEmpty) {
        return null;
      }
      _cachedAccessToken = authz.accessToken;
      if (_currentEmail == null || _currentEmail!.isEmpty) {
        await _fetchUserProfileFromDrive(_cachedAccessToken!);
      }
      return _currentEmail ?? 'Google Drive';
    } catch (_) {
      return null;
    }
  }

  /// Interactive Google Drive OAuth authorization requesting BOTH
  /// `drive.appdata` and `drive.file` scopes via Play Services `AuthorizationClient`.
  /// Works strictly with Android OAuth Client ID (`com.ajaydx.lockdx` + SHA-1),
  /// without requiring `serverClientId` or `google-services.json`.
  Future<String> signInInteractive() async {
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
      final email = await _fetchUserProfileFromDrive(authz.accessToken);
      return email ?? _currentEmail ?? 'Connected Google Account';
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

  Future<String?> _fetchUserProfileFromDrive(String accessToken) async {
    final httpClient = http.Client();
    try {
      final api = drive.DriveApi(_BearerAuthClient(accessToken, httpClient));
      final about = await api.about.get(
        $fields: 'user(emailAddress,displayName)',
      );
      final email = about.user?.emailAddress;
      if (email != null && email.isNotEmpty) {
        _currentEmail = email;
      }
      final name = about.user?.displayName;
      if (name != null && name.isNotEmpty) {
        _currentDisplayName = name;
      }
      return _currentEmail;
    } catch (_) {
      return _currentEmail;
    } finally {
      httpClient.close();
    }
  }

  Future<void> signOut() async {
    try {
      await _ensureInitialized();
      if (_cachedAccessToken != null && _cachedAccessToken!.isNotEmpty) {
        try {
          await GoogleSignIn.instance.authorizationClient
              .clearAuthorizationToken(accessToken: _cachedAccessToken!);
        } catch (_) {}
      }
      await GoogleSignIn.instance.signOut();
    } catch (_) {
      // Safe no-op.
    } finally {
      _currentEmail = null;
      _currentDisplayName = null;
      _cachedAccessToken = null;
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
          return await action(retryApi);
        }
        rethrow;
      }
    } finally {
      httpClient.close();
    }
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
            $fields: 'nextPageToken, files(id, name, mimeType, size, webViewLink, createdTime, modifiedTime)',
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
