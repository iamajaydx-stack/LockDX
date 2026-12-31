import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:lockdx/controllers/vault_controller.dart';
import 'package:lockdx/i18n/app_strings.dart';
import 'package:lockdx/main.dart';
import 'package:lockdx/models/vault_models.dart';
import 'package:lockdx/screens/settings_tab.dart';
import 'package:lockdx/services/backup_file_service.dart';
import 'package:lockdx/services/crypto_service.dart';
import 'package:lockdx/services/csv_import_service.dart';
import 'package:lockdx/services/google_drive_service.dart';
import 'package:lockdx/services/password_generator_service.dart';
import 'package:lockdx/services/security_service.dart';
import 'package:lockdx/services/sync_policy.dart';
import 'package:lockdx/services/vault_storage_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

      // Manual upload allowed for 120 MB APK on Wi-Fi, blocked on cellular when Wi-Fi Only ON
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
      // Over 500 MB rejected even on Wi-Fi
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

        // 5.3 MB file with 2 MB chunks -> 2 MB, 2 MB, 1.3 MB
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
        final opts = const PasswordGeneratorOptions(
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

  group('CsvImportService RFC-4180', () {
    final csv = CsvImportService();

    test('parses quoted fields, escaped quotes, embedded newlines, and detects duplicates', () {
      const sample =
          '\uFEFFName,URL,Username,Password,Note\r\n'
          '"Gmail, Work",https://mail.google.com,ajay@work.com,"Pass""Word!1","Line 1\nLine 2"\r\n'
          'Instagram,https://instagram.com,ajay_dx,Insta#2026,Main\r\n'
          'Instagram,https://www.instagram.com,ajay_dx,Insta#2026,Duplicate\r\n';

      final preview = csv.parseChromePasswordsCsv(
        rawCsv: sample,
        existingEntries: const <PasswordEntry>[],
        targetFolderId: 'folder-1',
      );

      expect(preview.hasError, isFalse);
      expect(preview.entries.length, 3);
      expect(preview.entries.first.title, 'Gmail, Work');
      expect(preview.entries.first.password, 'Pass"Word!1');
      expect(preview.entries.first.notes, 'Line 1\nLine 2');
      expect(preview.entries.first.folderId, 'folder-1');
      expect(preview.entries.first.category, PasswordCategory.google);
      expect(preview.duplicateCount, 1);
      expect(preview.uniqueCount, 2);
    });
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

  group('Localization (EN/HI) & zero fingerprint UI', () {
    test('AppStrings has zero fingerprint wording and complete APK/Vault labels', () {
      for (final lang in AppLanguage.values) {
        final s = AppStrings(lang);
        expect(s.apks, 'APKs');
        expect(s.otherFiles, 'Other Files');
        expect(s.fileTooLarge.contains('500 MB'), isTrue);
        expect(s.unlockWithFace.toLowerCase().contains('fingerprint'), isFalse);
        expect(s.faceLockTitle.toLowerCase().contains('fingerprint'), isFalse);
        expect(s.apkSafeHint.isNotEmpty, isTrue);
        expect(s.photosPickerNote.isNotEmpty, isTrue);
      }
      // Verify file also exists and contains no fingerprint references in lib/
      final dir = Directory('lib');
      if (dir.existsSync()) {
        for (final entity in dir.listSync(recursive: true)) {
          if (entity is File && entity.path.endsWith('.dart')) {
            final content = entity.readAsStringSync().toLowerCase();
            expect(
              content.contains('icons.fingerprint'),
              isFalse,
              reason: 'Found Icons.fingerprint in ${entity.path}',
            );
          }
        }
      }
    });
  });

  group(
    'Widget tests: Setup, Unlock (Face Lock only), and Dark/Light theme',
    () {
      testWidgets(
        'renders SetupScreen on fresh install and switches Dark/Light theme',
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
          expect(find.text('Restore from Backup File'), findsOneWidget);

          // Toggle Light Mode
          await ctrl.setThemeMode(AppThemeModePref.light);
          await tester.pump();
          expect(ctrl.bootFlags.themeMode, AppThemeModePref.light);

          // Toggle back to Dark Mode
          await ctrl.setThemeMode(AppThemeModePref.dark);
          await tester.pump();
          expect(ctrl.bootFlags.themeMode, AppThemeModePref.dark);
          ctrl.dispose();
        },
      );

      testWidgets(
        'renders UnlockScreen with Face Lock button and NO fingerprint text',
        (tester) async {
          SharedPreferences.setMockInitialValues(<String, Object>{});
          final ctrl = VaultController(
            initialBootFlags: const BootFlags(
              isVaultSetup: true,
              appLockEnabled: true,
              faceLockEnabled: true,
              faceAutoPrompt: false,
            ),
          );

          await tester.pumpWidget(LockDXApp(controller: ctrl));
          await tester.pump();

          expect(find.text('Unlock with Face'), findsOneWidget);
          expect(find.text('Unlock Vault'), findsOneWidget);
          expect(find.textContaining('Fingerprint'), findsNothing);
          expect(find.textContaining('fingerprint'), findsNothing);
          ctrl.dispose();
        },
      );

      testWidgets(
        'PasswordEntry & VaultFolder models round-trip JSON cleanly',
        (tester) async {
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
        },
      );
    },
  );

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

  group('No-Login Encrypted .lockdx Backup & Restore', () {
    test('exports encrypted .lockdx without plaintext leaks and parses back cleanly', () async {
      final crypto = CryptoService();
      const iters = 1000;
      final bundle = await crypto.createVaultCrypto(
        'BackupMaster#2026',
        iterations: iters,
        useIsolate: false,
      );
      final now = DateTime.utc(2026, 12, 31);
      final manifest = VaultManifest(
        saltBase64: bundle.saltBase64,
        pbkdf2Iterations: iters,
        wrappedDek: bundle.wrappedDek,
        verificationToken: bundle.verificationToken,
        updatedAt: now,
      );
      final entry = PasswordEntry(
        id: 'p-bak',
        title: 'SecretBankApp',
        username: 'ajay_secret',
        password: 'VeryPrivatePassword!42',
        createdAt: now,
        updatedAt: now,
      );
      final vaultFolder = VaultFolder(
        id: 'vf-1',
        name: 'PrivateIDs',
        scope: VaultFolderScope.vault,
        createdAt: now,
        updatedAt: now,
      );

      final rawBackup = await BackupFileService.buildEncryptedBackupJson(
        crypto: crypto,
        dek: bundle.dek,
        manifest: manifest,
        passwords: <PasswordEntry>[entry],
        passwordFolders: const <VaultFolder>[],
        vaultFolders: <VaultFolder>[vaultFolder],
        now: now,
        useIsolate: false,
      );

      // Verify zero plaintext leakage inside .lockdx file
      expect(rawBackup.contains('SecretBankApp'), isFalse);
      expect(rawBackup.contains('VeryPrivatePassword!42'), isFalse);
      expect(rawBackup.contains('PrivateIDs'), isFalse);

      // Parse & decrypt with right Master Password
      final parsed = BackupFileService.parseBackupJson(rawBackup);
      final dek = await crypto.unlockWithMasterPassword(
        masterPassword: 'BackupMaster#2026',
        saltBase64: parsed.manifest.saltBase64,
        iterations: parsed.manifest.pbkdf2Iterations,
        wrappedDek: parsed.manifest.wrappedDek,
        verificationToken: parsed.manifest.verificationToken,
        useIsolate: false,
      );
      final decrypted = await crypto.decryptJsonMap(
        parsed.encryptedPasswordsEnvelope,
        dek,
        useIsolate: false,
      );
      final payload = EncryptedVaultPayload.fromJson(decrypted);
      expect(payload.passwords.single.title, 'SecretBankApp');
      expect(payload.passwords.single.password, 'VeryPrivatePassword!42');

      final vfMap = await crypto.decryptJsonMap(
        parsed.encryptedVaultFoldersEnvelope!,
        dek,
        useIsolate: false,
      );
      expect((vfMap['vaultFolders'] as List<dynamic>).length, 1);

      // Invalid file rejected cleanly
      expect(
        () => BackupFileService.parseBackupJson('{"not":"lockdx"}'),
        throwsA(isA<InvalidBackupFileException>()),
      );
    });

    testWidgets(
      'SettingsTab displays No-Login Backup, Restore File, Optional Sign-In, and Block Screenshots OFF by default',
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

        expect(find.text('Backup to Google Drive (No Login)'), findsOneWidget);
        expect(find.text('Restore from Backup File'), findsOneWidget);
        expect(
          find.text('Google Sign-In Sync — Optional (Advanced)'),
          findsOneWidget,
        );
        // Scroll slightly to confirm Block Screenshots toggle is visible and OFF by default
        await tester.drag(find.byType(ListView), const Offset(0, -350));
        await tester.pump();
        expect(find.text('Block Screenshots'), findsOneWidget);
        expect(ctrl.bootFlags.screenshotBlockEnabled, isFalse);
        ctrl.dispose();
      },
    );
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
