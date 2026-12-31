import '../models/vault_models.dart';

/// Centralized English & Hindi (Devanagari) UI strings for LockDX.
/// Strictly Face Lock + Master Password terminology (zero fingerprint labels).
class AppStrings {
  const AppStrings(this.language);

  final AppLanguage language;
  bool get isHi => language == AppLanguage.hi;

  String t(String en, String hi) => isHi ? hi : en;

  // Brand & Common
  String get appName => 'LockDX';
  String get cancel => t('Cancel', 'रद्द करें');
  String get save => t('Save', 'सेव करें');
  String get create => t('Create', 'बनाएं');
  String get rename => t('Rename', 'नाम बदलें');
  String get move => t('Move', 'मूव करें');
  String get moveToFolder => t('Move to Folder', 'फ़ोल्डर में मूव करें');
  String get edit => t('Edit', 'एडिट');
  String get delete => t('Delete', 'डिलीट');
  String get deleteToBin => t('Delete to Bin', 'Recycle Bin में भेजें');
  String get restore => t('Restore', 'रीस्टोर');
  String get deleteForever => t('Delete Forever', 'हमेशा के लिए हटाएं');
  String get confirm => t('Confirm', 'पुष्टि करें');
  String get ok => t('OK', 'ठीक है');
  String get close => t('Close', 'बंद करें');
  String get search => t('Search', 'खोजें');
  String get all => t('All', 'सभी');
  String get unfiled => t('Unfiled', 'बिना फ़ोल्डर');
  String get copy => t('Copy', 'कॉपी');
  String get copied => t('Copied', 'कॉपी हो गया');
  String get clear => t('Clear', 'साफ़ करें');
  String get retry => t('Retry', 'फिर प्रयास करें');
  String get skip => t('Skip', 'छोड़ें');
  String get loading => t('Please wait...', 'कृपया प्रतीक्षा करें...');

  // Tabs
  String get tabPasswords => t('Passwords', 'पासवर्ड');
  String get tabVault => t('Vault', 'Vault');
  String get tabGenerator => t('Generator', 'जनरेटर');
  String get tabSettings => t('Settings', 'सेटिंग्स');

  // Theme Modes
  String get themeDark => t('Dark', 'डार्क');
  String get themeLight => t('Light', 'लाइट');
  String get themeSystem => t('System', 'सिस्टम');
  String get switchThemeTooltip =>
      t('Switch Dark / Light theme', 'डार्क / लाइट थीम बदलें');

