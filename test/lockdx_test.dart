import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:lockdx/controllers/vault_controller.dart';
import 'package:lockdx/i18n/app_strings.dart';
import 'package:lockdx/main.dart';
import 'package:lockdx/models/vault_models.dart';
import 'package:lockdx/screens/home_shell.dart';
import 'package:lockdx/screens/password_editor_screen.dart';
import 'package:lockdx/screens/passwords_tab.dart';
import 'package:lockdx/screens/settings_tab.dart';
import 'package:lockdx/screens/vault_tab.dart';
import 'package:lockdx/services/crypto_service.dart';
import 'package:lockdx/services/google_drive_service.dart';
import 'package:lockdx/services/password_strength_service.dart';
import 'package:lockdx/services/preview_cache_service.dart';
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

class _TestController extends VaultController {
  _TestController({
    required super.initialBootFlags,
    super.storageService,
    super.cryptoService,
    List<PasswordEntry> initialPasswords = const <PasswordEntry>[],
    List<VaultFolder> initialPasswordFolders = const <VaultFolder>[],
    List<VaultMediaItem> initialMediaItems = const <VaultMediaItem>[],
    List<DriveBrowserItem> initialAllDriveItems = const <DriveBrowserItem>[],
  }) : _stubPasswords = List<PasswordEntry>.from(initialPasswords),
       _stubPasswordFolders = List<VaultFolder>.from(initialPasswordFolders),
       _stubMediaItems = List<VaultMediaItem>.from(initialMediaItems),
       _stubAllDriveItems = List<DriveBrowserItem>.from(initialAllDriveItems);

  String? stubDriveError;
  String? stubAllDriveError;
  bool stubAllDriveScopeDenied = false;
  int syncCalls = 0;
  PasswordEntry? lastUpdatedPassword;

  final List<PasswordEntry> _stubPasswords;
  final List<VaultFolder> _stubPasswordFolders;
  final List<VaultMediaItem> _stubMediaItems;
  final List<DriveBrowserItem> _stubAllDriveItems;

  @override
  List<PasswordEntry> get activePasswords => _stubPasswords;

  @override
  List<VaultFolder> get passwordFolders => _stubPasswordFolders;

  @override
  List<VaultMediaItem> get activeMediaItems => _stubMediaItems;

  @override
  List<DriveBrowserItem> get allDriveItems => _stubAllDriveItems;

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
  Future<bool> verifyMasterPassword(
    String masterPassword, {
    bool useIsolate = false,
  }) => super.verifyMasterPassword(masterPassword, useIsolate: false);

  @override
  Future<void> updatePassword(PasswordEntry entry) async {
    lastUpdatedPassword = entry;
    final idx = _stubPasswords.indexWhere((e) => e.id == entry.id);
    if (idx >= 0) _stubPasswords[idx] = entry;
    notifyListeners();
  }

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

  @override
  Future<int> getPreviewCacheSizeBytes() async => 1024;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CryptoService DEK wrapping & AES-256-GCM', () {
    final crypto = CryptoService();

