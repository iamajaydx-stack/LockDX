import '../models/vault_models.dart';

/// Centralized English & Hindi (Devanagari) UI strings for LockDX.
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
  String get noFolderOption => t('None (no folder)', 'कोई फ़ोल्डर नहीं');
  String get edit => t('Edit', 'एडिट');
  String get delete => t('Delete', 'डिलीट');
  String get deleteToBin => t('Delete to Bin', 'Recycle Bin में भेजें');
  String get restore => t('Restore', 'रीस्टोर');
  String get deleteForever => t('Delete Forever', 'हमेशा के लिए हटाएं');
  String get confirm => t('Confirm', 'पुष्टि करें');
  String get ok => t('OK', 'ठीक है');
  String get open => t('Open', 'खोलें');
  String get openWith => t('Open with...', 'दूसरे ऐप से खोलें...');
  String get close => t('Close', 'बंद करें');
  String get search => t('Search', 'खोजें');
  String get all => t('All', 'सभी');
  String get copy => t('Copy', 'कॉपी');
  String get copyAll => t('Copy All', 'सभी कॉपी करें');
  String get copied => t('Copied', 'कॉपी हो गया');
  String get clear => t('Clear', 'साफ़ करें');
  String get retry => t('Retry', 'फिर प्रयास करें');
  String get loadMore => t('Load More', 'और लोड करें');
  String get loading => t('Please wait...', 'कृपया प्रतीक्षा करें...');

  // Tabs (strictly 3 tabs)
  String get tabPasswords => t('Passwords', 'पासवर्ड');
  String get tabVault => t('Vault', 'Vault');
  String get tabSettings => t('Settings', 'सेटिंग्स');

  // Theme Modes
  String get themeDark => t('Dark', 'डार्क');
  String get themeLight => t('Light', 'लाइट');
  String get themeSystem => t('System', 'सिस्टम');
  String get switchThemeTooltip =>
      t('Switch Dark / Light theme', 'डार्क / लाइट थीम बदलें');

  // Setup / Onboarding
  String get welcomeSubtitle => t(
    'Encrypted passwords in hidden Drive App Data.\nUnencrypted files in your visible Drive Vault.',
    'एन्क्रिप्टेड पासवर्ड छिपे Drive App Data में।\nसामान्य फ़ाइलें आपके visible Drive Vault में।',
  );
  String get createNewVault => t('Create New Vault', 'नया Vault बनाएं');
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
    'If you forget your Master Password, your encrypted password backups cannot be recovered. Unencrypted Documents, Photos, Videos, APKs, and Other Files in Google Drive > LockDX Vault always remain readable directly in Google Drive.',
    'अगर आप Master Password भूल जाते हैं, तो आपके एन्क्रिप्टेड पासवर्ड वापस नहीं पाए जा सकते। Google Drive > LockDX Vault में रखे Documents, Photos, Videos, APKs व अन्य फ़ाइलें हमेशा सीधे Drive में खुलती रहेंगी।',
  );
  String get signInWithGoogle =>
      t('Sign In with Google', 'Google से Sign In करें');
  String get switchAccount => t('Switch Account', 'अकाउंट बदलें');

  // Unlock Screen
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

  // Linked Username/Email + Password Reveal Gate
  String get revealPasswordTitle =>
      t('Verify Master Password', 'Master Password सत्यापित करें');
  String get revealPasswordSubtitle => t(
    'Enter your app-open Master Password to reveal Username/Email and Password.',
    'यूज़रनेम/ईमेल और पासवर्ड देखने के लिए अपना Master Password डालें।',
  );
  String get revealButton => t('Reveal', 'दिखाएं');
  String get showCredentials => t('Show login details', 'लॉगिन विवरण दिखाएं');
  String get hideCredentials => t('Hide login details', 'लॉगिन विवरण छुपाएं');
  String get showPassword => t('Show password', 'पासवर्ड दिखाएं');
  String get hidePassword => t('Hide password', 'पासवर्ड छुपाएं');
  String get autoHideNote => t(
    'Username/Email and Password will auto-hide in 30s or when leaving this screen.',
    'यूज़रनेम/ईमेल और पासवर्ड 30 सेकंड बाद या स्क्रीन छोड़ने पर अपने-आप छुप जाएंगे।',
  );
  String get hiddenCredentialPlaceholder =>
      t('Tap eye icon to reveal', 'देखने के लिए आँख आइकन दबाएं');

  // Google Account & Sync
  String get googleAccount => t('Google Account', 'Google अकाउंट');
  String get driveStorage => t('Google Drive Storage', 'Google Drive स्टोरेज');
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
  String get tapToManageAccount => t(
    'Tap to view Drive quota, sync, or switch account',
    'Drive स्टोरेज, Sync या अकाउंट बदलने के लिए टैप करें',
  );
  String get notConnected =>
      t('Not signed in to Google Drive', 'Google Drive से Sign In नहीं है');
  String get signOut => t('Sign Out', 'Sign Out करें');
  String get driveErrorTitle => t('Google Drive Error', 'Google Drive त्रुटि');

  // Passwords Screen
  String get searchPasswordsHint =>
      t('Search apps, usernames, URLs...', 'ऐप, यूज़रनेम या URL खोजें...');
  String get pinnedFavorites => t('Pinned Favorites', 'पिन किए गए');
  String get allPasswords => t('All Passwords', 'सभी पासवर्ड');
  String get noPasswordsYet =>
      t('No passwords saved yet', 'अभी कोई पासवर्ड सेव नहीं है');
  String get noPasswordsHint => t(
    'Tap + to save your first login, or sign in with Google to load synced passwords.',
    'पहला पासवर्ड जोड़ने के लिए + दबाएं, या synced पासवर्ड देखने के लिए Google से Sign In करें।',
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
  String get folderOptionalLabel =>
      t('Folder (optional)', 'फ़ोल्डर (वैकल्पिक)');
  String get favoritePin => t('Pin as Favorite', 'फ़ेवरिट पिन करें');
  String get pin => t('Pin', 'पिन');
  String get unpin => t('Unpin', 'अनपिन');
  String get copyUsername => t('Copy Username', 'यूज़रनेम कॉपी करें');
  String get copyPassword => t('Copy Password', 'पासवर्ड कॉपी करें');
  String get usernameCopied => t('Username copied', 'यूज़रनेम कॉपी हुआ');
  String get passwordCopied => t('Password copied', 'पासवर्ड कॉपी हुआ');
  String get movedToBin =>
      t('Moved to Recycle Bin', 'Recycle Bin में भेजा गया');

  // Strength labels (kept for Add/Edit Password & Setup)
  String get strengthWeak => t('Weak', 'कमज़ोर');
  String get strengthFair => t('Fair', 'ठीक');
  String get strengthGood => t('Good', 'अच्छा');
  String get strengthStrong => t('Strong', 'मज़बूत');
  String get strengthUltra => t('Ultra Strong', 'अति मज़बूत');

  // Vault Screen
  String get vaultBannerTitle => t(
    'Saved unencrypted in Google Drive > LockDX Vault',
    'Google Drive > LockDX Vault में अनएन्क्रिप्टेड सेव होता है',
  );
  String get vaultBannerSubtitle => t(
    'Tap any file to preview inside LockDX, or download directly to your phone.',
    'किसी भी फ़ाइल को LockDX के अंदर देखने के लिए टैप करें या सीधे फ़ोन में डाउनलोड करें।',
  );
  String get lockdxVaultTab => t('LockDX Vault', 'LockDX Vault');
  String get allDriveTab => t('All Drive', 'All Drive');
  String get allDriveReadOnlyNote => t(
    'Read-only view of your regular Google Drive files.',
    'आपके सामान्य Google Drive फ़ाइलों का read-only व्यू।',
  );
  String get allDriveScopeHint => t(
    'To browse pre-existing Drive files, enable the drive.readonly scope in Google Cloud Console OAuth Consent Screen and tap Retry.',
    'पुरानी Drive फ़ाइलें देखने के लिए Google Cloud Console OAuth Consent Screen में drive.readonly scope चालू करें और Retry दबाएं।',
  );
  String get driveEmptyFolder =>
      t('This Drive folder is empty.', 'यह Drive फ़ोल्डर खाली है।');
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
  String get documents => t('Documents', 'Documents');
  String get photos => t('Photos', 'Photos');
  String get videos => t('Videos', 'Videos');
  String get apks => t('APKs', 'APKs');
  String get otherFiles => t('Other Files', 'Other Files');
  String get saveToDownloads =>
      t('Save to Downloads', 'Downloads में सेव करें');
  String savedToDownloads(String name) =>
      t('Saved to Downloads: $name', 'Downloads में सेव हुआ: $name');
  String get savedToLocation =>
      t('File saved successfully.', 'फ़ाइल सफलतापूर्वक सेव हो गई।');
  String get downloadFailed => t('Download failed.', 'डाउनलोड विफल रहा।');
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
    'For safety, LockDX never installs APKs directly. Save to Downloads, then install from your phone\'s Files app.',
    'सुरक्षा के लिए LockDX सीधे APK इंस्टॉल नहीं करता। Downloads में सेव करें, फिर फ़ोन के Files ऐप से इंस्टॉल करें।',
  );
  String get photosPickerNote => t(
    'Google Photos library items do not appear automatically. Pick photos or videos here to save them in LockDX Vault.',
    'Google Photos की फ़ोटो अपने-आप नहीं आतीं। LockDX Vault में सेव करने के लिए यहीं से फ़ोटो/वीडियो चुनकर अपलोड करें।',
  );
  String get noAppToOpen => t(
    'No app found to open this file. Try Share or Save to Downloads.',
    'यह फ़ाइल खोलने के लिए कोई ऐप नहीं मिला। शेयर करें या Downloads में सेव करें।',
  );
  String get textPreviewTruncated => t(
    'Large file (>2 MB): showing first 2 MB preview. Use Open with... for full file.',
    'बड़ी फ़ाइल (>2 MB): पहला 2 MB दिख रहा है। पूरी फ़ाइल के लिए "दूसरे ऐप से खोलें..." चुनें।',
  );
  String get videoFallbackHint => t(
    'If playback stutters, tap Open with... to play in VLC or MX Player.',
    'अगर वीडियो ठीक से न चले तो VLC या MX Player में चलाने के लिए "दूसरे ऐप से खोलें..." दबाएं।',
  );
  String uploadingPercent(int pct) => t('Uploading $pct%', 'अपलोड $pct%');
  String downloadingPercent(int pct) => t('Downloading $pct%', 'डाउनलोड $pct%');
  String get loadingPreview =>
      t('Preparing preview...', 'प्रीव्यू तैयार हो रहा है...');
  String get downloadCanceled =>
      t('Download canceled', 'डाउनलोड रद्द किया गया');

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
  String get keepItemsSafely => t(
    'Keep items safely (remove folder)',
    'आइटम सुरक्षित रखें (फ़ोल्डर हटाएं)',
  );
  String get moveItemsToBin =>
      t('Also move items to Recycle Bin', 'आइटम Recycle Bin में भी भेजें');
  String get passwordFolders =>
      t('Password Folders (Encrypted)', 'पासवर्ड फ़ोल्डर (एन्क्रिप्टेड)');
  String get vaultFolders =>
      t('Vault Folders (Drive Folders)', 'Vault फ़ोल्डर (Drive फ़ोल्डर)');
  String get folderEmpty =>
      t('No custom folders yet.', 'अभी कोई कस्टम फ़ोल्डर नहीं है।');

  // Settings
  String get sectionAccount =>
      t('Google Account & Sync', 'Google अकाउंट और Sync');
  String get wifiOnlyMedia =>
      t('Wi-Fi Only for Media Uploads', 'मीडिया अपलोड केवल Wi-Fi पर');
  String get sectionSecurity => t('Security', 'सुरक्षा');
  String get appLockOnOpen => t('App Lock on Open', 'ऐप खोलने पर लॉक');
  String get appLockOffWarningTitle =>
      t('Disable App Lock?', 'App Lock बंद करें?');
  String get appLockOffWarningBody => t(
    'When App Lock on Open is OFF, LockDX opens straight to Home using a Keystore-wrapped local session key. Anyone with access to your unlocked phone could open the app, though revealing saved login details still asks for your Master Password.',
    'App Lock बंद रहने पर LockDX सीधे Home पर खुल जाएगा। सेव किए गए लॉगिन विवरण देखने के लिए फिर भी Master Password मांगा जाएगा।',
  );
  String get autoLockTimer => t('Auto-Lock Timer', 'ऑटो-लॉक टाइमर');
  String get screenshotBlock => t('Block Screenshots', 'स्क्रीनशॉट ब्लॉक करें');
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
  String get sectionData => t('Folders & Data', 'फ़ोल्डर और डेटा');
  String get recycleBin => t('Recycle Bin', 'Recycle Bin');
  String get clearPreviewCache =>
      t('Clear Preview Cache', 'प्रीव्यू कैश साफ़ करें');
  String previewCacheSubtitle(String sizeLabel) => t(
    'Temporary Drive viewer cache ($sizeLabel, max 200 MB).',
    'अस्थायी Drive प्रीव्यू कैश ($sizeLabel, अधिकतम 200 MB)।',
  );
  String get previewCacheCleared =>
      t('Preview cache cleared.', 'प्रीव्यू कैश साफ़ हो गया।');
  String get sectionAppearance => t('Appearance & Language', 'थीम और भाषा');
  String get themeModeLabel => t('Theme Mode', 'थीम मोड');
  String get languageLabel => t('Language', 'भाषा');
  String get sectionAbout => t('About', 'परिचय');
  String get aboutSubtitle => t(
    'LockDX v1.3.0 • Split-security Google Drive vault (AES-256-GCM passwords + unencrypted Drive media).',
    'LockDX v1.3.0 • स्प्लिट-सिक्योरिटी Google Drive vault (AES-256-GCM पासवर्ड + सामान्य Drive मीडिया)।',
  );

  // Recycle Bin
  String get recycleBinEmpty =>
      t('Recycle Bin is empty', 'Recycle Bin खाली है');
  String get driveTrashNote => t(
    'Deleted Vault files move to Google Drive Trash and are auto-removed by Google after ~30 days.',
    'डिलीट की गई Vault फ़ाइलें Google Drive Trash में जाती हैं और ~30 दिनों बाद अपने-आप हट जाती हैं।',
  );

  // Auto-lock labels
  String autoLockLabel(int seconds) {
    if (seconds == 0) {
      return t('Immediately on background', 'बैकग्राउंड पर तुरंत');
    }
    if (seconds < 60) return '${seconds}s';
    final mins = seconds ~/ 60;
    return '${mins}m';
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
