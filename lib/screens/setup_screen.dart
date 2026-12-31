import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/vault_controller.dart';
import '../models/vault_models.dart';
import '../theme/app_theme.dart';
import '../widgets/ai_mix_widgets.dart';

enum _SetupMode { welcome, create, restorePassword, restoreFilePassword }

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.controller});

  final VaultController controller;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  _SetupMode _mode = _SetupMode.welcome;
  final _passCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _obscurePass = true;
  bool _obscureConfirm = true;
  bool _tryEnableFace = true;
  String? _error;

  @override
  void dispose() {
    _passCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleCreate() async {
    final s = widget.controller.strings;
    final pass = _passCtrl.text;
    final confirm = _confirmCtrl.text;
    if (pass.length < 8) {
      setState(() => _error = s.passwordTooShort);
      return;
    }
    if (pass != confirm) {
      setState(() => _error = s.passwordsDoNotMatch);
      return;
    }
    setState(() => _error = null);
    final err = await widget.controller.createNewVault(
      masterPassword: pass,
      tryEnableFaceLock: _tryEnableFace,
    );
    if (!mounted) return;
    if (err != null) {
      setState(() => _error = err);
    }
  }

  Future<void> _handlePickBackupFile() async {
    setState(() => _error = null);
    try {
      final picked = await FilePicker.pickFile(type: FileType.any);
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      final raw = utf8.decode(bytes, allowMalformed: true);
      final stageErr = widget.controller.stageBackupFileForRestore(raw);
      if (!mounted) return;
      if (stageErr != null) {
        setState(() => _error = stageErr);
        return;
      }
      setState(() {
        _passCtrl.clear();
        _mode = _SetupMode.restoreFilePassword;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    }
  }

  Future<void> _handleCompleteFileRestore() async {
    final pass = _passCtrl.text;
    if (pass.isEmpty) {
      setState(() => _error = widget.controller.strings.wrongMasterPassword);
      return;
    }
    setState(() => _error = null);
    final err = await widget.controller.completeRestoreFromFile(pass);
    if (!mounted) return;
    if (err != null) {
      setState(() => _error = err);
    }
  }

  Future<void> _handleStartRestore() async {
    setState(() => _error = null);
    final err = await widget.controller.fetchBackupForRestore();
    if (!mounted) return;
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    if (widget.controller.hasPendingRestore) {
      setState(() {
        _passCtrl.clear();
        _mode = _SetupMode.restorePassword;
      });
    }
  }

  Future<void> _handleCompleteRestore() async {
    final pass = _passCtrl.text;
    if (pass.isEmpty) {
      setState(() => _error = widget.controller.strings.wrongMasterPassword);
      return;
    }
    setState(() => _error = null);
    final err = await widget.controller.completeRestoreWithPassword(pass);
    if (!mounted) return;
    if (err != null) {
      setState(() => _error = err);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    final ctrl = widget.controller;
    final s = ctrl.strings;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        leading: _mode == _SetupMode.welcome
            ? null
            : IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () {
                  if (_mode == _SetupMode.restorePassword) {
                    ctrl.cancelPendingRestore();
                  } else if (_mode == _SetupMode.restoreFilePassword) {
                    ctrl.clearPendingBackupFile();
                  }
                  setState(() {
                    _error = null;
                    _mode = _SetupMode.welcome;
                  });
                },
              ),
        actions: <Widget>[
          TextButton(
            onPressed: () => ctrl.setLanguage(
              ctrl.bootFlags.language == AppLanguage.en
                  ? AppLanguage.hi
                  : AppLanguage.en,
            ),
            child: Text(
              ctrl.bootFlags.language == AppLanguage.en
                  ? 'HI | EN'
                  : 'हिं | EN',
              style: TextStyle(
                color: c.cyan,
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
              ),
            ),
          ),
          ThemeToggleIconButton(
            isDark: isDark,
            tooltip: s.switchThemeTooltip,
            onToggle: () =>
                ctrl.toggleLightDarkTheme(Theme.of(context).brightness),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: switch (_mode) {
                _SetupMode.welcome => _buildWelcome(context),
                _SetupMode.create => _buildCreate(context),
                _SetupMode.restorePassword => _buildRestorePassword(
                  context,
                  isFile: false,
                ),
                _SetupMode.restoreFilePassword => _buildRestorePassword(
                  context,
                  isFile: true,
                ),
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWelcome(BuildContext context) {
    final c = context.aiColors;
    final ctrl = widget.controller;
    final s = ctrl.strings;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const DxBrandEmblem(size: 92),
        const SizedBox(height: 18),
        const AiGradientText(
          'LockDX',
          style: TextStyle(
            fontSize: 34,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.8,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          s.welcomeSubtitle,
          textAlign: TextAlign.center,
          style: TextStyle(color: c.textSecondary, fontSize: 14, height: 1.45),
        ),
        const SizedBox(height: 24),
        AiGradientBorderCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: <Widget>[
              _SplitInfoRow(
                icon: Icons.enhanced_encryption_rounded,
                color: c.purple,
                title: s.t(
                  'Encrypted Backup File',
                  'एन्क्रिप्टेड Backup फ़ाइल',
                ),
                subtitle: s.t(
                  '1-tap encrypted .lockdx backup to Google Drive app — zero login or setup needed.',
                  'Google Drive ऐप में 1-टैप एन्क्रिप्टेड .lockdx बैकअप — कोई login ज़रूरी नहीं।',
                ),
              ),
              const SizedBox(height: 12),
              _SplitInfoRow(
                icon: Icons.folder_shared_rounded,
                color: c.cyan,
                title: s.t(
                  'Documents, Photos, Videos & APKs',
                  'Documents, Photos, Videos व APKs',
                ),
                subtitle: s.t(
                  'Save normal files cleanly up to 500 MB with Dark/Light AI Mix theme & Face Lock.',
                  '500 MB तक की सामान्य फ़ाइलें, Dark/Light AI Mix थीम और Face Lock।',
                ),
              ),
            ],
          ),
        ),
        if (_error != null) ...<Widget>[
          const SizedBox(height: 14),
          _ErrorBanner(message: _error!),
        ],
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          child: AiGradientButton(
            label: s.createNewVault,
            icon: Icons.shield_outlined,
            isLoading: ctrl.isBusy,
            onPressed: () {
              setState(() {
                _error = null;
                _passCtrl.clear();
                _confirmCtrl.clear();
                _mode = _SetupMode.create;
              });
            },
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: c.textPrimary,
              side: BorderSide(
                color: c.cyan.withValues(alpha: 0.65),
                width: 1.3,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: ctrl.isBusy ? null : _handlePickBackupFile,
            icon: Icon(Icons.restore_page_rounded, color: c.cyan, size: 20),
            label: Text(
              s.restoreFromBackupFile,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14.5,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: ctrl.isBusy ? null : _handleStartRestore,
          icon: Icon(
            Icons.cloud_download_outlined,
            size: 17,
            color: c.textSecondary,
          ),
          label: Text(
            '${s.restoreFromDrive} — Advanced',
            style: TextStyle(color: c.textSecondary, fontSize: 12.5),
          ),
        ),
      ],
    );
  }

  Widget _buildCreate(BuildContext context) {
    final c = context.aiColors;
    final ctrl = widget.controller;
    final s = ctrl.strings;
    final strength = ctrl.generator.estimateStrength(_passCtrl.text);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const Center(child: DxBrandEmblem(size: 64)),
        const SizedBox(height: 16),
        Text(
          s.createMasterPassword,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium
              ?.copyWith(fontSize: 24),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: c.warning.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.warning.withValues(alpha: 0.38)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(Icons.warning_amber_rounded, color: c.warning, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      s.masterPasswordWarningTitle,
                      style: TextStyle(
                        color: c.warning,
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      s.masterPasswordWarningBody,
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 12,
                        height: 1.38,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _passCtrl,
          obscureText: _obscurePass,
          autofocus: true,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: s.masterPasswordLabel,
            hintText: s.masterPasswordHint,
            prefixIcon: const Icon(Icons.key_rounded),
            suffixIcon: IconButton(
              icon: Icon(
                _obscurePass
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
              onPressed: () => setState(() => _obscurePass = !_obscurePass),
            ),
          ),
        ),
        if (_passCtrl.text.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          AiStrengthBar(
            result: strength,
            label: _strengthLabel(s, strength.level),
          ),
        ],
        const SizedBox(height: 14),
        TextField(
          controller: _confirmCtrl,
          obscureText: _obscureConfirm,
          onSubmitted: (_) => _handleCreate(),
          decoration: InputDecoration(
            labelText: s.confirmPasswordLabel,
            prefixIcon: const Icon(Icons.verified_user_outlined),
            suffixIcon: IconButton(
              icon: Icon(
                _obscureConfirm
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
              onPressed: () =>
                  setState(() => _obscureConfirm = !_obscureConfirm),
            ),
          ),
        ),
        const SizedBox(height: 10),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(s.setupEnableFace, style: const TextStyle(fontSize: 14)),
          secondary: Icon(Icons.face_retouching_natural_rounded, color: c.cyan),
          value: _tryEnableFace,
          onChanged: (v) => setState(() => _tryEnableFace = v),
        ),
        if (_error != null) ...<Widget>[
          const SizedBox(height: 8),
          _ErrorBanner(message: _error!),
        ],
        const SizedBox(height: 18),
        AiGradientButton(
          label: s.createNewVault,
          icon: Icons.lock_open_rounded,
          isLoading: ctrl.isBusy,
          onPressed: _handleCreate,
        ),
      ],
    );
  }

  Widget _buildRestorePassword(BuildContext context, {required bool isFile}) {
    final c = context.aiColors;
    final ctrl = widget.controller;
    final s = ctrl.strings;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const Center(child: DxBrandEmblem(size: 68)),
        const SizedBox(height: 16),
        Text(
          isFile ? s.restoreFromBackupFile : s.restoreFromDrive,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium
              ?.copyWith(fontSize: 22),
        ),
        const SizedBox(height: 6),
        if (!isFile && ctrl.pendingRestoreEmail != null)
          Text(
            ctrl.pendingRestoreEmail!,
            textAlign: TextAlign.center,
            style: TextStyle(color: c.cyan, fontWeight: FontWeight.w600),
          ),
        const SizedBox(height: 10),
        Text(
          isFile ? s.restoreFileSubtitle : s.restoreSubtitle,
          textAlign: TextAlign.center,
          style: TextStyle(color: c.textSecondary, fontSize: 13.5, height: 1.4),
        ),
        const SizedBox(height: 20),
        TextField(
          controller: _passCtrl,
          obscureText: _obscurePass,
          autofocus: true,
          onSubmitted: (_) =>
              isFile ? _handleCompleteFileRestore() : _handleCompleteRestore(),
          decoration: InputDecoration(
            labelText: s.masterPasswordLabel,
            prefixIcon: const Icon(Icons.key_rounded),
            suffixIcon: IconButton(
              icon: Icon(
                _obscurePass
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
              onPressed: () => setState(() => _obscurePass = !_obscurePass),
            ),
          ),
        ),
        if (_error != null) ...<Widget>[
          const SizedBox(height: 10),
          _ErrorBanner(message: _error!),
        ],
        const SizedBox(height: 20),
        AiGradientButton(
          label: s.unlockButton,
          icon: Icons.cloud_done_rounded,
          isLoading: ctrl.isBusy,
          onPressed: isFile
              ? _handleCompleteFileRestore
              : _handleCompleteRestore,
        ),
      ],
    );
  }

  String _strengthLabel(dynamic s, dynamic level) {
    final name = level.toString().split('.').last;
    switch (name) {
      case 'weak':
        return s.strengthWeak as String;
      case 'fair':
        return s.strengthFair as String;
      case 'good':
        return s.strengthGood as String;
      case 'strong':
        return s.strengthStrong as String;
      default:
        return s.strengthUltra as String;
    }
  }
}

class _SplitInfoRow extends StatelessWidget {
  const _SplitInfoRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: color, size: 18),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: TextStyle(
                  color: c.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 12,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: c.danger.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.danger.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.error_outline_rounded, color: c.danger, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: c.danger, fontSize: 12.5, height: 1.3),
            ),
          ),
        ],
      ),
    );
  }
}
