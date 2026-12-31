import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/vault_controller.dart';
import '../models/vault_models.dart';
import '../theme/app_theme.dart';
import '../widgets/ai_mix_widgets.dart';
import '../widgets/google_account_widgets.dart';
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
    final quota = controller.driveQuota;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
      children: <Widget>[
        _SectionHeader(title: s.sectionAccount),
        Card(
          child: Column(
            children: <Widget>[
              ListTile(
                leading: GoogleAccountAvatarButton(controller: controller),
                title: Text(
                  controller.isDriveConnected
                      ? (controller.googleEmail ?? s.googleAccount)
                      : s.notConnected,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  controller.isDriveConnected
                      ? '${_formatLastSync(flags.lastSyncedAt)}${quota != null ? ' • ${quota.formattedSummary}' : ''}'
                      : s.tapToManageAccount,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => showGoogleAccountSheet(context, controller),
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
