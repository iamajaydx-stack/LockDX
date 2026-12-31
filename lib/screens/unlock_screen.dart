import 'package:material_ui/material_ui.dart';

import '../controllers/vault_controller.dart';
import '../models/vault_models.dart';
import '../theme/app_theme.dart';
import '../widgets/ai_mix_widgets.dart';

/// Fast cold-start Unlock Screen: Master Password + Face Lock ONLY.
/// Strictly zero fingerprint icons, prompts, or labels anywhere.
class UnlockScreen extends StatefulWidget {
  const UnlockScreen({super.key, required this.controller});

  final VaultController controller;

  @override
  State<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends State<UnlockScreen> {
  final _passwordCtrl = TextEditingController();
  final _passwordFocus = FocusNode();
  bool _obscure = true;
  bool _faceBusy = false;
  String? _error;
  String? _faceNotice;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final flags = widget.controller.bootFlags;
      if (flags.faceLockEnabled &&
          flags.faceAutoPrompt &&
          flags.appLockEnabled) {
        _triggerFaceLock();
      } else {
        _passwordFocus.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _passwordCtrl.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _triggerFaceLock() async {
    if (_faceBusy) return;
    setState(() {
      _faceBusy = true;
      _faceNotice = null;
      _error = null;
    });
    final res = await widget.controller.unlockWithFace();
    if (!mounted) return;
    setState(() {
      _faceBusy = false;
      if (!res.isSuccess) {
        _faceNotice = widget.controller.messageForFaceAuthResult(res);
      }
    });
    if (!res.isSuccess && mounted) {
      _passwordFocus.requestFocus();
    }
  }

  Future<void> _unlockWithPassword() async {
    final pass = _passwordCtrl.text;
    if (pass.isEmpty) {
      setState(() => _error = widget.controller.strings.wrongMasterPassword);
      return;
    }
    setState(() {
      _error = null;
      _faceNotice = null;
    });
    final err = await widget.controller.unlockWithPassword(pass);
    if (!mounted) return;
    if (err != null) {
      setState(() => _error = err);
      _passwordFocus.requestFocus();
    } else {
      _passwordCtrl.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    final ctrl = widget.controller;
    final s = ctrl.strings;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final faceEnabled = ctrl.bootFlags.faceLockEnabled;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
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
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const Center(child: DxBrandEmblem(size: 86)),
                  const SizedBox(height: 16),
                  const Center(
                    child: AiGradientText(
                      'LockDX',
                      style: TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.8,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    s.unlockSubtitle,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: c.textSecondary,
                      fontSize: 13.5,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (faceEnabled) ...<Widget>[
                    AiGradientBorderCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                      radius: 16,
                      onTap: _faceBusy ? null : _triggerFaceLock,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          if (_faceBusy)
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: c.cyan,
                              ),
                            )
                          else
                            Icon(
                              Icons.face_retouching_natural_rounded,
                              color: c.cyan,
                              size: 22,
                            ),
                          const SizedBox(width: 10),
                          Text(
                            s.unlockWithFace,
                            style: TextStyle(
                              color: c.textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_faceNotice != null) ...<Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: c.warning.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: c.warning.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: <Widget>[
                          Icon(
                            Icons.info_outline_rounded,
                            color: c.warning,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _faceNotice!,
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 12.5,
                                height: 1.35,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  TextField(
                    controller: _passwordCtrl,
                    focusNode: _passwordFocus,
                    obscureText: _obscure,
                    onSubmitted: (_) => _unlockWithPassword(),
                    decoration: InputDecoration(
                      labelText: s.masterPasswordLabel,
                      prefixIcon: const Icon(Icons.key_rounded),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscure
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () => setState(() => _obscure = !_obscure),
                      ),
                    ),
                  ),
                  if (_error != null) ...<Widget>[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: c.danger,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  AiGradientButton(
                    label: ctrl.isBusy ? s.unlocking : s.unlockButton,
                    icon: Icons.lock_open_rounded,
                    isLoading: ctrl.isBusy,
                    onPressed: _unlockWithPassword,
                  ),
                  if (ctrl.googleEmail != null &&
                      ctrl.googleEmail!.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 16),
                    Text(
                      ctrl.googleEmail!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: c.textSecondary, fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