  // Onboarding / Setup / Restore
  String get welcomeSubtitle => t(
    'Encrypted passwords in hidden Drive App Data.\nUnencrypted files in your visible Drive Vault.',
    'एन्क्रिप्टेड पासवर्ड छिपे Drive App Data में।\nसामान्य फ़ाइलें आपके visible Drive Vault में।',
  );
  String get createNewVault => t('Create New Vault', 'नया Vault बनाएं');
  String get restoreFromDrive => t(
    'Restore from Google Drive (Optional)',
    'Google Drive Sign-In से Restore (Optional)',
  );
  String get restoreFromBackupFile =>
      t('Restore from Backup File', 'Backup File से Restore करें');
  String get restoreFileSubtitle => t(
    'Pick your encrypted .lockdx file from Google Drive app or phone storage and enter your Master Password.',
    'Google Drive ऐप या फ़ोन से अपनी एन्क्रिप्टेड .lockdx फ़ाइल चुनें और Master Password डालें।',
  );
  String get backupToDriveNoLogin => t(
    'Backup to Google Drive (No Login)',
    'Google Drive में Backup (बिना Login)',
  );
  String get backupToDriveSubtitle => t(
    'Creates one AES-256-GCM encrypted .lockdx file. Save it directly to Google Drive in 1 tap — zero Cloud Console needed.',
    'एक एन्क्रिप्टेड .lockdx फ़ाइल बनाता है। 1 टैप में सीधे Google Drive ऐप में सेव करें — कोई Login या setup नहीं।',
  );
  String get shareToDriveApp => t(
    'Share / Save to Google Drive App',
    'Google Drive ऐप में शेयर / सेव करें',
  );
  String get saveToFiles =>
      t('Save to Files / Downloads', 'Files / Downloads में सेव करें');
  String get optionalAdvancedSync => t(
    'Google Sign-In Sync — Optional (Advanced)',
    'Google Sign-In Sync — Optional (Advanced)',
  );
  String get optionalAdvancedHint => t(
    'Not required for backup. Use this only if you configured Google Cloud Console OAuth.',
    'बैकअप के लिए यह ज़रूरी नहीं है। केवल Google Cloud Console setup होने पर ही इसका उपयोग करें।',
  );
  String get backupCreatedMsg => t(
    'Encrypted .lockdx backup created.',
    'एन्क्रिप्टेड .lockdx बैकअप बन गया।',
  );
  String get invalidBackupFile => t(
    'Invalid backup file. Please choose a valid .lockdx file created by LockDX.',
    'गलत बैकअप फ़ाइल। कृपया LockDX की सही .lockdx फ़ाइल चुनें।',
  );
  String get backupRestoreSuccess =>
      t('Backup restored successfully!', 'बैकअप सफलतापूर्वक Restore हो गया!');
  String get createMasterPassword =>
      t('Create Master Password', 'Master Password बनाएं');
  String get masterPasswordLabel => t('Master Password', 'Master Password');
  String get confirmPasswordLabel =>
      t('Confirm Master Password', 'Master Password दोबारा लिखें');
  String get masterPasswordHint =>
      t('At least 8 characters', 'कम से कम 8 अक्षर');
  String get passwordsDoNotMatch =>
      t('Passwords do not match.', 'दोनों पासवर्ड मेल नहीं खा रहे।');
  String get passwordTooShort => t(
    'Use at least 8 characters for your Master Password.',
    'Master Password में कम से कम 8 अक्षर रखें।',
  );
  String get masterPasswordWarningTitle =>
      t('Important Recovery Warning', 'महत्वपूर्ण चेतावनी');
  String get masterPasswordWarningBody => t(
    'If you forget your Master Password, your encrypted password backups cannot be recovered. Unencrypted Documents, Photos, and Videos in Google Drive > LockDX Vault always remain readable directly in Google Drive.',
    'अगर आप Master Password भूल जाते हैं, तो आपके एन्क्रिप्टेड पासवर्ड बैकअप वापस नहीं पाए जा सकते। Google Drive > LockDX Vault में रखे अनएन्क्रिप्टेड Documents, Photos और Videos हमेशा सीधे Drive में खुलते रहेंगे।',
  );
  String get setupEnableFace =>
      t('Enable Face Lock if supported', 'सपोर्ट होने पर Face Lock चालू करें');
  String get setupDone =>
      t('Vault Created & Unlocked', 'Vault बन गया और खुल गया');
  String get restoreSubtitle => t(
    'Sign in with Google, fetch your encrypted password backup, then enter your existing Master Password.',
    'Google से Sign In करें, एन्क्रिप्टेड बैकअप लाएं, फिर अपना पुराना Master Password डालें।',
  );
  String get signInWithGoogle =>
      t('Sign In with Google', 'Google से Sign In करें');
  String get noBackupFound => t(
    'No encrypted LockDX backup found in Google Drive app data for this account.',
    'इस Google खाते में कोई LockDX एन्क्रिप्टेड बैकअप नहीं मिला।',
  );
  String get restoreSuccess => t(
    'Vault restored from Google Drive.',
    'Google Drive से Vault restore हो गया।',
  );

