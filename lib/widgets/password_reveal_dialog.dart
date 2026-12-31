import 'package:material_ui/material_ui.dart';

import '../controllers/vault_controller.dart';
import '../theme/app_theme.dart';

/// Prompts the user for their app-open Master Password before revealing an
/// existing saved password. Verifies strictly via `CryptoService` (never plaintext).
Future<bool> showMasterPasswordRevealDialog(
  BuildContext context,
  VaultController controller,
) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _RevealPasswordDialog(controller: controller),
  );
  return result ?? false;
}

class _RevealPasswordDialog extends StatefulWidget {
  const _RevealPasswordDialog({required this.controller});
  final VaultController controller;

  @override
  State<_RevealPasswordDialog> createState() => _RevealPasswordDialogState();
}

class _RevealPasswordDialogState extends State<_RevealPasswordDialog> {
  final _ctrl = TextEditingController();
  bool _obscure = true;
  bool _checking = false;
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final s = widget.controller.strings;
    if (_checking) return;
    final input = _ctrl.text;
    if (input.isEmpty) {
      setState(() => _error = s.wrongMasterPassword);
      return;
    }
    setState(() {
      _checking = true;
      _error = null;
    });
    final ok = await widget.controller.verifyMasterPassword(input);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _checking = false;
        _error = s.wrongMasterPassword;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    final s = widget.controller.strings;

    return AlertDialog(
      title: Text(s.revealPasswordTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            s.revealPasswordSubtitle,
            style: TextStyle(
              color: c.textSecondary,
              fontSize: 13,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrl,
            obscureText: _obscure,
            autofocus: true,
            onSubmitted: (_) => _submit(),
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
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(
                color: c.danger,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _checking ? null : () => Navigator.of(context).pop(false),
          child: Text(s.cancel),
        ),
        FilledButton(
          onPressed: _checking ? null : _submit,
          child: _checking
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(s.revealButton),
        ),
      ],
    );
  }
}
