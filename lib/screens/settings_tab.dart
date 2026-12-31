import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../controllers/vault_controller.dart';
import '../models/vault_models.dart';
import '../theme/app_theme.dart';
import '../widgets/ai_mix_widgets.dart';
import 'secondary_screens.dart';

class SettingsTab extends StatelessWidget {
  const SettingsTab({super.key, required this.controller});

  final VaultController controller;

  String _formatLastSync(DateTime? dt) {
    final s = controller.strings;
    if (dt == null) return s.neverSynced;
    final local = dt.toLocal();
    return '${s.lastSyncedLabel}: ${DateFormat('MMM d, h:mm a').format(local)}';
  }

  Future<void> _handleNoLoginBackup(BuildContext context) async {
    final s = controller.strings;
    final c = context.aiColors;
    try {
      final file = await controller.exportEncryptedBackupFile();
      final fileName = file.uri.pathSegments.isNotEmpty
          ? file.uri.pathSegments.last
          : 'LockDX-Backup.lockdx';
      if (!context.mounted) return;

      final action = await showModalBottomSheet<String>(
        context: context,
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  s.backupCreatedMsg,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  fileName,
                  style: TextStyle(
                    color: c.cyan,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  leading: Icon(Icons.share_rounded, color: c.cyan),
                  title: Text(
                    s.shareToDriveApp,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    s.t(
                      'Tap Google Drive in the share menu to save in 1 tap.',
                      'शेयर मेनू में Google Drive चुनकर 1 टैप में सेव करें।',
                    ),
                    style: const TextStyle(fontSize: 12),
                  ),
                  onTap: () => Navigator.of(ctx).pop('share'),
                ),
                ListTile(
                  leading: Icon(Icons.save_alt_rounded, color: c.purple),
                  title: Text(
                    s.saveToFiles,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  onTap: () => Navigator.of(ctx).pop('save'),
                ),
              ],
            ),
          ),
        ),
      );
      if (action == 'share') {
        await SharePlus.instance.share(
          ShareParams(
            files: <XFile>[
              XFile(
                file.path,
                name: fileName,
                mimeType: 'application/octet-stream',
              ),
            ],
            text: 'LockDX encrypted backup ($fileName)',
          ),
        );
      } else if (action == 'save') {
        if (FilePicker.supportsSaveFileFromStream) {
          final uri = await FilePicker.saveFileFromStream(
            fileName: fileName,
            mimeType: 'application/octet-stream',
            data: file.openRead().map(
              (chunk) => chunk is Uint8List ? chunk : Uint8List.fromList(chunk),
            ),
          );
          if (uri != null && context.mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(s.savedToLocation)));
          }
        } else {
          await SharePlus.instance.share(
            ShareParams(
              files: <XFile>[
                XFile(
                  file.path,
                  name: fileName,
                  mimeType: 'application/octet-stream',
                ),
              ],
            ),
          );
        }
      }
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _handleRestoreFromBackupFile(BuildContext context) async {
    final s = controller.strings;
    try {
      final picked = await FilePicker.pickFile(type: FileType.any);
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      final raw = utf8.decode(bytes, allowMalformed: true);
      final stageErr = controller.stageBackupFileForRestore(raw);
      if (stageErr != null) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(stageErr)));
        return;
      }

      if (!context.mounted) return;
      final passCtrl = TextEditingController();
      String? dialogErr;
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: Text(s.restoreFromBackupFile),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  s.restoreFileSubtitle,
                  style: const TextStyle(fontSize: 12.5),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: passCtrl,
                  obscureText: true,
                  autofocus: true,
                  decoration: InputDecoration(labelText: s.masterPasswordLabel),
                ),
                if (dialogErr != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    dialogErr!,
                    style: TextStyle(
                      color: ctx.aiColors.danger,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ],
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () {
                  controller.clearPendingBackupFile();
                  Navigator.of(ctx).pop();
                },
                child: Text(s.cancel),
              ),
              FilledButton(
                onPressed: controller.isBusy
                    ? null
                    : () async {
                        final err = await controller.completeRestoreFromFile(
                          passCtrl.text,
                        );
                        if (err != null) {
                          setDialogState(() => dialogErr = err);
                          return;
                        }
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(s.backupRestoreSuccess)),
                          );
                        }
                      },
                child: Text(s.restore),
              ),
            ],
          ),
        ),
      );
      passCtrl.dispose();
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _handleAppLockToggle(BuildContext context, bool enable) async {
    final s = controller.strings;
    if (!enable) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(s.appLockOffWarningTitle),
          content: Text(s.appLockOffWarningBody),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(s.cancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: ctx.aiColors.warning,
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(s.confirm),
            ),
          ],
        ),
      );
      if (confirm != true) return;
    }
    await controller.setAppLockEnabled(enable);
  }

  Future<void> _handleFaceLockToggle(BuildContext context, bool enable) async {
    final s = controller.strings;
    if (!enable) {
      await controller.disableFaceLock();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.faceLockDisabledMsg)));
      return;
    }

    // Check device face capabilities honestly first.
    final caps = await controller.faceAuth.inspectCapabilities();
    if (!context.mounted) return;
    if (caps.hasFingerprintFeature &&
        !caps.hasFaceFeature &&
        !caps.hasIrisFeature) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.faceLockOsRestricted)));
      return;
    }
    if (!caps.canAuthenticateWeak && caps.weakStatus == 'none_enrolled') {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.faceLockNotEnrolled)));
      return;
    }

    final passCtrl = TextEditingController();
    final pass = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.faceLockTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              s.verifyPasswordToEnableFace,
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: passCtrl,
              obscureText: true,
              autofocus: true,
              decoration: InputDecoration(labelText: s.masterPasswordLabel),
              onSubmitted: (v) => Navigator.of(ctx).pop(v),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(passCtrl.text),
            child: Text(s.confirm),
          ),
        ],
      ),
    );
    passCtrl.dispose();
    if (pass == null || pass.isEmpty) return;

    final err = await controller.enableFaceLockWithMasterPassword(pass);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(err ?? s.faceLockEnabledMsg)));
  }

  Future<void> _showChangeMasterPasswordDialog(BuildContext context) async {
    final s = controller.strings;
    final currentCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? error;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(s.changeMasterPassword),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                TextField(
                  controller: currentCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: s.currentPasswordLabel,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: newCtrl,
                  obscureText: true,
                  decoration: InputDecoration(labelText: s.newPasswordLabel),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: confirmCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: s.confirmPasswordLabel,
                  ),
                ),
                if (error != null) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(
                    error!,
                    style: TextStyle(
                      color: ctx.aiColors.danger,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(s.cancel),
            ),
            FilledButton(
              onPressed: () async {
                if (newCtrl.text.length < 8) {
                  setDialogState(() => error = s.passwordTooShort);
                  return;
                }
                if (newCtrl.text != confirmCtrl.text) {
                  setDialogState(() => error = s.passwordsDoNotMatch);
                  return;
                }
                final err = await controller.changeMasterPassword(
                  currentPassword: currentCtrl.text,
                  newPassword: newCtrl.text,
                );
                if (err != null) {
                  setDialogState(() => error = err);
                  return;
                }
                if (ctx.mounted) Navigator.of(ctx).pop();
                if (context.mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text(s.passwordChangedMsg)));
                }
              },
              child: Text(s.save),
            ),
          ],
        ),
      ),
    );
    currentCtrl.dispose();
    newCtrl.dispose();
    confirmCtrl.dispose();
  }

  Future<void> _pickAutoLock(BuildContext context) async {
    final s = controller.strings;
    const options = <int>[0, 30, 60, 300, 900];
    final chosen = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(s.autoLockTimer),
        children: options
            .map(
              (sec) => SimpleDialogOption(
                onPressed: () => Navigator.of(ctx).pop(sec),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(s.autoLockLabel(sec)),
                    if (controller.bootFlags.autoLockSeconds == sec)
                      Icon(Icons.check_rounded, color: ctx.aiColors.cyan),
                  ],
                ),
              ),
            )
            .toList(),
      ),
    );
    if (chosen != null) await controller.setAutoLockSeconds(chosen);
  }

  Future<void> _pickClipboardClear(BuildContext context) async {
    final s = controller.strings;
    const options = <int>[15, 30, 60, 0];
    final chosen = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(s.clipboardAutoClear),
        children: options
            .map(
              (sec) => SimpleDialogOption(
                onPressed: () => Navigator.of(ctx).pop(sec),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(s.clipboardClearLabel(sec)),
                    if (controller.bootFlags.clipboardClearSeconds == sec)
                      Icon(Icons.check_rounded, color: ctx.aiColors.cyan),
                  ],
                ),
              ),
            )
            .toList(),
      ),
    );
    if (chosen != null) await controller.setClipboardClearSeconds(chosen);
  }

  Future<void> _confirmWipe(BuildContext context) async {
    final s = controller.strings;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.wipeVault),
        content: Text(s.wipeVaultWarning),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: ctx.aiColors.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.delete),
          ),
        ],
      ),
    );
    if (ok == true) await controller.wipeLocalVault();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    final s = controller.strings;
    final flags = controller.bootFlags;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
      children: <Widget>[
        _SectionHeader(title: s.sectionAccount),
        AiGradientBorderCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              AiGradientButton(
                label: s.backupToDriveNoLogin,
                icon: Icons.cloud_upload_rounded,
                height: 52,
                onPressed: controller.isBusy
                    ? null
                    : () => _handleNoLoginBackup(context),
              ),
              const SizedBox(height: 6),
              Text(
                s.backupToDriveSubtitle,
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.textPrimary,
                    side: BorderSide(
                      color: c.cyan.withValues(alpha: 0.6),
                      width: 1.3,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: controller.isBusy
                      ? null
                      : () => _handleRestoreFromBackupFile(context),
                  icon: Icon(
                    Icons.restore_page_rounded,
                    color: c.cyan,
                    size: 20,
                  ),
                  label: Text(
                    s.restoreFromBackupFile,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14.5,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: ExpansionTile(
            tilePadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 2,
            ),
            leading: Icon(Icons.tune_rounded, color: c.textSecondary),
            title: Text(
              s.optionalAdvancedSync,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
              ),
            ),
            subtitle: Text(
              s.optionalAdvancedHint,
              style: TextStyle(color: c.textSecondary, fontSize: 11.5),
            ),
            children: <Widget>[
              const Divider(),
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: c.blue.withValues(alpha: 0.16),
                  child: Icon(Icons.cloud_sync_rounded, color: c.cyan),
                ),
                title: Text(
                  controller.googleEmail ?? s.notConnected,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(_formatLastSync(flags.lastSyncedAt)),
                trailing: controller.isSyncing
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : null,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: controller.isDriveConnected
                          ? AiGradientButton(
                              label: s.syncNow,
                              icon: Icons.sync_rounded,
                              height: 44,
                              onPressed: controller.isSyncing
                                  ? null
                                  : () async {
                                      final res = await controller.syncNow(
                                        force: true,
                                      );
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        SnackBar(content: Text(res.message)),
                                      );
                                    },
                            )
                          : OutlinedButton.icon(
                              onPressed: controller.isBusy
                                  ? null
                                  : () async {
                                      final err = await controller
                                          .connectGoogleDrive();
                                      if (err != null && context.mounted) {
                                        await showDialog<void>(
                                          context: context,
                                          builder: (ctx) => AlertDialog(
                                            title: const Text(
                                              'Google Sign-In Error',
                                            ),
                                            content: SelectableText(
                                              err,
                                              style: const TextStyle(
                                                fontSize: 12.5,
                                                height: 1.4,
                                              ),
                                            ),
                                            actions: <Widget>[
                                              TextButton(
                                                onPressed: () async {
                                                  await controller
                                                      .copySensitive(
                                                        err,
                                                        sensitive: false,
                                                      );
                                                  if (ctx.mounted) {
                                                    Navigator.of(ctx).pop();
                                                  }
                                                },
                                                child: Text(s.copy),
                                              ),
                                              FilledButton(
                                                onPressed: () =>
                                                    Navigator.of(ctx).pop(),
                                                child: Text(s.ok),
                                              ),
                                            ],
                                          ),
                                        );
                                      }
                                    },
                              icon: const Icon(Icons.login_rounded, size: 18),
                              label: Text('${s.signInWithGoogle} (Optional)'),
                            ),
                    ),
                    if (controller.isDriveConnected) ...<Widget>[
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () => controller.signOutGoogleDrive(),
                        child: Text(s.signOut),
                      ),
                    ],
                  ],
                ),
              ),
              const Divider(),
              SwitchListTile(
                title: Text(s.wifiOnlyMedia),
                secondary: Icon(Icons.wifi_rounded, color: c.blue),
                value: flags.wifiOnlyMediaUploads,
                onChanged: controller.setWifiOnlyMediaUploads,
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _SectionHeader(title: s.sectionSecurity),
        Card(
          child: Column(
            children: <Widget>[
              SwitchListTile(
                title: Text(s.appLockOnOpen),
                secondary: Icon(Icons.lock_outline_rounded, color: c.purple),
                value: flags.appLockEnabled,
                onChanged: (v) => _handleAppLockToggle(context, v),
              ),
              const Divider(),
              SwitchListTile(
                title: Text(s.faceLockSetting),
                secondary: Icon(
                  Icons.face_retouching_natural_rounded,
                  color: c.cyan,
                ),
                value: flags.faceLockEnabled,
                onChanged: (v) => _handleFaceLockToggle(context, v),
              ),
              if (flags.faceLockEnabled) ...<Widget>[
                const Divider(),
                SwitchListTile(
                  title: Text(s.faceAutoPromptSetting),
                  secondary: Icon(Icons.flash_on_rounded, color: c.cyan),
                  value: flags.faceAutoPrompt,
                  onChanged: controller.setFaceAutoPrompt,
                ),
              ],
              const Divider(),
              ListTile(
                leading: Icon(Icons.timer_outlined, color: c.blue),
                title: Text(s.autoLockTimer),
                trailing: Text(
                  s.autoLockLabel(flags.autoLockSeconds),
                  style: TextStyle(
                    color: c.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: () => _pickAutoLock(context),
              ),
              const Divider(),
              SwitchListTile(
                title: Text(s.screenshotBlock),
                secondary: Icon(Icons.screenshot_outlined, color: c.pink),
                value: flags.screenshotBlockEnabled,
                onChanged: controller.setScreenshotBlock,
              ),
              const Divider(),
              ListTile(
                leading: Icon(Icons.content_paste_off_rounded, color: c.purple),
                title: Text(s.clipboardAutoClear),
                trailing: Text(
                  s.clipboardClearLabel(flags.clipboardClearSeconds),
                  style: TextStyle(
                    color: c.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: () => _pickClipboardClear(context),
              ),
              const Divider(),
              ListTile(
                leading: Icon(Icons.key_rounded, color: c.cyan),
                title: Text(s.changeMasterPassword),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _showChangeMasterPasswordDialog(context),
              ),
              const Divider(),
              ListTile(
                leading: Icon(Icons.lock_rounded, color: c.warning),
                title: Text(s.lockAppNow),
                onTap: controller.lockVault,
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _SectionHeader(title: s.sectionData),
        Card(
          child: Column(
            children: <Widget>[
              ListTile(
                leading: Icon(Icons.folder_copy_outlined, color: c.blue),
                title: Text(s.manageFolders),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ManageFoldersScreen(controller: controller),
                  ),
                ),
              ),
              const Divider(),
              ListTile(
                leading: Icon(Icons.upload_file_rounded, color: c.cyan),
                title: Text(s.csvImportTitle),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => CsvImportScreen(controller: controller),
                  ),
                ),
              ),
              const Divider(),
              ListTile(
                leading: Icon(Icons.delete_outline_rounded, color: c.pink),
                title: Text(s.recycleBin),
                trailing: Text(
                  '${controller.deletedPasswords.length + controller.deletedMediaItems.length}',
                  style: TextStyle(
                    color: c.textSecondary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => RecycleBinScreen(controller: controller),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _SectionHeader(title: s.sectionAppearance),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  s.themeModeLabel,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                SegmentedButton<AppThemeModePref>(
                  segments: <ButtonSegment<AppThemeModePref>>[
                    ButtonSegment<AppThemeModePref>(
                      value: AppThemeModePref.dark,
                      icon: const Icon(Icons.dark_mode_rounded, size: 17),
                      label: Text(s.themeDark),
                    ),
                    ButtonSegment<AppThemeModePref>(
                      value: AppThemeModePref.light,
                      icon: const Icon(Icons.light_mode_rounded, size: 17),
                      label: Text(s.themeLight),
                    ),
                    ButtonSegment<AppThemeModePref>(
                      value: AppThemeModePref.system,
                      icon: const Icon(Icons.brightness_auto_rounded, size: 17),
                      label: Text(s.themeSystem),
                    ),
                  ],
                  selected: <AppThemeModePref>{flags.themeMode},
                  onSelectionChanged: (set) =>
                      controller.setThemeMode(set.first),
                ),
                const SizedBox(height: 16),
                Text(
                  s.languageLabel,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                SegmentedButton<AppLanguage>(
                  segments: const <ButtonSegment<AppLanguage>>[
                    ButtonSegment<AppLanguage>(
                      value: AppLanguage.en,
                      label: Text('English'),
                    ),
                    ButtonSegment<AppLanguage>(
                      value: AppLanguage.hi,
                      label: Text('हिंदी'),
                    ),
                  ],
                  selected: <AppLanguage>{flags.language},
                  onSelectionChanged: (set) =>
                      controller.setLanguage(set.first),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        _SectionHeader(title: s.sectionAbout),
        Card(
          child: Column(
            children: <Widget>[
              ListTile(
                leading: const DxBrandEmblem(size: 40),
                title: const AiGradientText(
                  'LockDX',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
                ),
                subtitle: Text(
                  s.aboutSubtitle,
                  style: TextStyle(color: c.textSecondary, fontSize: 12),
                ),
              ),
              const Divider(),
              ListTile(
                leading: Icon(Icons.restart_alt_rounded, color: c.danger),
                title: Text(
                  s.wipeVault,
                  style: TextStyle(
                    color: c.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: () => _confirmWipe(context),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          color: c.textSecondary,
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}