  // Unlock Screen & Face Lock (NO fingerprint wording)
  String get unlockTitle => t('Unlock LockDX', 'LockDX अनलॉक करें');
  String get unlockSubtitle => t(
    'Enter your Master Password to decrypt your passwords.',
    'पासवर्ड डिक्रिप्ट करने के लिए अपना Master Password डालें।',
  );
  String get unlockButton => t('Unlock Vault', 'Vault अनलॉक करें');
  String get unlocking => t('Unlocking...', 'अनलॉक हो रहा है...');
  String get wrongMasterPassword => t(
    'Incorrect Master Password. Please try again.',
    'गलत Master Password। कृपया फिर प्रयास करें।',
  );
  String get unlockWithFace => t('Unlock with Face', 'Face से अनलॉक करें');
  String get faceLockTitle => t('Face Lock', 'Face Lock');
  String get faceLockPromptReason => t(
    'Look at your device to unlock LockDX',
    'LockDX खोलने के लिए कैमरे की ओर देखें',
  );
  String get faceLockHint =>
      t('Verify with Face Lock', 'Face Lock से पुष्टि करें');
  String get faceLockCanceled => t(
    'Face Lock canceled. Enter your Master Password.',
    'Face Lock रद्द हुआ। अपना Master Password डालें।',
  );
  String get faceLockFailed => t(
    'Face Lock could not verify. Enter your Master Password.',
    'Face Lock सत्यापित नहीं हो सका। Master Password डालें।',
  );
  String get faceLockUnavailable => t(
    'Face Lock is not available on this device. Use your Master Password.',
    'इस फ़ोन में Face Lock उपलब्ध नहीं है। Master Password का उपयोग करें।',
  );
  String get faceLockNotEnrolled => t(
    'No face data is enrolled in phone Settings. Use your Master Password.',
    'फ़ोन Settings में Face Lock सेट नहीं है। Master Password का उपयोग करें।',
  );
  String get faceLockLockedOut => t(
    'Face Lock is temporarily locked. Use your Master Password.',
    'Face Lock अस्थायी रूप से लॉक है। Master Password का उपयोग करें।',
  );
  String get faceLockOsRestricted => t(
    'Android/HyperOS limits 2D Face Unlock to the system lock screen on this device. Please use your Master Password.',
    'इस फ़ोन में Android/HyperOS 2D Face Unlock को केवल सिस्टम लॉक स्क्रीन तक सीमित रखता है। कृपया Master Password डालें।',
  );
  String get faceLockEnabledMsg => t(
    'Face Lock enabled using Android Keystore.',
    'Android Keystore के साथ Face Lock चालू हो गया।',
  );
  String get faceLockDisabledMsg => t(
    'Face Lock disabled and cached key wiped.',
    'Face Lock बंद किया गया और Key हटा दी गई।',
  );
  String get verifyPasswordToEnableFace => t(
    'Verify your Master Password to enable Face Lock',
    'Face Lock चालू करने के लिए Master Password डालें',
  );

  // Sync Status
  String get syncNow => t('Sync Now', 'अभी Sync करें');
  String get syncing => t('Syncing...', 'Sync हो रहा है...');
  String get synced => t('Synced', 'Synced');
  String get pendingUpload => t('Pending Upload', 'अपलोड बाकी');
  String get localOnly => t('Local Only', 'सिर्फ़ फ़ोन में');
  String get cloudOnly => t('Drive Only', 'सिर्फ़ Drive में');
  String get syncError => t('Sync Error', 'Sync त्रुटि');
  String get neverSynced => t('Not synced yet', 'अभी तक Sync नहीं हुआ');
  String get lastSyncedLabel => t('Last synced', 'आख़िरी Sync');
  String get syncSkippedRecent => t(
    'Already synced less than 5 minutes ago.',
    '5 मिनट से कम पहले Sync हो चुका है।',
  );
  String get syncSuccess => t('Sync completed.', 'Sync पूरा हो गया।');
  String get syncPendingMedia =>
      t('Sync Pending Media', 'बाकी मीडिया अपलोड करें');
  String get wifiOnlyWarning => t(
    'Wi-Fi Only is ON for media uploads. Connect to Wi-Fi or turn it off in Settings.',
    'मीडिया अपलोड के लिए Wi-Fi Only चालू है। Wi-Fi से जुड़ें या Settings में बंद करें।',
  );

