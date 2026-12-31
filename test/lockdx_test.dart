import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:lockdx/controllers/vault_controller.dart';
import 'package:lockdx/i18n/app_strings.dart';
import 'package:lockdx/main.dart';
import 'package:lockdx/models/vault_models.dart';
import 'package:lockdx/screens/password_editor_screen.dart';
import 'package:lockdx/screens/settings_tab.dart';
import 'package:lockdx/screens/vault_tab.dart';
import 'package:lockdx/services/crypto_service.dart';
import 'package:lockdx/services/google_drive_service.dart';
import 'package:lockdx/services/password_generator_service.dart';
import 'package:lockdx/services/security_service.dart';
import 'package:lockdx/services/sync_policy.dart';
import 'package:lockdx/services/vault_storage_service.dart';
import 'package:lockdx/widgets/google_account_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InMemoryStorageService extends VaultStorageService {
  _InMemoryStorageService({this.manifest});

  VaultManifest? manifest;
  BootFlags flags = const BootFlags(isVaultSetup: true);

  @override
  Future<VaultManifest?> loadManifest() async => manifest;

  @override
  Future<void> saveManifest(VaultManifest m) async {
    manifest = m;
  }

  @override
  Future<void> saveBootFlags(BootFlags f) async {
    flags = f;
  }
}

class _TestDriveErrorController extends VaultController {
  _TestDriveErrorController({
    required super.initialBootFlags,
    this.stubDriveError,
    this.stubAllDriveError,
    this.stubAllDriveScopeDenied = false,
  });

  String? stubDriveError;
  String? stubAllDriveError;
  bool stubAllDriveScopeDenied;
  int syncCalls = 0;

  @override
  String? get lastDriveError => stubDriveError;

  @override
  void clearDriveError() {
    stubDriveError = null;
    notifyListeners();
  }

  @override
  String? get allDriveError => stubAllDriveError;

  @override
  bool get allDriveScopeDenied => stubAllDriveScopeDenied;

  @override
  Future<SyncOperationResult> syncNow({
    bool force = true,
    bool reasonEdit = false,
  }) async {
    syncCalls++;
    return const SyncOperationResult(
      success: false,
      message: 'HTTP 403 denied',
    );
  }

