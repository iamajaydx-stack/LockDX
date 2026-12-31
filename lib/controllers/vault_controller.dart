import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../i18n/app_strings.dart';
import '../models/vault_models.dart';
import '../services/crypto_service.dart';
import '../services/google_drive_service.dart';
import '../services/preview_cache_service.dart';
import '../services/security_service.dart';
import '../services/sync_policy.dart';
import '../services/vault_storage_service.dart';

enum AppAuthGate { needsSetup, locked, unlocked }

class SyncOperationResult {
  const SyncOperationResult({
    required this.success,
    required this.message,
    this.skipped = false,
  });

  final bool success;
  final String message;
  final bool skipped;
}

class VaultController extends ChangeNotifier {
  VaultController({
    required BootFlags initialBootFlags,
    VaultStorageService? storageService,
    CryptoService? cryptoService,
    SecurityService? securityService,
    GoogleDriveService? driveService,
    PreviewCacheService? previewCacheService,
    Connectivity? connectivity,
  }) : _bootFlags = initialBootFlags,
       _storage = storageService ?? VaultStorageService(),
       _crypto = cryptoService ?? CryptoService(),
       _security = securityService ?? SecurityService(),
       _drive = driveService ?? GoogleDriveService(),
       _previewCache = previewCacheService ?? PreviewCacheService(),
       _connectivity = connectivity ?? Connectivity() {
    _gate = _bootFlags.isVaultSetup
        ? AppAuthGate.locked
        : AppAuthGate.needsSetup;
  }

  static const Uuid _uuid = Uuid();

  final VaultStorageService _storage;
  final CryptoService _crypto;
  final SecurityService _security;
  final GoogleDriveService _drive;
  final PreviewCacheService _previewCache;
  final Connectivity _connectivity;
  final SyncDebouncer _debouncer = SyncDebouncer();

  BootFlags _bootFlags;
  AppAuthGate _gate = AppAuthGate.needsSetup;
  VaultManifest? _manifest;
  Uint8List? _dek;

  List<PasswordEntry> _passwords = <PasswordEntry>[];
  List<VaultFolder> _passwordFolders = <VaultFolder>[];
  List<VaultFolder> _vaultFolders = <VaultFolder>[];
  List<VaultMediaItem> _mediaItems = <VaultMediaItem>[];

  bool _isBusy = false;
  bool _isSyncing = false;
  String? _statusMessage;
  String? _lastDriveError;
  String? _rootDriveWebViewLink;
  DateTime? _backgroundedAt;

  final Map<String, double> _transferProgress = <String, double>{};
  final Map<String, bool> _transferIsUpload = <String, bool>{};

  // Optional "All Drive" read-only browser state (never fetched on sign-in)
  List<DriveBrowserItem> _allDriveItems = <DriveBrowserItem>[];
  bool _allDriveLoading = false;
  String? _allDriveError;
  bool _allDriveScopeDenied = false;
  String? _allDriveNextPageToken;
  List<({String? id, String name})> _allDriveBreadcrumbs =
      <({String? id, String name})>[(id: null, name: 'My Drive')];

  // Getters
  BootFlags get bootFlags => _bootFlags;
  AppStrings get strings => AppStrings(_bootFlags.language);
  AppAuthGate get gate => _gate;
  bool get isUnlocked => _gate == AppAuthGate.unlocked && _dek != null;
  bool get isBusy => _isBusy;
  bool get isSyncing => _isSyncing;
  String? get statusMessage => _statusMessage;
  String? get lastDriveError => _lastDriveError;

  String? get googleEmail => _drive.currentEmail ?? _bootFlags.googleEmail;
  String? get googleDisplayName =>
      _drive.currentDisplayName ?? _bootFlags.googleDisplayName;
  String? get googlePhotoUrl =>
      _drive.currentPhotoUrl ?? _bootFlags.googlePhotoUrl;
  DriveStorageQuota? get driveQuota =>
      _drive.lastQuota ?? _bootFlags.cachedQuota;
  bool get isDriveConnected =>
      _drive.isSignedIn || (_bootFlags.googleEmail?.isNotEmpty ?? false);

  String? get rootDriveFolderId =>
      _manifest?.rootDriveFolderId ?? _bootFlags.rootDriveFolderId;
  String? get rootDriveWebViewLink =>
      _rootDriveWebViewLink ??
      (rootDriveFolderId != null
          ? 'https://drive.google.com/drive/folders/$rootDriveFolderId'
          : null);

  List<DriveBrowserItem> get allDriveItems =>
      List<DriveBrowserItem>.unmodifiable(_allDriveItems);
  bool get allDriveLoading => _allDriveLoading;
  String? get allDriveError => _allDriveError;
  bool get allDriveScopeDenied => _allDriveScopeDenied;
  bool get allDriveHasMore =>
      _allDriveNextPageToken != null && _allDriveNextPageToken!.isNotEmpty;
  List<({String? id, String name})> get allDriveBreadcrumbs =>
      List<({String? id, String name})>.unmodifiable(_allDriveBreadcrumbs);

  final Set<String> _canceledTransfers = <String>{};

  PreviewCacheService get previewCache => _previewCache;
  CryptoService get crypto => _crypto;
  SecurityService get security => _security;
  VaultStorageService get storage => _storage;

  List<PasswordEntry> get activePasswords =>
      _passwords.where((e) => !e.isDeleted).toList();
  List<PasswordEntry> get deletedPasswords =>
      _passwords.where((e) => e.isDeleted).toList();
  List<VaultFolder> get passwordFolders =>
      List<VaultFolder>.unmodifiable(_passwordFolders);
  List<VaultFolder> get vaultFolders =>
      List<VaultFolder>.unmodifiable(_vaultFolders);
  List<VaultMediaItem> get activeMediaItems =>
      _mediaItems.where((e) => !e.isDeleted).toList();
  List<VaultMediaItem> get deletedMediaItems =>
      _mediaItems.where((e) => e.isDeleted).toList();

  double? transferProgressFor(String itemId) => _transferProgress[itemId];
  bool isItemUploading(String itemId) =>
      _transferProgress.containsKey(itemId) &&
      (_transferIsUpload[itemId] ?? true);
  bool isItemDownloading(String itemId) =>
      _transferProgress.containsKey(itemId) &&
      !(_transferIsUpload[itemId] ?? true);

  List<VaultMediaItem> get pendingUploadMediaItems => _mediaItems
      .where(
        (e) =>
            !e.isDeleted &&
            e.hasLocalCopy &&
            (e.syncStatus == SyncStatus.pendingUpload ||
                e.syncStatus == SyncStatus.localOnly),
      )
      .toList();

  void clearDriveError() {
    if (_lastDriveError == null) return;
    _lastDriveError = null;
    notifyListeners();
  }

  /// Runs strictly AFTER the first frame renders.
  Future<void> performPostFirstFrameInit() async {
    await _security.setFlagSecure(_bootFlags.screenshotBlockEnabled);

    if (_bootFlags.isVaultSetup &&
        !_bootFlags.appLockEnabled &&
        _gate == AppAuthGate.locked) {
      await _trySessionUnlockWithoutPrompt();
    }
  }

  Future<void> _trySessionUnlockWithoutPrompt() async {
    try {
      final manifest = await _storage.loadManifest();
      final encoded = await _security.readSessionDek();
      if (manifest == null || encoded == null || encoded.isEmpty) return;
      final candidate = _crypto.decodeKeyBase64(encoded);
      final valid = await _crypto.verifyDek(
        candidate,
        manifest.verificationToken,
      );
      if (!valid) {
        _crypto.wipeKey(candidate);
        await _security.wipeSessionDek();
        return;
      }
      _manifest = manifest;
      _dek = candidate;
      await _loadUnlockedLocalData();
      _gate = AppAuthGate.unlocked;
      notifyListeners();
      unawaited(_maybeSyncAfterUnlock());
    } catch (_) {
      // Fall back gracefully to Unlock screen.
    }
  }