  // Passwords Screen
  String get searchPasswordsHint =>
      t('Search apps, usernames, URLs...', 'ऐप, यूज़रनेम या URL खोजें...');
  String get pinnedFavorites => t('Pinned Favorites', 'पिन किए गए');
  String get allPasswords => t('All Passwords', 'सभी पासवर्ड');
  String get noPasswordsYet =>
      t('No passwords saved yet', 'अभी कोई पासवर्ड सेव नहीं है');
  String get noPasswordsHint => t(
    'Tap + to save your first login or import from Chrome CSV in Settings.',
    'पहला पासवर्ड जोड़ने के लिए + दबाएं या Settings से Chrome CSV इम्पोर्ट करें।',
  );
  String get addPassword => t('Add Password', 'पासवर्ड जोड़ें');
  String get editPassword => t('Edit Password', 'पासवर्ड एडिट करें');
  String get entryNameLabel => t('App / Entry Name *', 'ऐप / एंट्री का नाम *');
  String get entryNameRequired => t(
    'Please enter an app or entry name.',
    'कृपया ऐप या एंट्री का नाम लिखें।',
  );
  String get urlLabel => t('Website / URL', 'वेबसाइट / URL');
  String get usernameLabel => t('Username / Email', 'यूज़रनेम / ईमेल');
  String get passwordLabel => t('Password *', 'पासवर्ड *');
  String get passwordRequired =>
      t('Please enter a password.', 'कृपया पासवर्ड लिखें।');
  String get notesLabel => t('Notes (Encrypted)', 'नोट्स (एन्क्रिप्टेड)');
  String get categoryLabel => t('Category', 'कैटेगरी');
  String get folderLabel => t('Folder', 'फ़ोल्डर');
  String get favoritePin => t('Pin as Favorite', 'फ़ेवरिट पिन करें');
  String get pin => t('Pin', 'पिन');
  String get unpin => t('Unpin', 'अनपिन');
  String get generate => t('Generate', 'जनरेट करें');
  String get copyUsername => t('Copy Username', 'यूज़रनेम कॉपी करें');
  String get copyPassword => t('Copy Password', 'पासवर्ड कॉपी करें');
  String get usernameCopied => t('Username copied', 'यूज़रनेम कॉपी हुआ');
  String get passwordCopied => t(
    'Password copied (auto-clear active)',
    'पासवर्ड कॉपी हुआ (ऑटो-क्लियर चालू)',
  );
  String get movedToBin =>
      t('Moved to Recycle Bin', 'Recycle Bin में भेजा गया');