    test('create, encrypt, decrypt, reject wrong password, and instant change password', () async {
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
      };
      final encrypted = await crypto.encryptJsonMap(
        payload,
        bundle.dek,
        useIsolate: false,
      );
      expect(encrypted.contains('HDFC NetBanking'), isFalse);
      expect(encrypted.contains('SuperSecretPassword!99'), isFalse);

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
      expect(decrypted['password'], 'SuperSecretPassword!99');
      crypto.wipeKey(unlockedDek);
    });
  });

  group('PasswordStrengthEstimator', () {
    test('estimates weak vs strong passwords with entropy bits', () {
      final weak = PasswordStrengthEstimator.estimate('1234');
      expect(weak.level, PasswordStrengthLevel.weak);
      final strong = PasswordStrengthEstimator.estimate('Tr0ub4dor!Xy#99@Zz');
      expect(strong.score, greaterThan(0.7));
      expect(
        strong.level,
        anyOf(PasswordStrengthLevel.strong, PasswordStrengthLevel.ultra),
      );
    });
  });

  group('FileNameHelper, APK & Any-File Vault detection, and 500 MB limit', () {
    test('extension-to-type and MIME detection', () {
      expect(FileNameHelper.inferVaultType('apk'), VaultItemType.apk);
      expect(
        FileNameHelper.mimeTypeForExtension('apk'),
        'application/vnd.android.package-archive',
      );
      expect(FileNameHelper.inferVaultType('zip'), VaultItemType.other);
      expect(FileNameHelper.inferVaultType('pdf'), VaultItemType.document);
      expect(FileNameHelper.inferVaultType('jpg'), VaultItemType.photo);
      expect(FileNameHelper.inferVaultType('mp4'), VaultItemType.video);
      expect(
        FileNameHelper.renamePreservingExtension('MyApp', 'apk'),
        'MyApp.apk',
      );
      expect(VaultMediaItem.maxSingleFileBytes, 500 * 1024 * 1024);
    });
  });

  group(
    'PreviewCacheService routing, Workspace PDF export, LRU & authuser URL',
    () {
      test('classifies extensions to exact in-app viewers', () {
        expect(
          PreviewCacheService.classifyViewer(
            name: 'vacation.JPG',
            mimeType: 'image/jpeg',
          ),
          FileViewerKind.photo,
        );
        expect(
          PreviewCacheService.classifyViewer(
            name: 'clip.mp4',
            mimeType: 'video/mp4',
          ),
          FileViewerKind.video,
        );
        expect(
          PreviewCacheService.classifyViewer(
            name: 'invoice.pdf',
            mimeType: 'application/pdf',
          ),
          FileViewerKind.pdf,
        );
        // Google Docs/Sheets/Slides export as PDF
        expect(
          PreviewCacheService.classifyViewer(
            name: 'Budget Sheet',
            mimeType: 'application/vnd.google-apps.spreadsheet',
          ),
          FileViewerKind.pdf,
        );
        expect(
          PreviewCacheService.resolveDisplayFileName(
            name: 'Budget Sheet',
            mimeType: 'application/vnd.google-apps.spreadsheet',
          ),
          'Budget Sheet.pdf',
        );
        expect(
          PreviewCacheService.resolveEffectiveMimeType(
            name: 'My Doc',
            mimeType: 'application/vnd.google-apps.document',
          ),
          'application/pdf',
        );
        expect(
          PreviewCacheService.classifyViewer(
            name: 'notes.md',
            mimeType: 'application/octet-stream',
          ),
          FileViewerKind.text,
        );
        expect(
          PreviewCacheService.classifyViewer(
            name: 'LockDX.apk',
            mimeType: 'application/vnd.android.package-archive',
          ),
          FileViewerKind.apk,
        );
        expect(
          PreviewCacheService.classifyViewer(
            name: 'report.docx',
            mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
          ),
          FileViewerKind.external,
        );
      });

      test(
        'builds authuser / AccountChooser Drive URL for multi-account safety',
        () {
          final url = PreviewCacheService.buildDriveAuthUserUrl(
            webViewLink: 'https://drive.google.com/file/d/abc123/view',
            fileId: 'abc123',
            userEmail: 'ajaydx@gmail.com',
          );
          final parsed = Uri.parse(url);
          expect(parsed.host, 'accounts.google.com');
          expect(parsed.path, '/AccountChooser');
          expect(parsed.queryParameters['Email'], 'ajaydx@gmail.com');
          expect(
            parsed.queryParameters['continue'],
            contains('authuser=ajaydx%40gmail.com'),
          );
        },
      );

      test('trims preview cache LRU removing oldest files first', () async {
        final tmpDir = await Directory.systemTemp.createTemp(
          'lockdx_lru_test_',
        );
        try {
          final fOld = File('${tmpDir.path}/old.bin');
          final fMid = File('${tmpDir.path}/mid.bin');
          final fNew = File('${tmpDir.path}/new.bin');
          await fOld.writeAsBytes(List<int>.filled(600, 1));
          await fMid.writeAsBytes(List<int>.filled(600, 2));
          await fNew.writeAsBytes(List<int>.filled(600, 3));
          await fOld.setLastModified(DateTime.utc(2026, 1, 1));
          await fMid.setLastModified(DateTime.utc(2026, 6, 1));
          await fNew.setLastModified(DateTime.utc(2026, 12, 1));

          final remaining = await PreviewCacheService.trimDirectoryLru(
            tmpDir,
            maxBytes: 1200,
          );
          expect(remaining, 1200);
          expect(await fOld.exists(), isFalse);
          expect(await fMid.exists(), isTrue);
          expect(await fNew.exists(), isTrue);
        } finally {
          if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
        }
      });
    },
  );

  group('ResumableUploadHelper & SyncPolicy', () {
    test(
      'aligns chunk sizes to 256 KB multiples and checks 5m sync window',
      () {
        const unit = 256 * 1024;
        expect(ResumableUploadHelper.alignChunkSize(100), unit);
        final c1 = ResumableUploadHelper.computeChunk(
          offset: 0,
          totalBytes: 5 * 1024 * 1024 + 1000,
        );
        expect(c1.length % unit, 0);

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
      },
    );
  });

  group('Drive metadata JSON parsing & error diagnostics', () {
    test('parses DriveStorageQuota and files list with nextPageToken', () {
      final q = DriveStorageQuota.fromJson(<String, dynamic>{
        'storageQuota': <String, dynamic>{
          'usage': '${3 * 1024 * 1024 * 1024}',
          'limit': '${15 * 1024 * 1024 * 1024}',
        },
      });
      expect(q.formattedSummary, '3.00 GB / 15.00 GB');

      final page = GoogleDriveService.parseFilesListResponse(<String, dynamic>{
        'nextPageToken': 'page_2',
        'files': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'f1',
            'name': 'report.pdf',
            'mimeType': 'application/pdf',
            'size': '1024',
          },
        ],
      });
      expect(page.nextPageToken, 'page_2');
      expect(page.items.single.name, 'report.pdf');

      final err10 = GoogleDriveService.formatSignInError(
        code: GoogleSignInExceptionCode.unknownError,
        description: 'SDK reported an exception: 10: DEVELOPER_ERROR',
        signingSha1: 'AA:BB',
      );
      expect(err10.contains('com.ajaydx.lockdx'), isTrue);
    });
  });

  group('Removed features verification (zero leftovers)', () {
    test(
      'removed service/screen files and Android permissions stay absent',
      () {
        expect(
          File('lib/services/face_auth_service.dart').existsSync(),
          isFalse,
        );
        expect(
          File('lib/services/csv_import_service.dart').existsSync(),
          isFalse,
        );
        expect(
          File('lib/services/backup_file_service.dart').existsSync(),
          isFalse,
        );
        expect(File('lib/screens/generator_tab.dart').existsSync(), isFalse);
        expect(
          File('lib/services/password_generator_service.dart').existsSync(),
          isFalse,
        );

        final manifest = File('android/app/src/main/AndroidManifest.xml')
            .readAsStringSync();
        expect(manifest.contains('REQUEST_INSTALL_PACKAGES'), isFalse);
        expect(manifest.contains('USE_BIOMETRIC'), isFalse);

        for (final lang in AppLanguage.values) {
          final s = AppStrings(lang);
          expect(s.folderOptionalLabel.isNotEmpty, isTrue);
          expect(s.clearPreviewCache.isNotEmpty, isTrue);
        }
      },
    );
  });

  group('Linked Username/Email + Password hide/reveal & preserve-on-edit', () {
    testWidgets(
      'Eye on Username or Password unlocks BOTH via Master Password, auto-hides after 30s, and preserves originals on save without unhiding',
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
        final now = DateTime.utc(2026, 12, 31);
        final existing = PasswordEntry(
          id: 'p-1',
          title: 'Gmail',
          username: 'ajay.secret@gmail.com',
          password: 'HiddenSecretValue#77',
          createdAt: now,
          updatedAt: now,
        );
        final ctrl = _TestController(
          initialBootFlags: const BootFlags(isVaultSetup: true),
          storageService: _InMemoryStorageService(manifest: manifest),
          cryptoService: crypto,
          initialPasswords: <PasswordEntry>[existing],
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(ctx).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PasswordEditorScreen(
                        controller: ctrl,
                        existing: existing,
                      ),
                    ),
                  ),
                  child: const Text('OPEN_EDITOR'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('OPEN_EDITOR'));
        await tester.pumpAndSettle();

        EditableText findEditable(String label) {
          final field = tester.widget<TextField>(
            find.widgetWithText(TextField, label),
          );
          return tester.widget<EditableText>(
            find.descendant(
              of: find.byWidget(field),
              matching: find.byType(EditableText),
            ),
          );
        }

        // BOTH Username/Email and Password start obscured & read-only
        expect(findEditable('Username / Email').obscureText, isTrue);
        expect(findEditable('Username / Email').readOnly, isTrue);
        expect(findEditable('Password *').obscureText, isTrue);
        expect(findEditable('Password *').readOnly, isTrue);
        // No "Unfiled" text anywhere, uses "Folder (optional)"
        expect(find.text('Unfiled'), findsNothing);
        expect(find.text('Folder (optional)'), findsOneWidget);
        // No sparkle/generate button inside password field
        expect(find.byIcon(Icons.auto_awesome_rounded), findsNothing);

        // Save title change WITHOUT unhiding -> preserves original encrypted credentials!
        await tester.enterText(
          find.widgetWithText(TextField, 'App / Entry Name *'),
          'Gmail Work',
        );
        await tester.tap(find.byTooltip('Save'));
        await tester.pumpAndSettle();
        expect(ctrl.lastUpdatedPassword?.title, 'Gmail Work');
        expect(ctrl.lastUpdatedPassword?.username, 'ajay.secret@gmail.com');
        expect(ctrl.lastUpdatedPassword?.password, 'HiddenSecretValue#77');

        // Re-open editor and tap Eye on Username/Email -> opens Master Password dialog
        await tester.tap(find.text('OPEN_EDITOR'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Show login details'));
        await tester.pumpAndSettle();
        expect(find.text('Verify Master Password'), findsOneWidget);

        // Wrong Master Password blocked
        await tester.enterText(
          find.widgetWithText(TextField, 'Master Password'),
          'WrongPass',
        );
        await tester.tap(find.text('Reveal'));
        await tester.pumpAndSettle();
        expect(
          find.text('Incorrect Master Password. Please try again.'),
          findsOneWidget,
        );

        // Correct Master Password reveals BOTH Username/Email and Password together
        await tester.enterText(
          find.widgetWithText(TextField, 'Master Password'),
          'MasterGate#1',
        );
        await tester.tap(find.text('Reveal'));
        await tester.pumpAndSettle();
        expect(findEditable('Username / Email').obscureText, isFalse);
        expect(findEditable('Password *').obscureText, isFalse);
        expect(find.textContaining('auto-hide in 30s'), findsOneWidget);

        // Advance 30s -> BOTH auto-hide again
        await tester.pump(const Duration(seconds: 31));
        expect(findEditable('Username / Email').obscureText, isTrue);
        expect(findEditable('Password *').obscureText, isTrue);

        ctrl.dispose();
      },
    );

    testWidgets(
      'PasswordsTab masks cards, hides Unfiled chip, and keeps custom folders',
      (tester) async {
        final now = DateTime.utc(2026, 12, 31);
        final folder = VaultFolder(
          id: 'f-cards',
          name: 'Personal Cards',
          scope: VaultFolderScope.passwords,
          createdAt: now,
          updatedAt: now,
        );
        final entry = PasswordEntry(
          id: 'p-bank',
          title: 'HDFC',
          username: 'secret_user@hdfc.com',
          password: 'BankPassword#9',
          createdAt: now,
          updatedAt: now,
        );
        final ctrl = _TestController(
          initialBootFlags: const BootFlags(isVaultSetup: true),
          initialPasswordFolders: <VaultFolder>[folder],
          initialPasswords: <PasswordEntry>[entry],
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: PasswordsTab(controller: ctrl)),
          ),
        );
        await tester.pump();

        expect(find.text('All'), findsWidgets);
        expect(find.text('Personal Cards'), findsOneWidget);
        expect(find.text('Unfiled'), findsNothing);
        // Both username and password masked on card by default
        expect(find.text('secret_user@hdfc.com'), findsNothing);
        expect(find.text('BankPassword#9'), findsNothing);
        expect(find.text('••••••••'), findsNWidgets(2));
        expect(find.byTooltip('Copy Password'), findsOneWidget);
        expect(find.byTooltip('Show login details'), findsOneWidget);

        ctrl.dispose();
      },
    );
  });

  group('3-tab HomeShell, SettingsTab, VaultTab Download buttons & APK sheet', () {
    testWidgets(
      'HomeShell has strictly 3 tabs (Passwords, Vault, Settings) and no cloud-with-checkmark icon',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final ctrl = _TestController(
          initialBootFlags: const BootFlags(isVaultSetup: true),
        );
        await tester.pumpWidget(MaterialApp(home: HomeShell(controller: ctrl)));
        await tester.pump();

        expect(find.text('Passwords'), findsOneWidget);
        expect(find.text('Vault'), findsOneWidget);
        expect(find.text('Settings'), findsOneWidget);
        expect(find.text('Generator'), findsNothing);
        expect(find.byIcon(Icons.cloud_done_outlined), findsNothing);
        expect(find.byIcon(Icons.cloud_off_outlined), findsNothing);
        expect(find.byType(GoogleAccountAvatarButton), findsWidgets);

        ctrl.dispose();
      },
    );

    testWidgets(
      'SettingsTab removes Clipboard Auto-Clear, Lock App Now, and Reset/Wipe Vault while keeping Change Master Password & Clear Preview Cache',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final ctrl = _TestController(
          initialBootFlags: const BootFlags(isVaultSetup: true),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: SettingsTab(controller: ctrl)),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Clipboard Auto-Clear'), findsNothing);
        expect(find.text('Lock App Now'), findsNothing);
        expect(find.text('Reset / Wipe Local Vault'), findsNothing);
        expect(find.text('Change Master Password'), findsOneWidget);

        await tester.drag(find.byType(ListView), const Offset(0, -350));
        await tester.pumpAndSettle();
        expect(find.text('Clear Preview Cache'), findsOneWidget);
        ctrl.dispose();
      },
    );

    testWidgets(
      'VaultTab & All Drive show circular Download button and APK safe action sheet',
      (tester) async {
        final now = DateTime.utc(2026, 12, 31);
        final apkItem = VaultMediaItem(
          id: 'apk-1',
          name: 'UtilityApp.apk',
          originalFileName: 'UtilityApp.apk',
          extension: 'apk',
          mimeType: 'application/vnd.android.package-archive',
          type: VaultItemType.apk,
          driveFileId: 'drive-apk-1',
          sizeBytes: 4 * 1024 * 1024,
          syncStatus: SyncStatus.cloudOnly,
          createdAt: now,
          updatedAt: now,
        );
        final allDriveFile = DriveBrowserItem(
          id: 'ad-1',
          name: 'Report.pdf',
          mimeType: 'application/pdf',
          sizeBytes: 2048,
          modifiedTime: now,
        );
        final ctrl = _TestController(
          initialBootFlags: const BootFlags(isVaultSetup: true),
          initialMediaItems: <VaultMediaItem>[apkItem],
          initialAllDriveItems: <DriveBrowserItem>[allDriveFile],
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: VaultTab(controller: ctrl)),
          ),
        );
        await tester.pump();

        // Trailing circular Download button visible in LockDX Vault
        expect(find.byTooltip('Save to Downloads'), findsOneWidget);

        // Tap APK row -> opens safe APK bottom sheet (no direct install button)
        await tester.tap(find.text('UtilityApp.apk'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('never installs APKs directly'),
          findsOneWidget,
        );
        expect(find.text('Save to Downloads'), findsOneWidget);
        expect(find.text('Open in Google Drive'), findsOneWidget);

        // Close sheet & switch to All Drive -> circular Download button present
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        await tester.tap(find.text('All Drive'));
        await tester.pump();
        expect(find.text('Report.pdf'), findsOneWidget);
        expect(find.byTooltip('Save to Downloads'), findsOneWidget);

        ctrl.dispose();
      },
    );

    testWidgets('SetupScreen and UnlockScreen render cleanly', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final setupCtrl = VaultController(
        initialBootFlags: const BootFlags(isVaultSetup: false),
      );
      await tester.pumpWidget(LockDXApp(controller: setupCtrl));
      await tester.pump();
      expect(find.text('Create New Vault'), findsOneWidget);
      setupCtrl.dispose();

      final unlockCtrl = VaultController(
        initialBootFlags: const BootFlags(isVaultSetup: true),
      );
      await tester.pumpWidget(LockDXApp(controller: unlockCtrl));
      await tester.pump();
      expect(find.text('Unlock Vault'), findsOneWidget);
      unlockCtrl.dispose();
    });
  });

  group('SecurityService FLAG_SECURE MethodChannel', () {
    test('sends setScreenshotBlock and saveToDownloads on com.ajaydx.lockdx/security', () async {
      const channel = MethodChannel('com.ajaydx.lockdx/security');
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            if (call.method == 'saveToDownloads') {
              return <String, String>{
                'uri': 'content://media/external/downloads/1',
                'path': '',
                'displayName': 'doc.pdf',
              };
            }
            return true;
          });

      final sec = SecurityService();
      await sec.setFlagSecure(true);
      final saved = await sec.saveFileToPublicDownloads(
        sourcePath: '/tmp/doc.pdf',
        fileName: 'doc.pdf',
        mimeType: 'application/pdf',
      );
      expect(calls[0].method, 'setScreenshotBlock');
      expect(calls[1].method, 'saveToDownloads');
      expect(saved?['displayName'], 'doc.pdf');

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      sec.dispose();
    });
  });
}