  // ---------------------------------------------------------------------------
  // Lifecycle (auto-lock & pause debounce timer on background)
  // ---------------------------------------------------------------------------

  void onAppPaused() {
    _debouncer.pause();
    _backgroundedAt = DateTime.now().toUtc();
    if (isUnlocked &&
        _bootFlags.appLockEnabled &&
        _bootFlags.autoLockSeconds == 0) {
      lockVault();
    }
  }

  void onAppResumed() {
    _debouncer.resume();
    final bgAt = _backgroundedAt;
    _backgroundedAt = null;
    if (!isUnlocked || !_bootFlags.appLockEnabled || bgAt == null) return;
    final limit = _bootFlags.autoLockSeconds;
    if (limit >= 0 &&
        DateTime.now().toUtc().difference(bgAt).inSeconds >= limit) {
      lockVault();
    }
  }

  void lockVault() {
    _debouncer.cancel();
    _crypto.wipeKey(_dek);
    _dek = null;
    _passwords = <PasswordEntry>[];
    _passwordFolders = <VaultFolder>[];
    _mediaItems = <VaultMediaItem>[];
    _vaultFolders = <VaultFolder>[];
    _gate = _bootFlags.isVaultSetup
        ? AppAuthGate.locked
        : AppAuthGate.needsSetup;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Master Password Setup, Unlock & Verification (strictly only lock method)
  // ---------------------------------------------------------------------------

  Future<String?> createNewVault({required String masterPassword}) async {
    _isBusy = true;
    _statusMessage = null;
    notifyListeners();
    try {
      final bundle = await _crypto.createVaultCrypto(masterPassword);
      final now = DateTime.now().toUtc();
      final payload = EncryptedVaultPayload(
        passwords: const <PasswordEntry>[],
        passwordFolders: const <VaultFolder>[],
        updatedAt: now,
      );
      final hash = _crypto.sha256HexString(payload.toJsonString());
      final envelope = await _crypto.encryptJsonMap(
        payload.toJson(),
        bundle.dek,
      );

      final manifest = VaultManifest(
        saltBase64: bundle.saltBase64,
        pbkdf2Iterations: bundle.pbkdf2Iterations,
        wrappedDek: bundle.wrappedDek,
        verificationToken: bundle.verificationToken,
        updatedAt: now,
        lastPayloadHash: hash,
      );

      await _storage.saveManifest(manifest);
      await _storage.saveEncryptedPasswordsEnvelope(envelope);
      await _storage.saveMediaIndex(
        items: const <VaultMediaItem>[],
        vaultFolders: const <VaultFolder>[],
      );

      _manifest = manifest;
      _dek = bundle.dek;
      _passwords = <PasswordEntry>[];
      _passwordFolders = <VaultFolder>[];
      _mediaItems = <VaultMediaItem>[];
      _vaultFolders = <VaultFolder>[];

      _bootFlags = _bootFlags.copyWith(
        isVaultSetup: true,
        appLockEnabled: true,
      );
      await _storage.saveBootFlags(_bootFlags);
      _gate = AppAuthGate.unlocked;
      return null;
    } catch (e) {
      return e.toString();
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<String?> unlockWithPassword(String masterPassword) async {
    _isBusy = true;
    _statusMessage = null;
    notifyListeners();
    try {
      final manifest = _manifest ?? await _storage.loadManifest();
      if (manifest == null) {
        return strings.wrongMasterPassword;
      }
      final dek = await _crypto.unlockWithMasterPassword(
        masterPassword: masterPassword,
        saltBase64: manifest.saltBase64,
        iterations: manifest.pbkdf2Iterations,
        wrappedDek: manifest.wrappedDek,
        verificationToken: manifest.verificationToken,
      );
      _manifest = manifest;
      _dek = dek;
      await _loadUnlockedLocalData();
      _gate = AppAuthGate.unlocked;
      unawaited(_maybeSyncAfterUnlock());
      return null;
    } on InvalidMasterPasswordException {
      return strings.wrongMasterPassword;
    } catch (e) {
      return e.toString();
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Verifies the app-open Master Password via stored PBKDF2 salt + KEK wrapped DEK
  /// before revealing an already-saved password. Never uses plain-text comparison.
  Future<bool> verifyMasterPassword(
    String masterPassword, {
    bool useIsolate = true,
  }) async {
    if (masterPassword.isEmpty) return false;
    final manifest = _manifest ?? await _storage.loadManifest();
    if (manifest == null) return false;
    Uint8List? candidate;
    try {
      candidate = await _crypto.unlockWithMasterPassword(
        masterPassword: masterPassword,
        saltBase64: manifest.saltBase64,
        iterations: manifest.pbkdf2Iterations,
        wrappedDek: manifest.wrappedDek,
        verificationToken: manifest.verificationToken,
        useIsolate: useIsolate,
      );
      return true;
    } on InvalidMasterPasswordException {
      return false;
    } catch (_) {
      return false;
    } finally {
      _crypto.wipeKey(candidate);
    }
  }

  Future<void> _loadUnlockedLocalData() async {
    final dek = _dek;
    if (dek == null) return;

    final env = await _storage.loadEncryptedPasswordsEnvelope();
    if (env != null && env.trim().isNotEmpty) {
      try {
        final decoded = await _crypto.decryptJsonMap(env, dek);
        final payload = EncryptedVaultPayload.fromJson(decoded);
        _passwords = payload.passwords;
        _passwordFolders = payload.passwordFolders;
      } catch (_) {
        _passwords = <PasswordEntry>[];
        _passwordFolders = <VaultFolder>[];
      }
    }

    final mediaData = await _storage.loadMediaIndex();
    _mediaItems = mediaData.items;
    _vaultFolders = mediaData.vaultFolders;
  }

  Future<void> _persistPasswordsLocallyAndScheduleSync() async {
    final dek = _dek;
    final manifest = _manifest;
    if (dek == null || manifest == null) return;

    final now = DateTime.now().toUtc();
    final payload = EncryptedVaultPayload(
      passwords: _passwords,
      passwordFolders: _passwordFolders,
      updatedAt: now,
    );
    final hash = _crypto.sha256HexString(payload.toJsonString());
    final envelope = await _crypto.encryptJsonMap(payload.toJson(), dek);

    _manifest = manifest.copyWith(updatedAt: now, lastPayloadHash: hash);
    await _storage.saveEncryptedPasswordsEnvelope(envelope);
    await _storage.saveManifest(_manifest!);

    if (isDriveConnected) {
      _debouncer.schedule(() {
        unawaited(syncNow(force: false, reasonEdit: true));
      });
    }
  }

  Future<void> _persistMediaIndexLocally() async {
    await _storage.saveMediaIndex(
      items: _mediaItems,
      vaultFolders: _vaultFolders,
    );
  }

  // ---------------------------------------------------------------------------
  // Passwords CRUD & Folders (Encrypted in drive.appdata)
  // ---------------------------------------------------------------------------

  Future<void> addPassword(PasswordEntry entry) async {
    _passwords = <PasswordEntry>[entry, ..._passwords];
    notifyListeners();
    await _persistPasswordsLocallyAndScheduleSync();
  }

  Future<void> updatePassword(PasswordEntry updated) async {
    final stamped = updated.copyWith(updatedAt: DateTime.now().toUtc());
    _passwords = _passwords
        .map((e) => e.id == stamped.id ? stamped : e)
        .toList();
    notifyListeners();
    await _persistPasswordsLocallyAndScheduleSync();
  }

  Future<void> renamePassword(String id, String newTitle) async {
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty) return;
    _passwords = _passwords.map((e) {
      if (e.id != id) return e;
      return e.copyWith(title: trimmed, updatedAt: DateTime.now().toUtc());
    }).toList();
    notifyListeners();
    await _persistPasswordsLocallyAndScheduleSync();
  }

  Future<void> movePasswordToFolder(String id, String? folderId) async {
    _passwords = _passwords.map((e) {
      if (e.id != id) return e;
      return e.copyWith(folderId: folderId, updatedAt: DateTime.now().toUtc());
    }).toList();
    notifyListeners();
    await _persistPasswordsLocallyAndScheduleSync();
  }

  Future<void> togglePinPassword(String id) async {
    _passwords = _passwords.map((e) {
      if (e.id != id) return e;
      return e.copyWith(
        isFavorite: !e.isFavorite,
        updatedAt: DateTime.now().toUtc(),
      );
    }).toList();
    notifyListeners();
    await _persistPasswordsLocallyAndScheduleSync();
  }

  Future<void> softDeletePassword(String id) async {
    final now = DateTime.now().toUtc();
    _passwords = _passwords.map((e) {
      if (e.id != id) return e;
      return e.copyWith(deletedAt: now, updatedAt: now, isFavorite: false);
    }).toList();
    notifyListeners();
    await _persistPasswordsLocallyAndScheduleSync();
  }

  Future<void> restorePassword(String id) async {
    final now = DateTime.now().toUtc();
    _passwords = _passwords.map((e) {
      if (e.id != id) return e;
      return e.copyWith(deletedAt: null, updatedAt: now);
    }).toList();
    notifyListeners();
    await _persistPasswordsLocallyAndScheduleSync();
  }

  Future<void> deletePasswordForever(String id) async {
    _passwords = _passwords.where((e) => e.id != id).toList();
    notifyListeners();
    await _persistPasswordsLocallyAndScheduleSync();
  }

  Future<VaultFolder> createFolder({
    required String name,
    required VaultFolderScope scope,
    String colorKey = 'blue',
  }) async {
    final now = DateTime.now().toUtc();
    String? driveFolderId;

    if (scope == VaultFolderScope.vault &&
        isDriveConnected &&
        _drive.isSignedIn) {
      try {
        final rootId =
            rootDriveFolderId ??
            (await _drive.ensureRootVaultFolder(
              cachedFolderId: rootDriveFolderId,
            )).id;
        driveFolderId = await _drive.createDriveFolder(
          name.trim(),
          parentFolderId: rootId,
        );
      } catch (e) {
        _lastDriveError = e.toString();
      }
    }

    final folder = VaultFolder(
      id: _uuid.v4(),
      name: name.trim(),
      scope: scope,
      driveFolderId: driveFolderId,
      colorKey: colorKey,
      createdAt: now,
      updatedAt: now,
    );

    if (scope == VaultFolderScope.passwords) {
      _passwordFolders = <VaultFolder>[..._passwordFolders, folder];
      notifyListeners();
      await _persistPasswordsLocallyAndScheduleSync();
    } else {
      _vaultFolders = <VaultFolder>[..._vaultFolders, folder];
      notifyListeners();
      await _persistMediaIndexLocally();
    }
    return folder;
  }

  Future<void> renameFolder(VaultFolder folder, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    final now = DateTime.now().toUtc();

    if (folder.scope == VaultFolderScope.passwords) {
      _passwordFolders = _passwordFolders
          .map(
            (f) => f.id == folder.id
                ? f.copyWith(name: trimmed, updatedAt: now)
                : f,
          )
          .toList();
      notifyListeners();
      await _persistPasswordsLocallyAndScheduleSync();
    } else {
      _vaultFolders = _vaultFolders
          .map(
            (f) => f.id == folder.id
                ? f.copyWith(name: trimmed, updatedAt: now)
                : f,
          )
          .toList();
      notifyListeners();
      await _persistMediaIndexLocally();
      if (folder.driveFolderId != null && _drive.isSignedIn) {
        try {
          await _drive.renameDriveItem(folder.driveFolderId!, trimmed);
        } catch (e) {
          _lastDriveError = e.toString();
          notifyListeners();
        }
      }
    }
  }

  Future<void> deleteFolderSafe(
    VaultFolder folder, {
    required bool moveItemsToRecycleBin,
  }) async {
    final now = DateTime.now().toUtc();

    if (folder.scope == VaultFolderScope.passwords) {
      _passwordFolders = _passwordFolders
          .where((f) => f.id != folder.id)
          .toList();
      _passwords = _passwords.map((e) {
        if (e.folderId != folder.id) return e;
        return e.copyWith(
          folderId: null,
          deletedAt: moveItemsToRecycleBin ? now : e.deletedAt,
          updatedAt: now,
        );
      }).toList();
      notifyListeners();
      await _persistPasswordsLocallyAndScheduleSync();
      return;
    }

    _vaultFolders = _vaultFolders.where((f) => f.id != folder.id).toList();
    final affectedItems = _mediaItems
        .where((i) => i.folderId == folder.id)
        .toList();
    _mediaItems = _mediaItems.map((i) {
      if (i.folderId != folder.id) return i;
      return i.copyWith(
        folderId: null,
        deletedAt: moveItemsToRecycleBin ? now : i.deletedAt,
        updatedAt: now,
      );
    }).toList();
    notifyListeners();
    await _persistMediaIndexLocally();

    if (_drive.isSignedIn) {
      for (final item in affectedItems) {
        final dId = item.driveFileId;
        if (dId == null) continue;
        try {
          if (moveItemsToRecycleBin) {
            await _drive.trashDriveItem(dId, trashed: true);
          } else {
            final fallbackParent = await _resolveDriveParentForItem(
              item.copyWith(folderId: null),
            );
            if (fallbackParent != null) {
              await _drive.moveDriveItem(
                dId,
                newParentId: fallbackParent,
                previousParentId: folder.driveFolderId,
              );
            }
          }
        } catch (e) {
          _lastDriveError = e.toString();
        }
      }
      if (folder.driveFolderId != null) {
        try {
          await _drive.trashDriveItem(folder.driveFolderId!, trashed: true);
        } catch (e) {
          _lastDriveError = e.toString();
        }
      }
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------------------
  // Vault Media Items (Unencrypted visible LockDX Vault on Google Drive)
  // ---------------------------------------------------------------------------

  Future<VaultMediaItem> importVaultMedia({
    required Stream<List<int>> byteStream,
    required String originalFileName,
    required String customDisplayName,
    required int knownSizeBytes,
    String? folderId,
    VaultItemType? explicitType,
  }) async {
    final item = await _storage.importLocalFile(
      byteStream: byteStream,
      originalFileName: originalFileName,
      customDisplayName: customDisplayName,
      knownSizeBytes: knownSizeBytes,
      folderId: folderId,
      explicitType: explicitType,
    );
    _mediaItems = <VaultMediaItem>[item, ..._mediaItems];
    notifyListeners();
    await _persistMediaIndexLocally();

    if (item.isAutoSyncEligible && _drive.isSignedIn) {
      unawaited(uploadVaultItem(item, isAutoSync: true));
    }
    return item;
  }

  Future<void> renameVaultItem(
    VaultMediaItem item,
    String requestedName,
  ) async {
    final newName = FileNameHelper.renamePreservingExtension(
      requestedName,
      item.extension,
    );
    final updated = item.copyWith(
      name: newName,
      updatedAt: DateTime.now().toUtc(),
    );
    _mediaItems = _mediaItems
        .map((i) => i.id == item.id ? updated : i)
        .toList();
    notifyListeners();
    await _persistMediaIndexLocally();

    if (updated.driveFileId != null && _drive.isSignedIn) {
      try {
        await _drive.renameDriveItem(updated.driveFileId!, newName);
      } catch (e) {
        _lastDriveError = e.toString();
        notifyListeners();
      }
    }
  }

  Future<void> moveVaultItemToFolder(
    VaultMediaItem item,
    String? folderId,
  ) async {
    final oldFolderId = item.folderId;
    final updated = item.copyWith(
      folderId: folderId,
      updatedAt: DateTime.now().toUtc(),
    );
    _mediaItems = _mediaItems
        .map((i) => i.id == item.id ? updated : i)
        .toList();
    notifyListeners();
    await _persistMediaIndexLocally();

    if (updated.driveFileId != null && _drive.isSignedIn) {
      try {
        final newParent = await _resolveDriveParentForItem(updated);
        String? prevParent;
        if (oldFolderId != null) {
          prevParent = _vaultFolders
              .where((f) => f.id == oldFolderId)
              .map((f) => f.driveFolderId)
              .firstOrNull;
        }
        if (newParent != null) {
          await _drive.moveDriveItem(
            updated.driveFileId!,
            newParentId: newParent,
            previousParentId: prevParent,
          );
        }
      } catch (e) {
        _lastDriveError = e.toString();
        notifyListeners();
      }
    }
  }

  Future<bool> _isOnUnmeteredNetwork() async {
    try {
      final results = await _connectivity.checkConnectivity();
      return results.contains(ConnectivityResult.wifi) ||
          results.contains(ConnectivityResult.ethernet);
    } catch (_) {
      return true;
    }
  }

  Future<String?> _resolveDriveParentForItem(VaultMediaItem item) async {
    var manifest = _manifest;
    final rootInfo = await _drive.ensureRootVaultFolder(
      cachedFolderId:
          manifest?.rootDriveFolderId ?? _bootFlags.rootDriveFolderId,
    );
    final defaults = await _drive.ensureDefaultSubfolders(
      rootFolderId: rootInfo.id,
      cachedIds: manifest?.defaultDriveFolders ?? const <String, String>{},
    );
    _rootDriveWebViewLink = rootInfo.webViewLink;
    if (manifest != null) {
      manifest = manifest.copyWith(
        rootDriveFolderId: rootInfo.id,
        defaultDriveFolders: defaults,
      );
      _manifest = manifest;
      await _storage.saveManifest(manifest);
    }
    _bootFlags = _bootFlags.copyWith(rootDriveFolderId: rootInfo.id);
    await _storage.saveBootFlags(_bootFlags);

    if (item.folderId != null) {
      final matches = _vaultFolders
          .where((f) => f.id == item.folderId)
          .toList();
      if (matches.isNotEmpty) {
        final folder = matches.first;
        if (folder.driveFolderId != null && folder.driveFolderId!.isNotEmpty) {
          return folder.driveFolderId!;
        }
        final createdId = await _drive.createDriveFolder(
          folder.name,
          parentFolderId: rootInfo.id,
        );
        _vaultFolders = _vaultFolders
            .map(
              (f) =>
                  f.id == folder.id ? f.copyWith(driveFolderId: createdId) : f,
            )
            .toList();
        await _persistMediaIndexLocally();
        return createdId;
      }
    }

    return defaults[item.type.name] ?? rootInfo.id;
  }

  Future<SyncOperationResult> uploadVaultItem(
    VaultMediaItem item, {
    bool isAutoSync = false,
  }) async {
    if (!item.hasLocalCopy) {
      return const SyncOperationResult(
        success: false,
        message: 'No local copy available to upload.',
      );
    }
    if (item.sizeBytes > VaultMediaItem.maxSingleFileBytes) {
      return SyncOperationResult(success: false, message: strings.fileTooLarge);
    }

    final unmetered = await _isOnUnmeteredNetwork();
    final allowed = SyncPolicy.canUploadMedia(
      item: item,
      isAutoSync: isAutoSync,
      wifiOnlyEnabled: _bootFlags.wifiOnlyMediaUploads,
      onUnmeteredNetwork: unmetered,
    );
    if (!allowed) {
      return SyncOperationResult(
        success: false,
        skipped: true,
        message: strings.wifiOnlyWarning,
      );
    }

    try {
      if (!_drive.isSignedIn) {
        if (isAutoSync) {
          return const SyncOperationResult(
            success: false,
            skipped: true,
            message: 'Sign in to Google Drive to sync.',
          );
        }
        final profile = await _drive.signInInteractive();
        await _applyProfileToBootFlags(profile);
      }

      final file = File(item.localPath!);
      if (!await file.exists()) {
        return const SyncOperationResult(
          success: false,
          message: 'Local file no longer exists.',
        );
      }

      final parentId = await _resolveDriveParentForItem(item);
      if (parentId == null) {
        return const SyncOperationResult(
          success: false,
          message: 'Could not prepare LockDX Vault folder on Drive.',
        );
      }

      _transferProgress[item.id] = 0.0;
      _transferIsUpload[item.id] = true;
      notifyListeners();
      var lastPct = -1;

      final result = await _drive.uploadMediaStreaming(
        localFile: file,
        name: item.name,
        mimeType: item.mimeType,
        parentFolderId: parentId,
        existingDriveFileId: item.driveFileId,
        onProgress: (progress) {
          final pct = (progress * 100).round();
          if (pct != lastPct) {
            lastPct = pct;
            _transferProgress[item.id] = progress.clamp(0.0, 1.0);
            notifyListeners();
          }
        },
      );

      final updated = item.copyWith(
        driveFileId: result.driveFileId,
        webViewLink: result.webViewLink,
        syncStatus: SyncStatus.synced,
        updatedAt: DateTime.now().toUtc(),
      );
      _mediaItems = _mediaItems
          .map((i) => i.id == item.id ? updated : i)
          .toList();
      _transferProgress.remove(item.id);
      _transferIsUpload.remove(item.id);
      _lastDriveError = null;
      await _persistMediaIndexLocally();
      notifyListeners();
      return SyncOperationResult(success: true, message: strings.synced);
    } catch (e) {
      _transferProgress.remove(item.id);
      _transferIsUpload.remove(item.id);
      _lastDriveError = e.toString();
      final errored = item.copyWith(syncStatus: SyncStatus.error);
      _mediaItems = _mediaItems
          .map((i) => i.id == item.id ? errored : i)
          .toList();
      await _persistMediaIndexLocally();
      notifyListeners();
      return SyncOperationResult(success: false, message: e.toString());
    }
  }

  Future<SyncOperationResult> syncPendingMediaBatch() async {
    final pending = pendingUploadMediaItems;
    if (pending.isEmpty) {
      return SyncOperationResult(success: true, message: strings.synced);
    }
    var uploaded = 0;
    String? lastMsg;
    for (final item in pending) {
      final res = await uploadVaultItem(item, isAutoSync: false);
      if (res.success) {
        uploaded++;
      } else {
        lastMsg = res.message;
        if (res.skipped) break;
      }
    }
    return SyncOperationResult(
      success: uploaded > 0 || lastMsg == null,
      message: lastMsg ?? '$uploaded / ${pending.length} uploaded',
    );
  }

  Future<SyncOperationResult> downloadVaultItem(VaultMediaItem item) async {
    if (item.driveFileId == null || item.driveFileId!.isEmpty) {
      return const SyncOperationResult(
        success: false,
        message: 'Item is not uploaded to Google Drive yet.',
      );
    }
    try {
      if (!_drive.isSignedIn) {
        final profile = await _drive.signInInteractive();
        await _applyProfileToBootFlags(profile);
      }
      _transferProgress[item.id] = 0.0;
      _transferIsUpload[item.id] = false;
      notifyListeners();
      var lastPct = -1;

      final destPath = await _storage.buildDownloadDestinationPath(
        item.id,
        item.extension,
      );
      await _drive.downloadMediaStreaming(
        driveFileId: item.driveFileId!,
        destinationFile: File(destPath),
        expectedBytes: item.sizeBytes,
        onProgress: (progress) {
          final pct = (progress * 100).round();
          if (pct != lastPct) {
            lastPct = pct;
            _transferProgress[item.id] = progress.clamp(0.0, 1.0);
            notifyListeners();
          }
        },
      );
      _transferProgress.remove(item.id);
      _transferIsUpload.remove(item.id);
      _lastDriveError = null;
      final updated = item.copyWith(
        localPath: destPath,
        syncStatus: SyncStatus.synced,
        updatedAt: DateTime.now().toUtc(),
      );
      _mediaItems = _mediaItems
          .map((i) => i.id == item.id ? updated : i)
          .toList();
      await _persistMediaIndexLocally();
      notifyListeners();
      return SyncOperationResult(success: true, message: strings.synced);
    } catch (e) {
      _transferProgress.remove(item.id);
      _transferIsUpload.remove(item.id);
      _lastDriveError = e.toString();
      notifyListeners();
      return SyncOperationResult(success: false, message: e.toString());
    }
  }

  Future<void> removeLocalMediaCopy(VaultMediaItem item) async {
    await _storage.deleteLocalFileIfPresent(item.localPath);
    final updated = item.copyWith(
      localPath: null,
      syncStatus: item.driveFileId != null
          ? SyncStatus.cloudOnly
          : SyncStatus.localOnly,
    );
    _mediaItems = _mediaItems
        .map((i) => i.id == item.id ? updated : i)
        .toList();
    notifyListeners();
    await _persistMediaIndexLocally();
  }

  Future<void> softDeleteVaultItem(VaultMediaItem item) async {
    final now = DateTime.now().toUtc();
    _mediaItems = _mediaItems
        .map(
          (i) =>
              i.id == item.id ? i.copyWith(deletedAt: now, updatedAt: now) : i,
        )
        .toList();
    notifyListeners();
    await _persistMediaIndexLocally();

    if (item.driveFileId != null && _drive.isSignedIn) {
      try {
        await _drive.trashDriveItem(item.driveFileId!, trashed: true);
      } catch (e) {
        _lastDriveError = e.toString();
        notifyListeners();
      }
    }
  }

  Future<void> restoreVaultItem(VaultMediaItem item) async {
    final now = DateTime.now().toUtc();
    _mediaItems = _mediaItems
        .map(
          (i) =>
              i.id == item.id ? i.copyWith(deletedAt: null, updatedAt: now) : i,
        )
        .toList();
    notifyListeners();
    await _persistMediaIndexLocally();

    if (item.driveFileId != null && _drive.isSignedIn) {
      try {
        await _drive.trashDriveItem(item.driveFileId!, trashed: false);
      } catch (e) {
        _lastDriveError = e.toString();
        notifyListeners();
      }
    }
  }

  Future<void> deleteVaultItemForever(VaultMediaItem item) async {
    await _storage.deleteLocalFileIfPresent(item.localPath);
    _mediaItems = _mediaItems.where((i) => i.id != item.id).toList();
    notifyListeners();
    await _persistMediaIndexLocally();

    if (item.driveFileId != null && _drive.isSignedIn) {
      try {
        await _drive.deleteDriveItemPermanently(item.driveFileId!);
      } catch (e) {
        _lastDriveError = e.toString();
        notifyListeners();
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Optional Read-Only "All Drive" Browser (on-demand drive.readonly scope)
  // ---------------------------------------------------------------------------

  Future<void> loadAllDriveFolder({
    String? parentId,
    String? folderName,
    bool loadMore = false,
  }) async {
    if (_allDriveLoading) return;
    _allDriveLoading = true;
    _allDriveError = null;
    _allDriveScopeDenied = false;
    notifyListeners();

    try {
      final token = loadMore ? _allDriveNextPageToken : null;
      final page = await _drive.listAllDriveFiles(
        parentFolderId: parentId,
        pageToken: token,
      );
      if (loadMore) {
        _allDriveItems = <DriveBrowserItem>[..._allDriveItems, ...page.items];
      } else {
        _allDriveItems = page.items;
        if (parentId == null) {
          _allDriveBreadcrumbs = <({String? id, String name})>[
            (id: null, name: 'My Drive'),
          ];
        } else {
          final existingIdx = _allDriveBreadcrumbs.indexWhere(
            (b) => b.id == parentId,
          );
          if (existingIdx >= 0) {
            _allDriveBreadcrumbs = _allDriveBreadcrumbs.sublist(
              0,
              existingIdx + 1,
            );
          } else {
            _allDriveBreadcrumbs = <({String? id, String name})>[
              ..._allDriveBreadcrumbs,
              (id: parentId, name: folderName ?? 'Folder'),
            ];
          }
        }
      }
      _allDriveNextPageToken = page.nextPageToken;
    } on GoogleDriveAuthException catch (e) {
      _allDriveScopeDenied = e.isReadOnlyDenied;
      _allDriveError = e.isCanceled ? null : e.message;
    } catch (e) {
      _allDriveError = e.toString();
    } finally {
      _allDriveLoading = false;
      notifyListeners();
    }
  }

  Future<void> navigateUpAllDrive() async {
    if (_allDriveBreadcrumbs.length <= 1) return;
    final parent = _allDriveBreadcrumbs[_allDriveBreadcrumbs.length - 2];
    await loadAllDriveFolder(parentId: parent.id, folderName: parent.name);
  }

  // ---------------------------------------------------------------------------
  // Google Account Sign-In, Switch, Quota & Sync
  // ---------------------------------------------------------------------------

  Future<void> _applyProfileToBootFlags(DriveAccountProfile profile) async {
    _bootFlags = _bootFlags.copyWith(
      googleEmail: profile.email ?? _bootFlags.googleEmail,
      googleDisplayName: profile.displayName ?? _bootFlags.googleDisplayName,
      googlePhotoUrl: profile.photoUrl ?? _bootFlags.googlePhotoUrl,
      driveQuotaUsedBytes:
          profile.quota?.usageBytes ?? _bootFlags.driveQuotaUsedBytes,
      driveQuotaLimitBytes:
          profile.quota?.limitBytes ?? _bootFlags.driveQuotaLimitBytes,
    );
    await _storage.saveBootFlags(_bootFlags);
  }

  Future<String?> connectGoogleDrive() async {
    _isBusy = true;
    _lastDriveError = null;
    notifyListeners();
    try {
      final profile = await _drive.signInInteractive();
      await _applyProfileToBootFlags(profile);
      notifyListeners();
      // Immediately fetch encrypted passwords + LockDX Vault metadata from Drive.
      final syncRes = await syncNow(force: true);
      if (!syncRes.success && !syncRes.skipped) {
        _lastDriveError = syncRes.message;
      }
      return null;
    } on GoogleDriveAuthException catch (e) {
      if (e.isCanceled) return null;
      final sha1 = await _security.getSigningSha1();
      final msg = sha1.isNotEmpty && !e.message.contains(sha1)
          ? '${e.message}\n\nPackage: com.ajaydx.lockdx\nAPK SHA-1: $sha1'
          : e.message;
      _lastDriveError = msg;
      return msg;
    } catch (e) {
      final msg = e.toString();
      _lastDriveError = msg;
      return msg;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<String?> switchGoogleAccount() async {
    _isBusy = true;
    _lastDriveError = null;
    _allDriveItems = <DriveBrowserItem>[];
    _allDriveNextPageToken = null;
    _allDriveError = null;
    _allDriveScopeDenied = false;
    notifyListeners();
    try {
      final profile = await _drive.switchAccount();
      _bootFlags = _bootFlags.copyWith(
        googleEmail: profile.email,
        googleDisplayName: profile.displayName,
        googlePhotoUrl: profile.photoUrl,
        driveQuotaUsedBytes: profile.quota?.usageBytes,
        driveQuotaLimitBytes: profile.quota?.limitBytes,
        lastSyncedAtMs: null,
        rootDriveFolderId: null,
      );
      await _storage.saveBootFlags(_bootFlags);
      notifyListeners();
      await syncNow(force: true);
      return null;
    } on GoogleDriveAuthException catch (e) {
      if (e.isCanceled) return null;
      _lastDriveError = e.message;
      return e.message;
    } catch (e) {
      _lastDriveError = e.toString();
      return e.toString();
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<void> refreshAccountQuota() async {
    if (!isDriveConnected) return;
    try {
      if (!_drive.isSignedIn) {
        final silent = await _drive.restoreSessionSilently();
        if (silent == null) return;
      }
      final profile = await _drive.fetchAccountProfileAndQuota();
      await _applyProfileToBootFlags(profile);
      _lastDriveError = null;
      notifyListeners();
    } catch (e) {
      _lastDriveError = e.toString();
      notifyListeners();
    }
  }

  Future<void> signOutGoogleDrive() async {
    _debouncer.cancel();
    await _drive.signOut();
    _lastDriveError = null;
    _allDriveItems = <DriveBrowserItem>[];
    _allDriveNextPageToken = null;
    _allDriveError = null;
    _allDriveScopeDenied = false;
    _bootFlags = _bootFlags.copyWith(
      googleEmail: null,
      googleDisplayName: null,
      googlePhotoUrl: null,
      driveQuotaUsedBytes: null,
      driveQuotaLimitBytes: null,
    );
    await _storage.saveBootFlags(_bootFlags);
    notifyListeners();
  }

  Future<void> _maybeSyncAfterUnlock() async {
    if (!isDriveConnected) return;
    if (!SyncPolicy.shouldRunUnlockSync(
      lastSyncedAt: _bootFlags.lastSyncedAt,
      now: DateTime.now().toUtc(),
    )) {
      return;
    }
    await _drive.restoreSessionSilently();
    if (!_drive.isSignedIn) return;
    await syncNow(force: false);
  }

  Future<SyncOperationResult> syncNow({
    bool force = true,
    bool reasonEdit = false,
  }) async {
    if (_isSyncing) {
      return SyncOperationResult(
        success: false,
        skipped: true,
        message: strings.syncing,
      );
    }
    if (!force && !reasonEdit) {
      if (!SyncPolicy.shouldRunUnlockSync(
        lastSyncedAt: _bootFlags.lastSyncedAt,
        now: DateTime.now().toUtc(),
      )) {
        return SyncOperationResult(
          success: true,
          skipped: true,
          message: strings.syncSkippedRecent,
        );
      }
    }

    final dek = _dek;
    var manifest = _manifest;
    if (dek == null || manifest == null) {
      return const SyncOperationResult(
        success: false,
        message: 'Vault is locked.',
      );
    }

    _isSyncing = true;
    _lastDriveError = null;
    notifyListeners();
    try {
      if (!_drive.isSignedIn) {
        final silent = await _drive.restoreSessionSilently();
        if (silent == null && force) {
          final profile = await _drive.signInInteractive();
          await _applyProfileToBootFlags(profile);
        } else if (silent == null) {
          return const SyncOperationResult(
            success: false,
            skipped: true,
            message: 'Sign in to Google Drive to sync.',
          );
        }
      }

      // Refresh profile & storageQuota cleanly.
      try {
        final profile = await _drive.fetchAccountProfileAndQuota();
        await _applyProfileToBootFlags(profile);
      } catch (_) {}

      // 1. Fetch & merge remote encrypted passwords from drive.appdata (updatedAt-wins).
      final remoteManifestJson = await _drive.readAppDataText(
        GoogleDriveService.appDataManifestName,
      );
      String? remoteUploadedHash;
      if (remoteManifestJson != null && remoteManifestJson.trim().isNotEmpty) {
        final remoteManifest = VaultManifest.fromJson(
          jsonDecode(remoteManifestJson) as Map<String, dynamic>,
        );
        remoteUploadedHash = remoteManifest.lastPayloadHash;
      }

      final remotePasswordsEnv = await _drive.readAppDataText(
        GoogleDriveService.appDataPasswordsName,
      );
      if (remotePasswordsEnv != null &&
          remotePasswordsEnv.trim().isNotEmpty &&
          !reasonEdit) {
        try {
          final decryptedRemote = await _crypto.decryptJsonMap(
            remotePasswordsEnv,
            dek,
          );
          final remotePayload = EncryptedVaultPayload.fromJson(decryptedRemote);
          _passwords = _mergePasswordsByUpdatedAt(
            _passwords,
            remotePayload.passwords,
          );
          _passwordFolders = _mergeFoldersByUpdatedAt(
            _passwordFolders,
            remotePayload.passwordFolders,
          );
        } catch (_) {
          // Different key or corrupted remote file; avoid overwriting silently.
        }
      }

      // 2. Upload encrypted passwords ONLY if hash actually changed.
      final payload = EncryptedVaultPayload(
        passwords: _passwords,
        passwordFolders: _passwordFolders,
        updatedAt: DateTime.now().toUtc(),
      );
      final newHash = _crypto.sha256HexString(payload.toJsonString());
      if (SyncPolicy.hasPayloadChanged(
        newHash: newHash,
        lastUploadedHash: remoteUploadedHash,
      )) {
        final env = await _crypto.encryptJsonMap(payload.toJson(), dek);
        await _storage.saveEncryptedPasswordsEnvelope(env);
        await _drive.writeAppDataText(
          GoogleDriveService.appDataPasswordsName,
          env,
        );
      }

      // 3. Refresh visible `LockDX Vault` metadata only (no heavy auto-downloads).
      final tree = await _drive.fetchVaultMetadataTree(
        cachedRootId:
            manifest.rootDriveFolderId ?? _bootFlags.rootDriveFolderId,
        cachedDefaultIds: manifest.defaultDriveFolders,
      );
      _rootDriveWebViewLink = tree.rootWebViewLink;
      _vaultFolders = _mergeVaultFoldersWithDrive(_vaultFolders, tree.folders);
      _mediaItems = _mergeMediaWithDrive(_mediaItems, tree.files);
      await _persistMediaIndexLocally();

      // 4. Auto-upload small eligible Documents (<= 5 MB).
      final autoDocs = _mediaItems
          .where(
            (i) =>
                !i.isDeleted &&
                i.isAutoSyncEligible &&
                i.hasLocalCopy &&
                (i.syncStatus == SyncStatus.pendingUpload ||
                    i.syncStatus == SyncStatus.localOnly),
          )
          .toList();
      for (final doc in autoDocs) {
        await uploadVaultItem(doc, isAutoSync: true);
      }

      // 5. Save updated manifest locally & in hidden appDataFolder.
      manifest = manifest.copyWith(
        rootDriveFolderId: tree.rootFolderId,
        defaultDriveFolders: tree.defaultFolderIds,
        lastPayloadHash: newHash,
        updatedAt: DateTime.now().toUtc(),
      );
      _manifest = manifest;
      await _storage.saveManifest(manifest);
      await _drive.writeAppDataText(
        GoogleDriveService.appDataManifestName,
        jsonEncode(manifest.toJson()),
      );

      final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      _bootFlags = _bootFlags.copyWith(
        googleEmail: _drive.currentEmail ?? _bootFlags.googleEmail,
        googleDisplayName:
            _drive.currentDisplayName ?? _bootFlags.googleDisplayName,
        googlePhotoUrl: _drive.currentPhotoUrl ?? _bootFlags.googlePhotoUrl,
        driveQuotaUsedBytes:
            _drive.lastQuota?.usageBytes ?? _bootFlags.driveQuotaUsedBytes,
        driveQuotaLimitBytes:
            _drive.lastQuota?.limitBytes ?? _bootFlags.driveQuotaLimitBytes,
        lastSyncedAtMs: nowMs,
        rootDriveFolderId: tree.rootFolderId,
      );
      await _storage.saveBootFlags(_bootFlags);
      _lastDriveError = null;
      return SyncOperationResult(success: true, message: strings.syncSuccess);
    } on GoogleDriveAuthException catch (e) {
      if (e.isCanceled) {
        return SyncOperationResult(
          success: false,
          skipped: true,
          message: e.message,
        );
      }
      _lastDriveError = e.message;
      return SyncOperationResult(success: false, message: e.message);
    } catch (e) {
      _lastDriveError = e.toString();
      return SyncOperationResult(success: false, message: e.toString());
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  List<PasswordEntry> _mergePasswordsByUpdatedAt(
    List<PasswordEntry> local,
    List<PasswordEntry> remote,
  ) {
    final map = <String, PasswordEntry>{for (final e in local) e.id: e};
    for (final r in remote) {
      final existing = map[r.id];
      if (existing == null || r.updatedAt.isAfter(existing.updatedAt)) {
        map[r.id] = r;
      }
    }
    return map.values.toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  List<VaultFolder> _mergeFoldersByUpdatedAt(
    List<VaultFolder> local,
    List<VaultFolder> remote,
  ) {
    final map = <String, VaultFolder>{for (final f in local) f.id: f};
    for (final r in remote) {
      final existing = map[r.id];
      if (existing == null || r.updatedAt.isAfter(existing.updatedAt)) {
        map[r.id] = r;
      }
    }
    return map.values.toList();
  }

  List<VaultFolder> _mergeVaultFoldersWithDrive(
    List<VaultFolder> local,
    List<VaultFolder> remote,
  ) {
    final byDriveId = <String, VaultFolder>{
      for (final f in local)
        if (f.driveFolderId != null) f.driveFolderId!: f,
    };
    final result = <VaultFolder>[
      for (final f in local)
        if (f.driveFolderId == null) f,
    ];
    for (final rf in remote) {
      final lf = rf.driveFolderId == null
          ? null
          : byDriveId.remove(rf.driveFolderId);
      if (lf == null) {
        result.add(rf);
      } else {
        result.add(
          rf.updatedAt.isAfter(lf.updatedAt) ? rf.copyWith(id: lf.id) : lf,
        );
      }
    }
    for (final remaining in byDriveId.values) {
      result.add(remaining.copyWith(driveFolderId: null));
    }
    return result;
  }

  List<VaultMediaItem> _mergeMediaWithDrive(
    List<VaultMediaItem> local,
    List<VaultMediaItem> remote,
  ) {
    final byDriveId = <String, VaultMediaItem>{
      for (final m in local)
        if (m.driveFileId != null) m.driveFileId!: m,
    };
    final result = <VaultMediaItem>[
      for (final m in local)
        if (m.driveFileId == null) m,
    ];

    for (final rm in remote) {
      final lm = rm.driveFileId == null
          ? null
          : byDriveId.remove(rm.driveFileId);
      if (lm == null) {
        result.add(rm);
      } else {
        result.add(
          lm.copyWith(
            name: rm.updatedAt.isAfter(lm.updatedAt) ? rm.name : lm.name,
            webViewLink: rm.webViewLink ?? lm.webViewLink,
            sizeBytes: rm.sizeBytes > 0 ? rm.sizeBytes : lm.sizeBytes,
            syncStatus: lm.hasLocalCopy
                ? SyncStatus.synced
                : SyncStatus.cloudOnly,
            updatedAt: rm.updatedAt.isAfter(lm.updatedAt)
                ? rm.updatedAt
                : lm.updatedAt,
          ),
        );
      }
    }

    for (final orphan in byDriveId.values) {
      if (orphan.hasLocalCopy) {
        result.add(
          orphan.copyWith(driveFileId: null, syncStatus: SyncStatus.localOnly),
        );
      }
    }
    result.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return result;
  }

  // ---------------------------------------------------------------------------
  // Settings: Theme, Language, Security, Change Master Password, Wipe
  // ---------------------------------------------------------------------------

  Future<void> setThemeMode(AppThemeModePref mode) async {
    _bootFlags = _bootFlags.copyWith(themeMode: mode);
    notifyListeners();
    await _storage.saveBootFlags(_bootFlags);
  }

  Future<void> toggleLightDarkTheme(Brightness currentBrightness) async {
    final next = currentBrightness == Brightness.dark
        ? AppThemeModePref.light
        : AppThemeModePref.dark;
    await setThemeMode(next);
  }

  Future<void> setLanguage(AppLanguage lang) async {
    _bootFlags = _bootFlags.copyWith(language: lang);
    notifyListeners();
    await _storage.saveBootFlags(_bootFlags);
  }

  Future<void> setAutoLockSeconds(int seconds) async {
    _bootFlags = _bootFlags.copyWith(autoLockSeconds: seconds);
    notifyListeners();
    await _storage.saveBootFlags(_bootFlags);
  }

  Future<void> setScreenshotBlock(bool enabled) async {
    _bootFlags = _bootFlags.copyWith(screenshotBlockEnabled: enabled);
    notifyListeners();
    await _security.setFlagSecure(enabled);
    await _storage.saveBootFlags(_bootFlags);
  }

  Future<void> setWifiOnlyMediaUploads(bool enabled) async {
    _bootFlags = _bootFlags.copyWith(wifiOnlyMediaUploads: enabled);
    notifyListeners();
    await _storage.saveBootFlags(_bootFlags);
  }

  Future<void> setAppLockEnabled(bool enabled) async {
    if (!enabled && _dek != null) {
      await _security.saveSessionDek(_crypto.encodeKeyBase64(_dek!));
    } else if (enabled) {
      await _security.wipeSessionDek();
    }
    _bootFlags = _bootFlags.copyWith(appLockEnabled: enabled);
    notifyListeners();
    await _storage.saveBootFlags(_bootFlags);
  }

  Future<String?> changeMasterPassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final manifest = _manifest ?? await _storage.loadManifest();
    if (manifest == null) return strings.wrongMasterPassword;
    try {
      final currentDek = await _crypto.unlockWithMasterPassword(
        masterPassword: currentPassword,
        saltBase64: manifest.saltBase64,
        iterations: manifest.pbkdf2Iterations,
        wrappedDek: manifest.wrappedDek,
        verificationToken: manifest.verificationToken,
      );
      try {
        final bundle = await _crypto.rewrapDek(
          newMasterPassword: newPassword,
          currentDek: currentDek,
          verificationToken: manifest.verificationToken,
        );
        final updatedManifest = manifest.copyWith(
          saltBase64: bundle.saltBase64,
          pbkdf2Iterations: bundle.pbkdf2Iterations,
          wrappedDek: bundle.wrappedDek,
          updatedAt: DateTime.now().toUtc(),
        );
        await _storage.saveManifest(updatedManifest);
        _manifest = updatedManifest;
        _crypto.wipeKey(bundle.dek);

        if (isDriveConnected && _drive.isSignedIn) {
          unawaited(
            _drive.writeAppDataText(
              GoogleDriveService.appDataManifestName,
              jsonEncode(updatedManifest.toJson()),
            ),
          );
        }
        return null;
      } finally {
        _crypto.wipeKey(currentDek);
      }
    } on InvalidMasterPasswordException {
      return strings.wrongMasterPassword;
    } catch (e) {
      return e.toString();
    }
  }

  Future<void> copySensitive(String value) async {
    await _security.copyToClipboard(value);
  }

  // ---------------------------------------------------------------------------
  // Preview Cache (lockdx_cache/, 200 MB LRU), MediaStore Downloads & authuser URL
  // ---------------------------------------------------------------------------

  Future<int> getPreviewCacheSizeBytes() => _previewCache.getCacheSizeBytes();

  Future<void> clearPreviewCache() async {
    await _previewCache.clearCache();
    notifyListeners();
  }

  void cancelDriveTransfer(String transferKey) {
    _canceledTransfers.add(transferKey);
    _transferProgress.remove(transferKey);
    _transferIsUpload.remove(transferKey);
    notifyListeners();
  }

  String buildDriveAuthUserUrl({
    String? webViewLink,
    String? fileId,
    bool isFolder = false,
  }) {
    return PreviewCacheService.buildDriveAuthUserUrl(
      webViewLink: webViewLink,
      fileId: fileId,
      isFolder: isFolder,
      userEmail: googleEmail,
    );
  }

  /// Ensures a Drive file (or Google Workspace Doc/Sheet/Slide exported as PDF)
  /// is present in `lockdx_cache/`, returning the local `File` and effective name/mime.
  Future<
    ({
      File? file,
      String fileName,
      String mimeType,
      String? error,
      bool canceled,
    })
  >
  prepareDrivePreviewFile({
    required String transferKey,
    required String driveFileId,
    required String originalName,
    required String originalMimeType,
    bool useReadOnlyToken = false,
    int expectedBytes = 0,
  }) async {
    final effectiveName = PreviewCacheService.resolveDisplayFileName(
      name: originalName,
      mimeType: originalMimeType,
    );
    final effectiveMime = PreviewCacheService.resolveEffectiveMimeType(
      name: originalName,
      mimeType: originalMimeType,
    );

    final cached = await _previewCache.findValidCachedFile(
      cacheKey: driveFileId,
      fileName: effectiveName,
    );
    if (cached != null) {
      return (
        file: cached,
        fileName: effectiveName,
        mimeType: effectiveMime,
        error: null,
        canceled: false,
      );
    }

    _canceledTransfers.remove(transferKey);
    _transferProgress[transferKey] = 0.01;
    _transferIsUpload[transferKey] = false;
    notifyListeners();

    try {
      final dest = await _previewCache.cacheFileFor(
        cacheKey: driveFileId,
        fileName: effectiveName,
      );
      final downloaded = await _drive.downloadOrExportToFile(
        driveFileId: driveFileId,
        mimeType: originalMimeType,
        destinationFile: dest,
        useReadOnlyToken: useReadOnlyToken,
        expectedBytes: expectedBytes,
        isCanceled: () => _canceledTransfers.contains(transferKey),
        onProgress: (p) {
          if (_canceledTransfers.contains(transferKey)) return;
          _transferProgress[transferKey] = p;
          notifyListeners();
        },
      );
      unawaited(_previewCache.trimCacheLru());
      return (
        file: downloaded,
        fileName: effectiveName,
        mimeType: effectiveMime,
        error: null,
        canceled: false,
      );
    } on GoogleDriveAuthException catch (e) {
      return (
        file: null,
        fileName: effectiveName,
        mimeType: effectiveMime,
        error: e.isCanceled ? null : e.message,
        canceled: e.isCanceled,
      );
    } catch (e) {
      return (
        file: null,
        fileName: effectiveName,
        mimeType: effectiveMime,
        error: e.toString(),
        canceled: false,
      );
    } finally {
      _canceledTransfers.remove(transferKey);
      _transferProgress.remove(transferKey);
      _transferIsUpload.remove(transferKey);
      notifyListeners();
    }
  }

  /// Copies an already-local file into public Android `Downloads`.
  Future<
    ({
      bool success,
      String? displayName,
      String? path,
      String? uri,
      String? error,
    })
  >
  saveLocalFileToPublicDownloads({
    required String sourcePath,
    required String fileName,
    required String mimeType,
  }) async {
    final saved = await _security.saveFileToPublicDownloads(
      sourcePath: sourcePath,
      fileName: fileName,
      mimeType: mimeType,
    );
    if (saved == null) {
      return (
        success: false,
        displayName: null,
        path: null,
        uri: null,
        error: strings.downloadFailed,
      );
    }
    return (
      success: true,
      displayName: saved['displayName'] ?? fileName,
      path: saved['path'],
      uri: saved['uri'],
      error: null,
    );
  }

  /// Streams a Drive file via OAuth Bearer token into temp cache, then saves it
  /// directly into the public Android `Downloads` folder (`MediaStore.Downloads`).
  Future<
    ({
      bool success,
      String? displayName,
      String? localCachePath,
      String? path,
      String? uri,
      String? error,
      bool canceled,
    })
  >
  saveDriveFileToPublicDownloads({
    required String transferKey,
    required String driveFileId,
    required String originalName,
    required String originalMimeType,
    String? existingLocalPath,
    bool useReadOnlyToken = false,
    int expectedBytes = 0,
  }) async {
    final effectiveName = PreviewCacheService.resolveDisplayFileName(
      name: originalName,
      mimeType: originalMimeType,
    );
    final effectiveMime = PreviewCacheService.resolveEffectiveMimeType(
      name: originalName,
      mimeType: originalMimeType,
    );

    String? sourcePath;
    if (existingLocalPath != null &&
        existingLocalPath.isNotEmpty &&
        await File(existingLocalPath).exists()) {
      sourcePath = existingLocalPath;
    } else {
      final prep = await prepareDrivePreviewFile(
        transferKey: transferKey,
        driveFileId: driveFileId,
        originalName: originalName,
        originalMimeType: originalMimeType,
        useReadOnlyToken: useReadOnlyToken,
        expectedBytes: expectedBytes,
      );
      if (prep.canceled) {
        return (
          success: false,
          displayName: null,
          localCachePath: null,
          path: null,
          uri: null,
          error: null,
          canceled: true,
        );
      }
      if (prep.file == null) {
        return (
          success: false,
          displayName: null,
          localCachePath: null,
          path: null,
          uri: null,
          error: prep.error ?? strings.downloadFailed,
          canceled: false,
        );
      }
      sourcePath = prep.file!.path;
    }

    final saved = await saveLocalFileToPublicDownloads(
      sourcePath: sourcePath,
      fileName: effectiveName,
      mimeType: effectiveMime,
    );
    return (
      success: saved.success,
      displayName: saved.displayName,
      localCachePath: sourcePath,
      path: saved.path,
      uri: saved.uri,
      error: saved.error,
      canceled: false,
    );
  }

  @override
  void dispose() {
    _debouncer.cancel();
    _security.dispose();
    _crypto.wipeKey(_dek);
    _dek = null;
    super.dispose();
  }
}

extension _IterableFirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