  // Vault Screen
  String get vaultBannerTitle => t(
    'Saved unencrypted in Google Drive > LockDX Vault',
    'Google Drive > LockDX Vault में अनएन्क्रिप्टेड सेव होता है',
  );
  String get vaultBannerSubtitle => t(
    'Open files anytime directly in Google Drive without LockDX.',
    'LockDX के बिना भी Google Drive से फ़ाइलें सीधे खोल सकते हैं।',
  );
  String get openDriveFolder => t('Open Drive Folder', 'Drive फ़ोल्डर खोलें');
  String get openInDrive => t('Open in Google Drive', 'Google Drive में खोलें');
  String get uploadToDrive => t('Upload to Drive', 'Drive पर अपलोड करें');
  String get downloadFromDrive => t('Download', 'डाउनलोड');
  String get removeLocalCopy => t('Remove Local Copy', 'फ़ोन कॉपी हटाएं');
  String get importFile => t('Import File', 'फ़ाइल जोड़ें');
  String get pickDocument =>
      t('Document (PDF, DOC, etc.)', 'दस्तावेज़ (PDF, DOC आदि)');
  String get pickPhoto => t('Photo', 'फ़ोटो');
  String get pickVideo => t('Video', 'वीडियो');
  String get pickAnyFile =>
      t('Any File (APK, ZIP, MP3, etc.)', 'कोई भी फ़ाइल (APK, ZIP, MP3 आदि)');
  String get anyFile => t('Any File', 'कोई भी फ़ाइल');
  String get documents => t('Documents', 'Documents');
  String get photos => t('Photos', 'Photos');
  String get videos => t('Videos', 'Videos');
  String get apks => t('APKs', 'APKs');
  String get otherFiles => t('Other Files', 'Other Files');
  String get saveToDownloads =>
      t('Save to Downloads', 'Downloads में सेव करें');
  String get savedToLocation =>
      t('File saved successfully.', 'फ़ाइल सफलतापूर्वक सेव हो गई।');
  String get shareFile => t('Share', 'शेयर करें');
  String get displayNameLabel => t('Display Name', 'दिखने वाला नाम');
  String get extensionPreservedHint => t(
    'File extension will be preserved automatically.',
    'फ़ाइल एक्सटेंशन अपने-आप सुरक्षित रहेगा।',
  );
  String get noVaultItems =>
      t('No Vault files yet', 'Vault में अभी कोई फ़ाइल नहीं है');
  String get noVaultItemsHint => t(
    'Import Documents (<=5 MB auto-sync), Photos, Videos, APKs, or any file. Files stay normal & readable in Google Drive.',
    'Documents (<=5 MB ऑटो-सिंक), Photos, Videos, APKs या कोई भी फ़ाइल जोड़ें। फ़ाइलें Google Drive में सामान्य रहती हैं।',
  );
  String get fileTooLarge => t(
    'Single files over 500 MB are not supported.',
    '500 MB से बड़ी फ़ाइल समर्थित नहीं है।',
  );
  String get autoSyncDocBadge => t('Auto-sync <= 5 MB', 'ऑटो-सिंक <= 5 MB');
  String get manualSyncBadge => t('Manual Sync', 'मैन्युअल Sync');
  String get apkSafeHint => t(
    'For safety, LockDX never installs APKs directly. Save to Downloads or open in Google Drive, then install from Files.',
    'सुरक्षा के लिए LockDX सीधे APK इंस्टॉल नहीं करता। Downloads में सेव करें या Google Drive में खोलकर Files से इंस्टॉल करें।',
  );
  String get photosPickerNote => t(
    'Google Photos library items do not appear automatically. Pick photos or videos here to save them in LockDX Vault.',
    'Google Photos की फ़ोटो अपने-आप नहीं आतीं। LockDX Vault में सेव करने के लिए यहीं से फ़ोटो/वीडियो चुनकर अपलोड करें।',
  );
  String uploadingPercent(int pct) => t('Uploading $pct%', 'अपलोड $pct%');
  String downloadingPercent(int pct) => t('Downloading $pct%', 'डाउनलोड $pct%');
  String vaultTypeLabel(VaultItemType type) {
    switch (type) {
      case VaultItemType.document:
        return documents;
      case VaultItemType.photo:
        return photos;
      case VaultItemType.video:
        return videos;
      case VaultItemType.apk:
        return apks;
      case VaultItemType.other:
        return otherFiles;
    }
  }

  // Folders
  String get manageFolders => t('Manage Folders', 'फ़ोल्डर मैनेज करें');
  String get newFolder => t('New Folder', 'नया फ़ोल्डर');
  String get folderNameLabel => t('Folder Name', 'फ़ोल्डर का नाम');
  String get renameFolder => t('Rename Folder', 'फ़ोल्डर का नाम बदलें');
  String get deleteFolder => t('Delete Folder', 'फ़ोल्डर हटाएं');
  String get deleteFolderConfirm => t(
    'Choose what to do with items inside this folder:',
    'इस फ़ोल्डर के आइटम के साथ क्या करना है चुनें:',
  );
  String get moveItemsToUnfiled => t(
    'Move items to Unfiled / Root (Safe)',
    'आइटम Unfiled / Root में रखें (सुरक्षित)',
  );
  String get moveItemsToBin =>
      t('Also move items to Recycle Bin', 'आइटम Recycle Bin में भी भेजें');
  String get passwordFolders =>
      t('Password Folders (Encrypted)', 'पासवर्ड फ़ोल्डर (एन्क्रिप्टेड)');
  String get vaultFolders =>
      t('Vault Folders (Drive Folders)', 'Vault फ़ोल्डर (Drive फ़ोल्डर)');
  String get folderEmpty =>
      t('No custom folders yet.', 'अभी कोई कस्टम फ़ोल्डर नहीं है।');

