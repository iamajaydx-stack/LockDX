import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../i18n/app_strings.dart';
import '../models/vault_models.dart';
import '../services/backup_file_service.dart';
import '../services/crypto_service.dart';
import '../services/face_auth_service.dart';
import '../services/google_drive_service.dart';
import '../services/password_generator_service.dart';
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
    FaceAuthService? faceAuthService,
    GoogleDriveService? driveService,
    PasswordGeneratorService? generatorService,
    Connectivity? connectivity,
  }) : _bootFlags = initialBootFlags,
       _storage = storageService ?? VaultStorageService(),
       _crypto = cryptoService ?? CryptoService(),
       _security = securityService ?? SecurityService(),
       _drive = driveService ?? GoogleDriveService(),
       _generator = generatorService ?? PasswordGeneratorService(),
       _connectivity = connectivity ?? Connectivity() {
    _faceAuth = faceAuthService ?? FaceAuthService(securityService: _security);
    _gate = _bootFlags.isVaultSetup
        ? AppAuthGate.locked
        : AppAuthGate.needsSetup;
  }

  static const Uuid _uuid = Uuid();

  final VaultStorageService _storage;
  final CryptoService _crypto;
  final SecurityService _security;
  late final FaceAuthService _faceAuth;
  final GoogleDriveService _drive;
  final PasswordGeneratorService _generator;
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
  String? _pendingRestoreEmail;
  String? _pendingRestoreManifestJson;
  String? _pendingRestorePasswordsJson;
  String? _rootDriveWebViewLink;
  DateTime? _backgroundedAt;

  // Cross-tab handoff from Generator -> Add Password
  String? _generatedPasswordForForm;

  // Getters
  BootFlags get bootFlags => _bootFlags;
  AppStrings get strings => AppStrings(_bootFlags.language);
  AppAuthGate get gate => _gate;
  bool get isUnlocked => _gate == AppAuthGate.unlocked && _dek != null;
  bool get isBusy => _isBusy;
  bool get isSyncing => _isSyncing;
  String? get statusMessage => _statusMessage;
  String? get googleEmail => _drive.currentEmail ?? _bootFlags.googleEmail;
  bool get isDriveConnected =>
      _drive.isSignedIn || (_bootFlags.googleEmail?.isNotEmpty ?? false);
  bool get hasPendingRestore => _pendingRestoreManifestJson != null;
  String? get pendingRestoreEmail => _pendingRestoreEmail;
  String? get rootDriveFolderId =>
      _manifest?.rootDriveFolderId ?? _bootFlags.rootDriveFolderId;
  String? get rootDriveWebViewLink =>
      _rootDriveWebViewLink ??
      (rootDriveFolderId != null
          ? 'https://drive.google.com/drive/folders/$rootDriveFolderId'
          : null);
  PasswordGeneratorService get generator => _generator;
  CryptoService get crypto => _crypto;
  SecurityService get security => _security;
  FaceAuthService get faceAuth => _faceAuth;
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
  final Map<String, double> _transferProgress = <String, double>{};
  final Map<String, bool> _transferIsUpload = <String, bool>{};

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

  String? consumeGeneratedPassword() {
    final val = _generatedPasswordForForm;
    _generatedPasswordForForm = null;
    return val;
  }

  void setGeneratedPasswordForForm(String password) {
    _generatedPasswordForForm = password;
    notifyListeners();
  }

  void clearStatusMessage() {
    if (_statusMessage == null) return;
    _statusMessage = null;
    notifyListeners();
  }

  /// Runs strictly AFTER the first frame renders.
  /// Handles App-Lock-OFF auto-unlock via Keystore session key without blocking cold start.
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
  // Setup, Unlock, Face Lock, Restore
  // ---------------------------------------------------------------------------

  Future<String?> createNewVault({
    required String masterPassword,
    required bool tryEnableFaceLock,
  }) async {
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
      final payloadJson = payload.toJsonString();
      final hash = _crypto.sha256HexString(payloadJson);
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

      var faceEnabled = false;
      if (tryEnableFaceLock) {
        final caps = await _faceAuth.inspectCapabilities();
        if (caps.supportsAppFacePrompt) {
          await _security.saveFaceDek(_crypto.encodeKeyBase64(bundle.dek));
          faceEnabled = true;
        }
      }

      _bootFlags = _bootFlags.copyWith(
        isVaultSetup: true,
        appLockEnabled: true,
        faceLockEnabled: faceEnabled,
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
        return strings.noBackupFound;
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

  Future<FaceAuthResult> unlockWithFace() async {
    if (!_bootFlags.faceLockEnabled) {
      return const FaceAuthResult(status: FaceAuthStatus.unavailable);
    }
    final result = await _faceAuth.authenticateFace(
      localizedReason: strings.faceLockPromptReason,
      promptHint: strings.faceLockHint,
      cancelLabel: strings.cancel,
    );
    if (!result.isSuccess) return result;

    final encoded = await _security.readFaceDek();
    final manifest = _manifest ?? await _storage.loadManifest();
    if (encoded == null || encoded.isEmpty || manifest == null) {
      return const FaceAuthResult(status: FaceAuthStatus.unavailable);
    }
    final candidate = _crypto.decodeKeyBase64(encoded);
    final valid = await _crypto.verifyDek(
      candidate,
      manifest.verificationToken,
    );
    if (!valid) {
      _crypto.wipeKey(candidate);
      await _security.wipeFaceDek();
      _bootFlags = _bootFlags.copyWith(faceLockEnabled: false);
      await _storage.saveBootFlags(_bootFlags);
      notifyListeners();
      return const FaceAuthResult(status: FaceAuthStatus.failed);
    }

    _manifest = manifest;
    _dek = candidate;
    await _loadUnlockedLocalData();
    _gate = AppAuthGate.unlocked;
    notifyListeners();
    unawaited(_maybeSyncAfterUnlock());
    return result;
  }

  String messageForFaceAuthResult(FaceAuthResult result) {
    switch (result.status) {
      case FaceAuthStatus.success:
        return '';
      case FaceAuthStatus.canceled:
        return strings.faceLockCanceled;
      case FaceAuthStatus.unavailable:
        return strings.faceLockUnavailable;
      case FaceAuthStatus.notEnrolled:
        return strings.faceLockNotEnrolled;
      case FaceAuthStatus.lockedOut:
        return strings.faceLockLockedOut;
      case FaceAuthStatus.osRestricted:
        return strings.faceLockOsRestricted;
      case FaceAuthStatus.failed:
        return strings.faceLockFailed;
    }
  }

  /// Step 1 of Restore: sign in to Google and download encrypted manifest + payload.
  Future<String?> fetchBackupForRestore() async {
    _isBusy = true;
    notifyListeners();
    try {
      final email = await _drive.signInInteractive();
      final manifestJson = await _drive.readAppDataText(
        GoogleDriveService.appDataManifestName,
        allowInteractiveAuth: true,
      );
      if (manifestJson == null || manifestJson.trim().isEmpty) {
        return strings.noBackupFound;
      }
      final passwordsJson = await _drive.readAppDataText(
        GoogleDriveService.appDataPasswordsName,
        allowInteractiveAuth: true,
      );
      _pendingRestoreEmail = email;
      _pendingRestoreManifestJson = manifestJson;
      _pendingRestorePasswordsJson = passwordsJson;
      return null;
    } on GoogleDriveAuthException catch (e) {
      return e.isCanceled ? null : e.message;
    } catch (e) {
      return e.toString();
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Step 2 of Restore: verify Master Password, decrypt passwords + folders, and
  /// fetch visible `LockDX Vault` metadata only (NEVER auto-download media!).
  Future<String?> completeRestoreWithPassword(String masterPassword) async {
    final rawManifest = _pendingRestoreManifestJson;
    if (rawManifest == null) return strings.noBackupFound;

    _isBusy = true;
    notifyListeners();
    try {
      final decodedManifest = jsonDecode(rawManifest) as Map<String, dynamic>;
      final manifest = VaultManifest.fromJson(decodedManifest);

      final dek = await _crypto.unlockWithMasterPassword(
        masterPassword: masterPassword,
        saltBase64: manifest.saltBase64,
        iterations: manifest.pbkdf2Iterations,
        wrappedDek: manifest.wrappedDek,
        verificationToken: manifest.verificationToken,
      );

      var restoredPasswords = <PasswordEntry>[];
      var restoredPasswordFolders = <VaultFolder>[];
      final rawPasswords = _pendingRestorePasswordsJson;
      if (rawPasswords != null && rawPasswords.trim().isNotEmpty) {
        final decryptedMap = await _crypto.decryptJsonMap(rawPasswords, dek);
        final payload = EncryptedVaultPayload.fromJson(decryptedMap);
        restoredPasswords = payload.passwords;
        restoredPasswordFolders = payload.passwordFolders;
        await _storage.saveEncryptedPasswordsEnvelope(rawPasswords);
      } else {
        final emptyPayload = EncryptedVaultPayload(
          passwords: const <PasswordEntry>[],
          passwordFolders: const <VaultFolder>[],
          updatedAt: DateTime.now().toUtc(),
        );
        final env = await _crypto.encryptJsonMap(emptyPayload.toJson(), dek);
        await _storage.saveEncryptedPasswordsEnvelope(env);
      }

      // Fetch visible Vault metadata ONLY (zero auto-downloads!).
      var restoredMedia = <VaultMediaItem>[];
      var restoredVaultFolders = <VaultFolder>[];
      var updatedManifest = manifest;
      try {
        final tree = await _drive.fetchVaultMetadataTree(
          cachedRootId: manifest.rootDriveFolderId,
          cachedDefaultIds: manifest.defaultDriveFolders,
        );
        _rootDriveWebViewLink = tree.rootWebViewLink;
        restoredMedia = tree.files;
        restoredVaultFolders = tree.folders;
        updatedManifest = manifest.copyWith(
          rootDriveFolderId: tree.rootFolderId,
          defaultDriveFolders: tree.defaultFolderIds,
        );
      } catch (_) {
        // Password restore already succeeded even if visible Drive tree fetch had a hiccup.
      }

      await _storage.saveManifest(updatedManifest);
      await _storage.saveMediaIndex(
        items: restoredMedia,
        vaultFolders: restoredVaultFolders,
      );

      _manifest = updatedManifest;
      _dek = dek;
      _passwords = restoredPasswords;
      _passwordFolders = restoredPasswordFolders;
      _mediaItems = restoredMedia;
      _vaultFolders = restoredVaultFolders;

      _pendingRestoreManifestJson = null;
      _pendingRestorePasswordsJson = null;

      _bootFlags = _bootFlags.copyWith(
        isVaultSetup: true,
        googleEmail: _pendingRestoreEmail ?? _drive.currentEmail,
        lastSyncedAtMs: DateTime.now().toUtc().millisecondsSinceEpoch,
        rootDriveFolderId: updatedManifest.rootDriveFolderId,
      );
      _pendingRestoreEmail = null;
      await _storage.saveBootFlags(_bootFlags);
      _gate = AppAuthGate.unlocked;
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

  void cancelPendingRestore() {
    _pendingRestoreEmail = null;
    _pendingRestoreManifestJson = null;
    _pendingRestorePasswordsJson = null;
    notifyListeners();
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
    final payloadJson = payload.toJsonString();
    final hash = _crypto.sha256HexString(payloadJson);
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

  Future<void> importPasswordEntries(List<PasswordEntry> entries) async {
    if (entries.isEmpty) return;
    _passwords = <PasswordEntry>[...entries, ..._passwords];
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
      } catch (_) {
        // Folder will be created on next Drive sync.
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
        } catch (_) {}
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
        } catch (_) {}
      }
      if (folder.driveFolderId != null) {
        try {
          await _drive.trashDriveItem(folder.driveFolderId!, trashed: true);
        } catch (_) {}
      }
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

    // Auto-sync ONLY small Documents (<= 5 MB). Photos/Videos/large docs stay manual!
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
      } catch (_) {}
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
      } catch (_) {}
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
        final email = await _drive.signInInteractive();
        _bootFlags = _bootFlags.copyWith(googleEmail: email);
        await _storage.saveBootFlags(_bootFlags);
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
      await _persistMediaIndexLocally();
      notifyListeners();
      return SyncOperationResult(success: true, message: strings.synced);
    } catch (e) {
      _transferProgress.remove(item.id);
      _transferIsUpload.remove(item.id);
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
        final email = await _drive.signInInteractive();
        _bootFlags = _bootFlags.copyWith(googleEmail: email);
        await _storage.saveBootFlags(_bootFlags);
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
      } catch (_) {}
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
      } catch (_) {}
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
      } catch (_) {}
    }
  }

  // ---------------------------------------------------------------------------
  // Google Sign-In & Sync (Low Battery / Low Data Rules)
  // ---------------------------------------------------------------------------

  Future<String?> connectGoogleDrive() async {
    _isBusy = true;
    notifyListeners();
    try {
      final email = await _drive.signInInteractive();
      _bootFlags = _bootFlags.copyWith(googleEmail: email);
      await _storage.saveBootFlags(_bootFlags);
      await syncNow(force: true);
      return null;
    } on GoogleDriveAuthException catch (e) {
      if (e.isCanceled) return null;
      final sha1 = await _security.getSigningSha1();
      if (sha1.isNotEmpty && !e.message.contains(sha1)) {
        return '${e.message}\n\nPackage: com.ajaydx.lockdx\nAPK SHA-1: $sha1';
      }
      return e.message;
    } catch (e) {
      return e.toString();
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<void> signOutGoogleDrive() async {
    _debouncer.cancel();
    await _drive.signOut();
    await _security.wipeFaceDek();
    _bootFlags = _bootFlags.copyWith(googleEmail: null, faceLockEnabled: false);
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
    notifyListeners();
    try {
      if (!_drive.isSignedIn) {
        final silent = await _drive.restoreSessionSilently();
        if (silent == null && force) {
          final email = await _drive.signInInteractive();
          _bootFlags = _bootFlags.copyWith(googleEmail: email);
          await _storage.saveBootFlags(_bootFlags);
        } else if (silent == null) {
          return const SyncOperationResult(
            success: false,
            skipped: true,
            message: 'Sign in to Google Drive to sync.',
          );
        }
      }

      // 1. Merge remote encrypted passwords if present (updatedAt-wins, never wipes!).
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

      // 2. Upload encrypted passwords ONLY if hash actually changed (saves data!).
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

      // 3. Refresh visible `LockDX Vault` metadata only (NEVER auto-download media!).
      final tree = await _drive.fetchVaultMetadataTree(
        cachedRootId:
            manifest.rootDriveFolderId ?? _bootFlags.rootDriveFolderId,
        cachedDefaultIds: manifest.defaultDriveFolders,
      );
      _rootDriveWebViewLink = tree.rootWebViewLink;
      _vaultFolders = _mergeVaultFoldersWithDrive(_vaultFolders, tree.folders);
      _mediaItems = _mergeMediaWithDrive(_mediaItems, tree.files);
      await _persistMediaIndexLocally();

      // 4. Upload eligible small Documents (<= 5 MB) automatically.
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
        lastSyncedAtMs: nowMs,
        rootDriveFolderId: tree.rootFolderId,
      );
      await _storage.saveBootFlags(_bootFlags);
      return SyncOperationResult(success: true, message: strings.syncSuccess);
    } on GoogleDriveAuthException catch (e) {
      return SyncOperationResult(success: false, message: e.message);
    } catch (e) {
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
    // Keep any remaining local folders that were deleted externally? Wait: drop stale if not found?
    // Safe choice: keep them without driveFolderId so user never silently loses organization.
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

    // Items deleted externally on Drive: keep local copy safely marked localOnly.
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

  Future<void> setClipboardClearSeconds(int seconds) async {
    _bootFlags = _bootFlags.copyWith(clipboardClearSeconds: seconds);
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

  Future<void> setFaceAutoPrompt(bool enabled) async {
    _bootFlags = _bootFlags.copyWith(faceAutoPrompt: enabled);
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

  /// Enables Face Lock after verifying the Master Password and storing the DEK
  /// inside Android Keystore-backed `flutter_secure_storage`.
  Future<String?> enableFaceLockWithMasterPassword(
    String masterPassword,
  ) async {
    final manifest = _manifest ?? await _storage.loadManifest();
    if (manifest == null) return strings.wrongMasterPassword;
    try {
      final verifiedDek = await _crypto.unlockWithMasterPassword(
        masterPassword: masterPassword,
        saltBase64: manifest.saltBase64,
        iterations: manifest.pbkdf2Iterations,
        wrappedDek: manifest.wrappedDek,
        verificationToken: manifest.verificationToken,
      );
      try {
        await _security.saveFaceDek(_crypto.encodeKeyBase64(verifiedDek));
      } finally {
        _crypto.wipeKey(verifiedDek);
      }
      _bootFlags = _bootFlags.copyWith(faceLockEnabled: true);
      await _storage.saveBootFlags(_bootFlags);
      notifyListeners();
      return null;
    } on InvalidMasterPasswordException {
      return strings.wrongMasterPassword;
    } catch (e) {
      return e.toString();
    }
  }

  Future<void> disableFaceLock() async {
    await _security.wipeFaceDek();
    _bootFlags = _bootFlags.copyWith(faceLockEnabled: false);
    await _storage.saveBootFlags(_bootFlags);
    notifyListeners();
  }

  /// Instant Master Password change: verifies current password, derives new KEK
  /// in an isolate, and re-wraps the existing DEK without re-encrypting Vault media!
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

  Future<void> copySensitive(String value, {bool sensitive = true}) async {
    await _security.copyToClipboard(
      value,
      clearAfterSeconds: _bootFlags.clipboardClearSeconds,
      sensitive: sensitive,
    );
  }

  // ---------------------------------------------------------------------------
  // Zero-Login Encrypted `.lockdx` Backup & Restore (Google Drive App / Files)
  // ---------------------------------------------------------------------------

  ParsedBackupFile? _pendingBackupFile;
  bool get hasPendingBackupFile => _pendingBackupFile != null;

  /// Creates one AES-256-GCM encrypted `.lockdx` backup file containing the
  /// wrapped DEK manifest, encrypted passwords/folders/notes/Recycle Bin, and
  /// encrypted Vault custom folder metadata.
  Future<File> exportEncryptedBackupFile() async {
    final dek = _dek;
    final manifest = _manifest ?? await _storage.loadManifest();
    if (dek == null || manifest == null) {
      throw StateError('Unlock your vault before creating a backup.');
    }
    final content = await BackupFileService.buildEncryptedBackupJson(
      crypto: _crypto,
      dek: dek,
      manifest: manifest,
      passwords: _passwords,
      passwordFolders: _passwordFolders,
      vaultFolders: _vaultFolders,
    );
    return BackupFileService.writeTempBackupFile(content: content);
  }

  /// Validates and stages a `.lockdx` file selected from Google Drive or phone storage.
  String? stageBackupFileForRestore(String rawJson) {
    try {
      _pendingBackupFile = BackupFileService.parseBackupJson(rawJson);
      notifyListeners();
      return null;
    } on InvalidBackupFileException {
      return strings.invalidBackupFile;
    } catch (_) {
      return strings.invalidBackupFile;
    }
  }

  void clearPendingBackupFile() {
    _pendingBackupFile = null;
    notifyListeners();
  }

  /// Verifies [masterPassword] against the staged `.lockdx` file and restores
  /// passwords, password folders, Recycle Bin, and Vault folder metadata.
  /// If already unlocked, safely merges entries by `updatedAt` without wiping data.
  Future<String?> completeRestoreFromFile(
    String masterPassword, {
    String? rawJsonOverride,
    bool useIsolate = true,
  }) async {
    final parsed = rawJsonOverride != null
        ? BackupFileService.parseBackupJson(rawJsonOverride)
        : _pendingBackupFile;
    if (parsed == null) return strings.invalidBackupFile;

    _isBusy = true;
    notifyListeners();
    try {
      final backupDek = await _crypto.unlockWithMasterPassword(
        masterPassword: masterPassword,
        saltBase64: parsed.manifest.saltBase64,
        iterations: parsed.manifest.pbkdf2Iterations,
        wrappedDek: parsed.manifest.wrappedDek,
        verificationToken: parsed.manifest.verificationToken,
        useIsolate: useIsolate,
      );

      final decryptedMap = await _crypto.decryptJsonMap(
        parsed.encryptedPasswordsEnvelope,
        backupDek,
        useIsolate: useIsolate,
      );
      final payload = EncryptedVaultPayload.fromJson(decryptedMap);

      var restoredVaultFolders = <VaultFolder>[];
      final vfEnv = parsed.encryptedVaultFoldersEnvelope;
      if (vfEnv != null && vfEnv.trim().isNotEmpty) {
        try {
          final vfMap = await _crypto.decryptJsonMap(
            vfEnv,
            backupDek,
            useIsolate: useIsolate,
          );
          final rawVf =
              (vfMap['vaultFolders'] as List<dynamic>?) ?? const <dynamic>[];
          restoredVaultFolders = rawVf
              .whereType<Map<String, dynamic>>()
              .map(VaultFolder.fromJson)
              .toList();
        } catch (_) {
          // Keep empty if optional metadata missing.
        }
      }

      if (isUnlocked && _dek != null && _manifest != null) {
        // Safe merge into currently unlocked vault (never wipes existing entries).
        _passwords = _mergePasswordsByUpdatedAt(_passwords, payload.passwords);
        _passwordFolders = _mergeFoldersByUpdatedAt(
          _passwordFolders,
          payload.passwordFolders,
        );
        _vaultFolders = _mergeFoldersByUpdatedAt(
          _vaultFolders,
          restoredVaultFolders,
        );
        _crypto.wipeKey(backupDek);
        await _persistPasswordsLocallyAndScheduleSync();
        await _persistMediaIndexLocally();
      } else {
        // Fresh device / locked restore.
        final now = DateTime.now().toUtc();
        final newManifest = parsed.manifest.copyWith(updatedAt: now);
        await _storage.saveManifest(newManifest);
        await _storage.saveEncryptedPasswordsEnvelope(
          parsed.encryptedPasswordsEnvelope,
        );
        await _storage.saveMediaIndex(
          items: _mediaItems,
          vaultFolders: restoredVaultFolders,
        );
        _manifest = newManifest;
        _dek = backupDek;
        _passwords = payload.passwords;
        _passwordFolders = payload.passwordFolders;
        _vaultFolders = restoredVaultFolders;
        _bootFlags = _bootFlags.copyWith(
          isVaultSetup: true,
          lastSyncedAtMs: now.millisecondsSinceEpoch,
        );
        await _storage.saveBootFlags(_bootFlags);
        _gate = AppAuthGate.unlocked;
      }

      _pendingBackupFile = null;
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

  Future<void> wipeLocalVault() async {
    _debouncer.cancel();
    _crypto.wipeKey(_dek);
    _dek = null;
    _manifest = null;
    _passwords = <PasswordEntry>[];
    _passwordFolders = <VaultFolder>[];
    _vaultFolders = <VaultFolder>[];
    _mediaItems = <VaultMediaItem>[];
    await _security.wipeAllKeystoreSecrets();
    await _storage.wipeAllLocalVaultData();
    await _drive.signOut();
    _bootFlags = const BootFlags();
    _gate = AppAuthGate.needsSetup;
    notifyListeners();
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
