import 'package:material_ui/material_ui.dart';

import '../controllers/vault_controller.dart';
import '../services/password_generator_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ai_mix_widgets.dart';
import 'password_editor_screen.dart';

class GeneratorTab extends StatefulWidget {
  const GeneratorTab({super.key, required this.controller});

  final VaultController controller;

  @override
  State<GeneratorTab> createState() => _GeneratorTabState();
}

class _GeneratorTabState extends State<GeneratorTab> {
  PasswordGeneratorOptions _options = const PasswordGeneratorOptions(
    length: 20,
  );
  late String _password;

  @override
  void initState() {
    super.initState();
    _password = widget.controller.generator.generate(_options);
  }

  void _updateOptions(PasswordGeneratorOptions next) {
    // Keep at least one character class enabled.
    if (!next.includeUppercase &&
        !next.includeLowercase &&
        !next.includeNumbers &&
        !next.includeSymbols) {
      return;
    }
    setState(() {
      _options = next;
      _password = widget.controller.generator.generate(_options);
    });
  }

  void _regenerate() {
    setState(() {
      _password = widget.controller.generator.generate(_options);
    });
  }

  String _strengthLabel(PasswordStrengthLevel level) {
    final s = widget.controller.strings;
    switch (level) {
      case PasswordStrengthLevel.weak:
        return s.strengthWeak;
      case PasswordStrengthLevel.fair:
        return s.strengthFair;
      case PasswordStrengthLevel.good:
        return s.strengthGood;
      case PasswordStrengthLevel.strong:
        return s.strengthStrong;
      case PasswordStrengthLevel.ultra:
        return s.strengthUltra;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    final s = widget.controller.strings;
    final strength = widget.controller.generator.estimateStrength(_password);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: <Widget>[
        AiGradientBorderCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SelectableText(
                _password,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  fontFamily: 'monospace',
                  letterSpacing: 0.7,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 16),
              AiStrengthBar(
                result: strength,
                label: _strengthLabel(strength.level),
              ),
              const SizedBox(height: 16),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: c.textPrimary,
                        side: BorderSide(color: c.border),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: _regenerate,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: Text(s.regenerate),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: c.cyan,
                        side: BorderSide(color: c.cyan.withValues(alpha: 0.5)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: () async {
                        await widget.controller.copySensitive(_password);
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(s.passwordCopied)),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: Text(s.copy),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              AiGradientButton(
                label: s.usePassword,
                icon: Icons.add_task_rounded,
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<bool>(
                      builder: (_) => PasswordEditorScreen(
                        controller: widget.controller,
                        initialPassword: _password,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      s.lengthLabel,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        gradient: c.buttonGradient,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${_options.length}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: _options.length.toDouble(),
                  min: PasswordGeneratorService.minLength.toDouble(),
                  max: PasswordGeneratorService.maxLength.toDouble(),
                  divisions:
                      PasswordGeneratorService.maxLength -
                      PasswordGeneratorService.minLength,
                  activeColor: c.purple,
                  inactiveColor: c.border,
                  onChanged: (v) =>
                      _updateOptions(_options.copyWith(length: v.round())),
                ),
                const Divider(),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(s.uppercase),
                  value: _options.includeUppercase,
                  onChanged: (v) =>
                      _updateOptions(_options.copyWith(includeUppercase: v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(s.lowercase),
                  value: _options.includeLowercase,
                  onChanged: (v) =>
                      _updateOptions(_options.copyWith(includeLowercase: v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(s.numbers),
                  value: _options.includeNumbers,
                  onChanged: (v) =>
                      _updateOptions(_options.copyWith(includeNumbers: v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(s.symbols),
                  value: _options.includeSymbols,
                  onChanged: (v) =>
                      _updateOptions(_options.copyWith(includeSymbols: v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(s.excludeAmbiguous),
                  value: _options.excludeAmbiguous,
                  onChanged: (v) =>
                      _updateOptions(_options.copyWith(excludeAmbiguous: v)),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