  // Generator
  String get generatorTitle => t('Password Generator', 'पासवर्ड जनरेटर');
  String get lengthLabel => t('Length', 'लंबाई');
  String get uppercase => t('Uppercase (A-Z)', 'बड़े अक्षर (A-Z)');
  String get lowercase => t('Lowercase (a-z)', 'छोटे अक्षर (a-z)');
  String get numbers => t('Numbers (0-9)', 'संख्या (0-9)');
  String get symbols => t('Symbols (!@#\$)', 'चिह्न (!@#\$)');
  String get excludeAmbiguous => t(
    'Exclude Ambiguous (0, O, 1, l, I)',
    'उलझाने वाले अक्षर हटाएं (0, O, 1, l, I)',
  );
  String get regenerate => t('Regenerate', 'नया बनाएं');
  String get usePassword => t('Use Password', 'पासवर्ड उपयोग करें');
  String get strengthWeak => t('Weak', 'कमज़ोर');
  String get strengthFair => t('Fair', 'ठीक');
  String get strengthGood => t('Good', 'अच्छा');
  String get strengthStrong => t('Strong', 'मज़बूत');
  String get strengthUltra => t('Ultra Strong', 'अति मज़बूत');

  // Settings
  String get sectionAccount =>
      t('Account & Google Drive', 'अकाउंट और Google Drive');
  String get notConnected =>
      t('Not signed in to Google Drive', 'Google Drive से Sign In नहीं है');
  String get signOut => t('Sign Out', 'Sign Out करें');
  String get wifiOnlyMedia =>
      t('Wi-Fi Only for Media Uploads', 'मीडिया अपलोड केवल Wi-Fi पर');
  String get sectionSecurity => t('Security', 'सुरक्षा');
  String get appLockOnOpen => t('App Lock on Open', 'ऐप खोलने पर लॉक');
  String get appLockOffWarningTitle =>
      t('Disable App Lock?', 'App Lock बंद करें?');
  String get appLockOffWarningBody => t(
    'When App Lock on Open is OFF, LockDX opens straight to Home using a Keystore-wrapped local session key. Anyone with access to your unlocked phone could view your passwords.',
    'App Lock बंद रहने पर LockDX सीधे Home पर खुल जाएगा। जिसके पास आपका अनलॉक फ़ोन होगा वह पासवर्ड देख सकता है।',
  );
  String get faceLockSetting => t('Face Lock', 'Face Lock');
  String get faceAutoPromptSetting =>
      t('Auto-prompt Face Lock on Open', 'ऐप खुलते ही Face Lock पूछें');
  String get autoLockTimer => t('Auto-Lock Timer', 'ऑटो-लॉक टाइमर');
  String get screenshotBlock => t('Block Screenshots', 'स्क्रीनशॉट ब्लॉक करें');
  String get clipboardAutoClear =>
      t('Clipboard Auto-Clear', 'क्लिपबोर्ड ऑटो-क्लियर');
  String get changeMasterPassword =>
      t('Change Master Password', 'Master Password बदलें');
  String get currentPasswordLabel =>
      t('Current Master Password', 'वर्तमान Master Password');
  String get newPasswordLabel =>
      t('New Master Password', 'नया Master Password');
  String get passwordChangedMsg => t(
    'Master Password updated instantly without re-encrypting Vault media.',
    'Master Password तुरंत अपडेट हो गया (Vault मीडिया को दोबारा एन्क्रिप्ट नहीं करना पड़ा)।',
  );
  String get lockAppNow => t('Lock App Now', 'अभी ऐप लॉक करें');
  String get sectionData => t('Folders & Data', 'फ़ोल्डर और डेटा');
  String get csvImportTitle =>
      t('Import Chrome / Google CSV', 'Chrome / Google CSV इम्पोर्ट करें');
  String get recycleBin => t('Recycle Bin', 'Recycle Bin');
  String get sectionAppearance => t('Appearance & Language', 'थीम और भाषा');
  String get themeModeLabel => t('Theme Mode', 'थीम मोड');
  String get languageLabel => t('Language', 'भाषा');
  String get sectionAbout => t('About', 'परिचय');
  String get aboutSubtitle => t(
    'LockDX v1.0.0 • Split-security Google Drive vault (AES-256-GCM passwords + unencrypted Drive media).',
    'LockDX v1.0.0 • स्प्लिट-सिक्योरिटी Google Drive vault (AES-256-GCM पासवर्ड + सामान्य Drive मीडिया)।',
  );
  String get wipeVault =>
      t('Reset / Wipe Local Vault', 'लोकल Vault रीसेट करें');
  String get wipeVaultWarning => t(
    'This erases local encrypted cache and Keystore keys on this phone. Your Google Drive backup stays safe unless deleted separately.',
    'यह इस फ़ोन का लोकल कैश और Keystore keys हटा देगा। Google Drive बैकअप सुरक्षित रहेगा।',
  );