  @override
  Future<void> loadAllDriveFolder({
    String? parentId,
    String? folderName,
    bool loadMore = false,
  }) async {
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CryptoService DEK wrapping & AES-256-GCM', () {
    final crypto = CryptoService();

    test('create, encrypt, decrypt, reject wrong password, and instant change password', () async {
      // Use fast iteration count strictly in unit test to keep suite snappy.
      const testIters = 1000;
      final bundle = await crypto.createVaultCrypto(
        'StrongMaster#123',
        iterations: testIters,
        useIsolate: false,
      );

      final payload = <String, dynamic>{
        'title': 'HDFC NetBanking',
        'username': 'ajay@example.com',
        'password': 'SuperSecretPassword!99',
        'notes': 'PIN note stays encrypted',
      };
      final encrypted = await crypto.encryptJsonMap(
        payload,
        bundle.dek,
        useIsolate: false,
      );
      expect(encrypted.contains('HDFC NetBanking'), isFalse);
      expect(encrypted.contains('SuperSecretPassword!99'), isFalse);

      // Unique nonce per encryption
      final encrypted2 = await crypto.encryptJsonMap(
        payload,
        bundle.dek,
        useIsolate: false,
      );
      expect(encrypted, isNot(equals(encrypted2)));

      // Wrong master password rejected
      await expectLater(
        () => crypto.unlockWithMasterPassword(
          masterPassword: 'WrongPassword#999',
          saltBase64: bundle.saltBase64,
          iterations: testIters,
          wrappedDek: bundle.wrappedDek,
          verificationToken: bundle.verificationToken,
          useIsolate: false,
        ),
        throwsA(isA<InvalidMasterPasswordException>()),
      );

      // Right password unwraps exact DEK
      final unlockedDek = await crypto.unlockWithMasterPassword(
        masterPassword: 'StrongMaster#123',
        saltBase64: bundle.saltBase64,
        iterations: testIters,
        wrappedDek: bundle.wrappedDek,
        verificationToken: bundle.verificationToken,
        useIsolate: false,
      );
      final decrypted = await crypto.decryptJsonMap(
        encrypted,
        unlockedDek,
        useIsolate: false,
      );
      expect(decrypted['title'], 'HDFC NetBanking');
      expect(decrypted['password'], 'SuperSecretPassword!99');

      // Change Master Password re-wraps DEK without re-encrypting payload
      final rewrapped = await crypto.rewrapDek(
        newMasterPassword: 'NewMasterPassword!456',
        currentDek: unlockedDek,
        verificationToken: bundle.verificationToken,
        iterations: testIters,
        useIsolate: false,
      );

      await expectLater(
        () => crypto.unlockWithMasterPassword(
          masterPassword: 'StrongMaster#123',
          saltBase64: rewrapped.saltBase64,
          iterations: testIters,
          wrappedDek: rewrapped.wrappedDek,
          verificationToken: rewrapped.verificationToken,
          useIsolate: false,
        ),
        throwsA(isA<InvalidMasterPasswordException>()),
      );

      final newDek = await crypto.unlockWithMasterPassword(
        masterPassword: 'NewMasterPassword!456',
        saltBase64: rewrapped.saltBase64,
        iterations: testIters,
        wrappedDek: rewrapped.wrappedDek,
        verificationToken: rewrapped.verificationToken,
        useIsolate: false,
      );
      final stillReadable = await crypto.decryptJsonMap(
        encrypted,
        newDek,
        useIsolate: false,
      );
      expect(stillReadable['password'], 'SuperSecretPassword!99');

      // Wiping zeroes key bytes
      crypto.wipeKey(newDek);
      expect(newDek.every((b) => b == 0), isTrue);
    });
  });

  group('FileNameHelper, APK & Any-File Vault detection, and 500 MB limit', () {
    test('extension-to-type and MIME detection covers apk, zip, pdf, jpg, mp4, other', () {
      expect(FileNameHelper.inferVaultType('apk'), VaultItemType.apk);
      expect(FileNameHelper.inferVaultType('.APK'), VaultItemType.apk);
      expect(
        FileNameHelper.mimeTypeForExtension('apk'),
        'application/vnd.android.package-archive',
      );

      expect(FileNameHelper.inferVaultType('zip'), VaultItemType.other);
      expect(FileNameHelper.mimeTypeForExtension('zip'), 'application/zip');
      expect(FileNameHelper.inferVaultType('rar'), VaultItemType.other);
      expect(FileNameHelper.inferVaultType('7z'), VaultItemType.other);
      expect(FileNameHelper.inferVaultType('mp3'), VaultItemType.other);
      expect(FileNameHelper.mimeTypeForExtension('mp3'), 'audio/mpeg');
      expect(FileNameHelper.inferVaultType('unknownext'), VaultItemType.other);
      expect(
        FileNameHelper.mimeTypeForExtension('unknownext'),
        'application/octet-stream',
      );

      expect(FileNameHelper.inferVaultType('pdf'), VaultItemType.document);
      expect(FileNameHelper.mimeTypeForExtension('pdf'), 'application/pdf');
      expect(FileNameHelper.inferVaultType('docx'), VaultItemType.document);
      expect(FileNameHelper.inferVaultType('csv'), VaultItemType.document);

      expect(FileNameHelper.inferVaultType('jpg'), VaultItemType.photo);
      expect(FileNameHelper.inferVaultType('heic'), VaultItemType.photo);
      expect(FileNameHelper.mimeTypeForExtension('jpg'), 'image/jpeg');

      expect(FileNameHelper.inferVaultType('mp4'), VaultItemType.video);
      expect(FileNameHelper.inferVaultType('mkv'), VaultItemType.video);
      expect(FileNameHelper.mimeTypeForExtension('mp4'), 'video/mp4');
    });

    test('default Drive folder names include all 5 categories', () {
      expect(
        VaultItemType.values.map((t) => t.defaultFolderName).toList(),
        <String>['Documents', 'Photos', 'Videos', 'APKs', 'Other Files'],
      );
    });

    test(
      'rename preserves exact extensions including .apk, .zip, and .pdf',
      () {
        expect(
          FileNameHelper.renamePreservingExtension('My LockDX v2', 'apk'),
          'My LockDX v2.apk',
        );
        expect(
          FileNameHelper.renamePreservingExtension('MyApp.apk', 'apk'),
          'MyApp.apk',
        );
        expect(
          FileNameHelper.renamePreservingExtension('Backup Archive', 'zip'),
          'Backup Archive.zip',
        );
        expect(
          FileNameHelper.renamePreservingExtension('Tax 2026.', 'pdf'),
          'Tax 2026.pdf',
        );
        expect(
          FileNameHelper.renamePreservingExtension('Bad/Name:Here', 'apk'),
          'Bad_Name_Here.apk',
        );
      },
    );

    test('500 MB single file limit and manual sync eligibility', () {
      expect(VaultMediaItem.maxSingleFileBytes, 500 * 1024 * 1024);

      final now = DateTime.now().toUtc();
      final smallDoc = VaultMediaItem(
        id: '1',
        name: 'id.pdf',
        originalFileName: 'id.pdf',
        extension: 'pdf',
        mimeType: 'application/pdf',
        type: VaultItemType.document,
        sizeBytes: 2 * 1024 * 1024,
        createdAt: now,
        updatedAt: now,
      );
      final bigApk = smallDoc.copyWith(
        id: '2',
        name: 'app.apk',
        extension: 'apk',
        type: VaultItemType.apk,
        sizeBytes: 120 * 1024 * 1024,
      );
      final hugeFile = bigApk.copyWith(id: '3', sizeBytes: 501 * 1024 * 1024);
      final otherFile = smallDoc.copyWith(
        id: '4',
        name: 'notes.zip',
        extension: 'zip',
        type: VaultItemType.other,
        sizeBytes: 1024,
      );

      expect(smallDoc.isAutoSyncEligible, isTrue);
      expect(bigApk.isAutoSyncEligible, isFalse);
      expect(otherFile.isAutoSyncEligible, isFalse);

      expect(
        SyncPolicy.canUploadMedia(
          item: bigApk,
          isAutoSync: false,
          wifiOnlyEnabled: true,
          onUnmeteredNetwork: true,
        ),
        isTrue,
      );
      expect(
        SyncPolicy.canUploadMedia(
          item: bigApk,
          isAutoSync: false,
          wifiOnlyEnabled: true,
          onUnmeteredNetwork: false,
        ),
        isFalse,
      );
      expect(
        SyncPolicy.canUploadMedia(
          item: hugeFile,
          isAutoSync: false,
          wifiOnlyEnabled: false,
          onUnmeteredNetwork: true,
        ),
        isFalse,
      );
    });
  });

  group('ResumableUploadHelper 256 KB chunk-range math', () {
    test(
      'aligns chunk sizes to exact 256 KB multiples and handles final chunk',
      () {
        const unit = 256 * 1024;
        expect(ResumableUploadHelper.alignChunkSize(100), unit);
        expect(ResumableUploadHelper.alignChunkSize(unit), unit);
        expect(ResumableUploadHelper.alignChunkSize(unit + 500), unit);
        expect(ResumableUploadHelper.alignChunkSize(2 * 1024 * 1024), 8 * unit);

        const total = 5 * 1024 * 1024 + 300000;
        final c1 = ResumableUploadHelper.computeChunk(
          offset: 0,
          totalBytes: total,
        );
        expect(c1.start, 0);
        expect(c1.length, 2 * 1024 * 1024);
        expect(c1.length % unit, 0);
        expect(c1.isFinal, isFalse);
        expect(c1.contentRangeHeader, 'bytes 0-${2 * 1024 * 1024 - 1}/$total');

        final c2 = ResumableUploadHelper.computeChunk(
          offset: c1.end + 1,
          totalBytes: total,
        );
        expect(c2.start, 2 * 1024 * 1024);
        expect(c2.length % unit, 0);
        expect(c2.isFinal, isFalse);

        final c3 = ResumableUploadHelper.computeChunk(
          offset: c2.end + 1,
          totalBytes: total,
        );
        expect(c3.end, total - 1);
        expect(c3.isFinal, isTrue);
        expect(c1.length + c2.length + c3.length, total);
      },
    );

    test('parses HTTP 308 Range header accurately', () {
      expect(
        ResumableUploadHelper.parseNextOffsetFromRange(
          'bytes=0-2097151',
          fallbackOffset: 100,
        ),
        2097152,
      );
      expect(
        ResumableUploadHelper.parseNextOffsetFromRange(
          null,
          fallbackOffset: 512,
        ),
        512,
      );
    });
  });

  group('PasswordGeneratorService', () {
    final gen = PasswordGeneratorService();

    test(
      'respects length bounds, character classes, and exclude ambiguous',
      () {
        const opts = PasswordGeneratorOptions(
          length: 24,
          includeUppercase: true,
          includeLowercase: true,
          includeNumbers: true,
          includeSymbols: true,
          excludeAmbiguous: true,
        );
        final pwd = gen.generate(opts);
        expect(pwd.length, 24);
        expect(RegExp(r'[A-Z]').hasMatch(pwd), isTrue);
        expect(RegExp(r'[a-z]').hasMatch(pwd), isTrue);
        expect(RegExp(r'[0-9]').hasMatch(pwd), isTrue);
        expect(RegExp(r'[^A-Za-z0-9]').hasMatch(pwd), isTrue);
        for (final ch in PasswordGeneratorService.ambiguousChars) {
          expect(pwd.contains(ch), isFalse);
        }

        final strength = gen.estimateStrength(pwd);
        expect(strength.score, greaterThan(0.7));
        expect(
          strength.level,
          anyOf(PasswordStrengthLevel.strong, PasswordStrengthLevel.ultra),
        );
      },
    );
  });

  group('SyncPolicy & SyncDebouncer', () {
    test(
      'skips unlock sync within 5 minutes and skips unchanged payload hashes',
      () {
        final now = DateTime.utc(2026, 12, 31, 12, 0);
        expect(
          SyncPolicy.shouldRunUnlockSync(
            lastSyncedAt: now.subtract(const Duration(minutes: 4)),
            now: now,
          ),
          isFalse,
        );
        expect(
          SyncPolicy.shouldRunUnlockSync(
            lastSyncedAt: now.subtract(const Duration(minutes: 6)),
            now: now,
          ),
          isTrue,
        );
        expect(
          SyncPolicy.hasPayloadChanged(newHash: 'abc', lastUploadedHash: 'abc'),
          isFalse,
        );
        expect(
          SyncPolicy.hasPayloadChanged(newHash: 'def', lastUploadedHash: 'abc'),
          isTrue,
        );
      },
    );

    test('debouncer pauses cleanly without firing', () async {
      var calls = 0;
      final debouncer = SyncDebouncer(delay: const Duration(milliseconds: 50));
      debouncer.schedule(() => calls++);
      debouncer.pause();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(calls, 0);
      expect(debouncer.hasPending, isTrue);
      debouncer.cancel();
      expect(debouncer.hasPending, isFalse);
    });
  });

  group('VaultStorageService atomic import & 500 MB guard', () {
    test('rejects files over 500 MB cleanly', () async {
      final storage = VaultStorageService();
      await expectLater(
        () => storage.importLocalFile(
          byteStream: Stream<List<int>>.value(Uint8List(0)),
          originalFileName: 'big.apk',
          customDisplayName: 'BigApp',
          knownSizeBytes: VaultMediaItem.maxSingleFileBytes + 1,
        ),
        throwsA(isA<FileTooLargeException>()),
      );
    });
  });

  group('Drive metadata JSON parsing & pagination', () {
    test('parses DriveStorageQuota accurately with and without limit', () {
      final q = DriveStorageQuota.fromJson(<String, dynamic>{
        'storageQuota': <String, dynamic>{
          'usage': '${3 * 1024 * 1024 * 1024}',
          'limit': '${15 * 1024 * 1024 * 1024}',
          'usageInDrive': '${1024 * 1024 * 1024}',
        },
      });
      expect(q.hasLimit, isTrue);
      expect(q.fraction, closeTo(0.2, 0.001));
      expect(q.formattedSummary, '3.00 GB / 15.00 GB');

      final unlimited = DriveStorageQuota.fromJson(<String, dynamic>{
        'usage': '2048',
      });
      expect(unlimited.hasLimit, isFalse);
      expect(unlimited.fraction, 0.0);
      expect(unlimited.formattedSummary, '2.0 KB');
    });

    test(
      'parses Drive files list response with folders, files, and nextPageToken',
      () {
        final page = GoogleDriveService.parseFilesListResponse(
          <String, dynamic>{
            'nextPageToken': 'page_2_token',
            'files': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'file-1',
                'name': 'report.pdf',
                'mimeType': 'application/pdf',
                'size': '1048576',
                'modifiedTime': '2026-12-30T10:00:00.000Z',
                'parents': <String>['root'],
                'webViewLink': 'https://drive.google.com/file/d/file-1/view',
                'thumbnailLink': 'https://lh3.googleusercontent.com/thumb',
                'iconLink':
                    'https://drive-thirdparty.googleusercontent.com/icon',
              },
              <String, dynamic>{
                'id': 'folder-1',
                'name': 'Aadhaar Scans',
                'mimeType': DriveBrowserItem.folderMime,
                'modifiedTime': '2026-12-29T10:00:00.000Z',
                'parents': <String>['root'],
              },
            ],
          },
        );

        expect(page.nextPageToken, 'page_2_token');
        expect(page.items.length, 2);
        expect(page.items[0].isFolder, isFalse);
        expect(page.items[0].name, 'report.pdf');
        expect(page.items[0].sizeBytes, 1048576);
        expect(page.items[0].parents, <String>['root']);
        expect(page.items[0].inferredType, VaultItemType.document);
        expect(page.items[1].isFolder, isTrue);
        expect(page.items[1].name, 'Aadhaar Scans');
      },
    );
  });

  group('GoogleDriveService SDK error diagnostics', () {
    test('decodes ApiException 10, 12500, and 7 with SHA-1 cleanly', () {
      final err10 = GoogleDriveService.formatSignInError(
        code: GoogleSignInExceptionCode.unknownError,
        description: 'SDK reported an exception: 10: DEVELOPER_ERROR',
        signingSha1: 'AA:BB:CC:DD',
      );
      expect(err10.contains('com.ajaydx.lockdx'), isTrue);
      expect(err10.contains('AA:BB:CC:DD'), isTrue);

      final err12500 = GoogleDriveService.formatSignInError(
        code: GoogleSignInExceptionCode.unknownError,
        description: 'SDK reported an exception: 12500: ',
        signingSha1: 'AA:BB:CC:DD',
      );
      expect(err12500.contains('Test Users'), isTrue);

      final err7 = GoogleDriveService.formatSignInError(
        code: GoogleSignInExceptionCode.unknownError,
        description: 'SDK reported an exception: 7: NETWORK_ERROR',
      );
      expect(err7.toLowerCase().contains('network'), isTrue);
    });
  });

  group('Removed 4 features verification (zero leftovers)', () {
    test('removed service files do not exist and lib/ has zero Face Lock / CSV / .lockdx UI code', () {
      expect(File('lib/services/face_auth_service.dart').existsSync(), isFalse);
      expect(
        File('lib/services/csv_import_service.dart').existsSync(),
        isFalse,
      );
      expect(
        File('lib/services/backup_file_service.dart').existsSync(),
        isFalse,
      );

      final dir = Directory('lib');
      for (final entity in dir.listSync(recursive: true)) {
        if (entity is File && entity.path.endsWith('.dart')) {
          final raw = entity.readAsStringSync();
          final lower = raw.toLowerCase();
          expect(
            lower.contains('icons.fingerprint'),
            isFalse,
            reason: 'Found Icons.fingerprint in ${entity.path}',
          );
          expect(
            lower.contains('unlock with face'),
            isFalse,
            reason: 'Found Unlock with Face in ${entity.path}',
          );
          expect(
            lower.contains('backup to google drive (no login)'),
            isFalse,
            reason: 'Found No-Login Backup in ${entity.path}',
          );
          expect(
            lower.contains('restore from backup file'),
            isFalse,
            reason: 'Found Restore from Backup File in ${entity.path}',
          );
          expect(
            lower.contains('import chrome'),
            isFalse,
            reason: 'Found Chrome CSV import in ${entity.path}',
          );
        }
      }

      for (final lang in AppLanguage.values) {
        final s = AppStrings(lang);
        expect(s.apks, 'APKs');
        expect(s.otherFiles, 'Other Files');
        expect(s.fileTooLarge.contains('500 MB'), isTrue);
        expect(s.apkSafeHint.isNotEmpty, isTrue);
        expect(s.photosPickerNote.isNotEmpty, isTrue);
        expect(s.revealPasswordTitle.isNotEmpty, isTrue);
        expect(s.allDriveTab, 'All Drive');
      }
    });
  });

  group('Master Password verification gate & PasswordEditorScreen', () {
    test('VaultController.verifyMasterPassword rejects wrong password and accepts correct password', () async {
      final crypto = CryptoService();
      final bundle = await crypto.createVaultCrypto(
        'OpenSesame#99',
        iterations: 1000,
        useIsolate: false,
      );
      final manifest = VaultManifest(
        saltBase64: bundle.saltBase64,
        pbkdf2Iterations: 1000,
        wrappedDek: bundle.wrappedDek,
        verificationToken: bundle.verificationToken,
        updatedAt: DateTime.utc(2026, 12, 31),
      );
      final storage = _InMemoryStorageService(manifest: manifest);
      final ctrl = VaultController(
        initialBootFlags: const BootFlags(isVaultSetup: true),
        storageService: storage,
        cryptoService: crypto,
      );

      expect(
        await ctrl.verifyMasterPassword('WrongPass!1', useIsolate: false),
        isFalse,
      );
      expect(await ctrl.verifyMasterPassword('', useIsolate: false), isFalse);
      expect(
        await ctrl.verifyMasterPassword('OpenSesame#99', useIsolate: false),
        isTrue,
      );
      ctrl.dispose();
    });

    testWidgets(
      'editing existing password gates Eye reveal behind Master Password; new entry toggles directly and exposes Save',
      (tester) async {
        final crypto = CryptoService();
        final bundle = await crypto.createVaultCrypto(
          'MasterGate#1',
          iterations: 1000,
          useIsolate: false,
        );
        final manifest = VaultManifest(
          saltBase64: bundle.saltBase64,
          pbkdf2Iterations: 1000,
          wrappedDek: bundle.wrappedDek,
          verificationToken: bundle.verificationToken,
          updatedAt: DateTime.utc(2026, 12, 31),
        );
        final ctrl = _FastVerifyController(
          initialBootFlags: const BootFlags(isVaultSetup: true),
          storageService: _InMemoryStorageService(manifest: manifest),
          cryptoService: crypto,
        );

        final now = DateTime.utc(2026, 12, 31);
        final existing = PasswordEntry(
          id: 'p-1',
          title: 'Gmail',
          username: 'ajay@gmail.com',
          password: 'HiddenSecretValue#77',
          createdAt: now,
          updatedAt: now,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: PasswordEditorScreen(controller: ctrl, existing: existing),
          ),
        );
        await tester.pump();

        // AppBar checkmark Save action AND bottom Save button both exist
        expect(find.byTooltip('Save'), findsOneWidget);
        expect(find.text('Save'), findsOneWidget);

        // Password starts obscured
        EditableText findPasswordEditable() {
          final field = tester.widget<TextField>(
            find.widgetWithText(TextField, 'Password *'),
          );
          return tester.widget<EditableText>(
            find.descendant(
              of: find.byWidget(field),
              matching: find.byType(EditableText),
            ),
          );
        }

        expect(findPasswordEditable().obscureText, isTrue);

        // Tap Eye -> opens Verify Master Password dialog
        await tester.tap(find.byTooltip('Show password'));
        await tester.pumpAndSettle();
        expect(find.text('Verify Master Password'), findsOneWidget);

        // Enter wrong password -> stays obscured with inline error
        await tester.enterText(
          find.widgetWithText(TextField, 'Master Password'),
          'BadPassword',
        );
        await tester.tap(find.text('Reveal'));
        await tester.pumpAndSettle();
        expect(
          find.text('Incorrect Master Password. Please try again.'),
          findsOneWidget,
        );

        // Enter correct password -> closes dialog & reveals saved password + auto-hide note
        await tester.enterText(
          find.widgetWithText(TextField, 'Master Password'),
          'MasterGate#1',
        );
        await tester.tap(find.text('Reveal'));
        await tester.pumpAndSettle();
        expect(find.text('Verify Master Password'), findsNothing);
        expect(findPasswordEditable().obscureText, isFalse);
        expect(
          find.text(
            'Password will auto-hide in 30s or when leaving this screen.',
          ),
          findsOneWidget,
        );

        // Brand-new unsaved password entry toggles directly without dialog
        await tester.pumpWidget(
          MaterialApp(
            home: PasswordEditorScreen(key: UniqueKey(), controller: ctrl),
          ),
        );
        await tester.pump();
        expect(find.byTooltip('Save'), findsOneWidget);
        await tester.tap(find.byTooltip('Show password'));
        await tester.pumpAndSettle();
        expect(find.text('Verify Master Password'), findsNothing);
        expect(findPasswordEditable().obscureText, isFalse);

        ctrl.dispose();
      },
    );
  });

  group('Widget tests: Setup, Unlock, Vault errors/All Drive, Google Account sheet & Settings', () {
    testWidgets(
      'renders SetupScreen without Restore from Backup File and switches Dark/Light theme',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final ctrl = VaultController(
          initialBootFlags: const BootFlags(
            isVaultSetup: false,
            themeMode: AppThemeModePref.dark,
          ),
        );

        await tester.pumpWidget(LockDXApp(controller: ctrl));
        await tester.pump();

        expect(find.text('LockDX'), findsOneWidget);
        expect(find.text('Create New Vault'), findsOneWidget);
        expect(find.text('Restore from Backup File'), findsNothing);

        await ctrl.setThemeMode(AppThemeModePref.light);
        await tester.pump();
        expect(ctrl.bootFlags.themeMode, AppThemeModePref.light);

        await ctrl.setThemeMode(AppThemeModePref.dark);
        await tester.pump();
        expect(ctrl.bootFlags.themeMode, AppThemeModePref.dark);
        ctrl.dispose();
      },
    );

    testWidgets(
      'renders UnlockScreen strictly with Master Password (no Face Lock, no Fingerprint)',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final ctrl = VaultController(
          initialBootFlags: const BootFlags(
            isVaultSetup: true,
            appLockEnabled: true,
          ),
        );

        await tester.pumpWidget(LockDXApp(controller: ctrl));
        await tester.pump();

        expect(find.text('Unlock Vault'), findsOneWidget);
        expect(find.text('Unlock with Face'), findsNothing);
        expect(find.textContaining('Fingerprint'), findsNothing);
        expect(find.textContaining('fingerprint'), findsNothing);
        ctrl.dispose();
      },
    );

    testWidgets(
      'VaultTab displays LockDX Vault / All Drive chips and honest Drive error card with Retry',
      (tester) async {
        final ctrl = _TestDriveErrorController(
          initialBootFlags: const BootFlags(isVaultSetup: true),
          stubDriveError: 'HTTP 403: Insufficient permissions',
          stubAllDriveScopeDenied: true,
          stubAllDriveError: 'drive.readonly denied',
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: VaultTab(controller: ctrl)),
          ),
        );
        await tester.pump();

        expect(find.text('LockDX Vault'), findsOneWidget);
        expect(find.text('All Drive'), findsOneWidget);
        expect(find.text('HTTP 403: Insufficient permissions'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);

        await tester.tap(find.text('Retry'));
        await tester.pump();
        expect(ctrl.syncCalls, 1);

        // Switch to All Drive mode -> displays drive.readonly hint cleanly
        await tester.tap(find.text('All Drive'));
        await tester.pump();
        expect(find.textContaining('OAuth Consent Screen'), findsOneWidget);
        expect(find.text('drive.readonly denied'), findsOneWidget);
        ctrl.dispose();
      },
    );

    testWidgets(
      'GoogleAccountAvatarButton & GoogleAccountSheet render signed-out and signed-in states',
      (tester) async {
        final signedOutCtrl = VaultController(
          initialBootFlags: const BootFlags(isVaultSetup: true),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              appBar: AppBar(
                actions: <Widget>[
                  GoogleAccountAvatarButton(controller: signedOutCtrl),
                ],
              ),
              body: GoogleAccountSheet(controller: signedOutCtrl),
            ),
          ),
        );
        await tester.pump();
        // Both AppBar avatar button and sheet badge display 'G'
        expect(find.text('G'), findsNWidgets(2));
        expect(find.text('Not signed in to Google Drive'), findsOneWidget);
        expect(find.text('Sign In with Google'), findsOneWidget);

        final signedInCtrl = VaultController(
          initialBootFlags: BootFlags(
            isVaultSetup: true,
            googleEmail: 'ajaydx@gmail.com',
            googleDisplayName: 'Ajay DX',
            driveQuotaUsedBytes: 3 * 1024 * 1024 * 1024,
            driveQuotaLimitBytes: 15 * 1024 * 1024 * 1024,
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              appBar: AppBar(
                actions: <Widget>[
                  GoogleAccountAvatarButton(controller: signedInCtrl),
                ],
              ),
              body: GoogleAccountSheet(controller: signedInCtrl),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Ajay DX'), findsOneWidget);
        expect(find.text('ajaydx@gmail.com'), findsOneWidget);
        expect(find.text('3.00 GB / 15.00 GB'), findsOneWidget);
        expect(find.text('Sync Now'), findsOneWidget);
        expect(find.text('Switch Account'), findsOneWidget);
        expect(find.text('Sign Out'), findsOneWidget);

        signedOutCtrl.dispose();
        signedInCtrl.dispose();
      },
    );

    testWidgets(
      'SettingsTab shows compact Google Account row, Block Screenshots OFF by default, and none of the removed 4 features',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final ctrl = VaultController(
          initialBootFlags: const BootFlags(isVaultSetup: true),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: SettingsTab(controller: ctrl)),
          ),
        );
        await tester.pump();

        expect(find.text('Backup to Google Drive (No Login)'), findsNothing);
        expect(find.text('Restore from Backup File'), findsNothing);
        expect(find.textContaining('Face Lock'), findsNothing);
        expect(find.textContaining('CSV'), findsNothing);
        expect(find.text('Not signed in to Google Drive'), findsOneWidget);
        expect(
          find.text('Tap to view Drive quota, sync, or switch account'),
          findsOneWidget,
        );

        await tester.drag(find.byType(ListView), const Offset(0, -350));
        await tester.pump();
        expect(find.text('Block Screenshots'), findsOneWidget);
        expect(ctrl.bootFlags.screenshotBlockEnabled, isFalse);
        ctrl.dispose();
      },
    );

    testWidgets('PasswordEntry & VaultFolder models round-trip JSON cleanly', (
      tester,
    ) async {
      final now = DateTime.utc(2026, 12, 31);
      final folder = VaultFolder(
        id: 'f1',
        name: 'Banking',
        scope: VaultFolderScope.passwords,
        createdAt: now,
        updatedAt: now,
      );
      final entry = PasswordEntry(
        id: 'p1',
        title: 'SBI YONO',
        username: 'ajay',
        password: 'secret',
        folderId: 'f1',
        category: PasswordCategory.banking,
        isFavorite: true,
        createdAt: now,
        updatedAt: now,
      );
      final roundTrip = EncryptedVaultPayload.fromJson(
        jsonDecode(
          EncryptedVaultPayload(
            passwords: <PasswordEntry>[entry],
            passwordFolders: <VaultFolder>[folder],
            updatedAt: now,
          ).toJsonString(),
        ) as Map<String, dynamic>,
      );
      expect(roundTrip.passwords.single.title, 'SBI YONO');
      expect(roundTrip.passwordFolders.single.name, 'Banking');
    });
  });

  group('SecurityService FLAG_SECURE MethodChannel', () {
    test('sends setScreenshotBlock with enabled bool on com.ajaydx.lockdx/security', () async {
      const channel = MethodChannel('com.ajaydx.lockdx/security');
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return call.arguments is Map
                ? (call.arguments as Map)['enabled']
                : true;
          });

      final sec = SecurityService();
      await sec.setFlagSecure(true);
      await sec.setFlagSecure(false);

      expect(calls.length, 2);
      expect(calls[0].method, 'setScreenshotBlock');
      expect((calls[0].arguments as Map)['enabled'], isTrue);
      expect(calls[1].method, 'setScreenshotBlock');
      expect((calls[1].arguments as Map)['enabled'], isFalse);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      sec.dispose();
    });
  });
}

class _FastVerifyController extends VaultController {
  _FastVerifyController({
    required super.initialBootFlags,
    super.storageService,
    super.cryptoService,
  });

  @override
  Future<bool> verifyMasterPassword(
    String masterPassword, {
    bool useIsolate = false,
  }) => super.verifyMasterPassword(masterPassword, useIsolate: false);
}
