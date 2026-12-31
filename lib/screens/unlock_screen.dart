import 'package:material_ui/material_ui.dart';

import '../controllers/vault_controller.dart';
import '../models/vault_models.dart';
import '../theme/app_theme.dart';
import '../widgets/ai_mix_widgets.dart';

/// Fast cold-start Unlock Screen: strictly Master Password only.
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
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _passwordFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _passwordCtrl.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _unlockWithPassword() async {
    final pass = _passwordCtrl.text;
    if (pass.isEmpty) {
      setState(() => _error = widget.controller.strings.wrongMasterPassword);
      return;
    }
    setState(() => _error = null);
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