  // CSV Import
  String get csvWarningBanner => t(
    'After importing, delete the plaintext .csv file from your phone Downloads folder to keep passwords safe.',
    'इम्पोर्ट के बाद अपनी सुरक्षा के लिए Downloads फ़ोल्डर से plaintext .csv फ़ाइल तुरंत डिलीट कर दें।',
  );
  String get csvSelectFile => t('Choose .csv File', '.csv फ़ाइल चुनें');
  String get csvSkipDuplicates =>
      t('Skip duplicate entries', 'डुप्लीकेट एंट्री छोड़ें');
  String get csvImportButton => t('Import Selected', 'इम्पोर्ट करें');
  String get csvImportedCount =>
      t('Imported passwords', 'इम्पोर्ट हुए पासवर्ड');

  // Recycle Bin
  String get recycleBinEmpty =>
      t('Recycle Bin is empty', 'Recycle Bin खाली है');
  String get driveTrashNote => t(
    'Deleted Vault files move to Google Drive Trash and are auto-removed by Google after ~30 days.',
    'डिलीट की गई Vault फ़ाइलें Google Drive Trash में जाती हैं और ~30 दिनों बाद अपने-आप हट जाती हैं।',
  );

  // Auto-lock & Clipboard Labels
  String autoLockLabel(int seconds) {
    if (seconds == 0) {
      return t('Immediately on background', 'बैकग्राउंड पर तुरंत');
    }
    if (seconds < 60) return '${seconds}s';
    final mins = seconds ~/ 60;
    return '${mins}m';
  }

  String clipboardClearLabel(int seconds) {
    if (seconds == 0) return t('Off', 'बंद');
    return '${seconds}s';
  }

  String categoryLabelFor(PasswordCategory cat) {
    switch (cat) {
      case PasswordCategory.google:
        return t('Google', 'Google');
      case PasswordCategory.social:
        return t('Social', 'सोशल');
      case PasswordCategory.banking:
        return t('Banking', 'बैंकिंग');
      case PasswordCategory.work:
        return t('Work', 'वर्क');
      case PasswordCategory.shopping:
        return t('Shopping', 'शॉपिंग');
      case PasswordCategory.other:
        return t('Other', 'अन्य');
    }
  }

  String syncStatusLabel(SyncStatus status) {
    switch (status) {
      case SyncStatus.localOnly:
        return localOnly;
      case SyncStatus.pendingUpload:
        return pendingUpload;
      case SyncStatus.synced:
        return synced;
      case SyncStatus.cloudOnly:
        return cloudOnly;
      case SyncStatus.error:
        return syncError;
    }
  }
}
