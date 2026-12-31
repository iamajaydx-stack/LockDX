import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../controllers/vault_controller.dart';
import '../models/vault_models.dart';
import '../services/password_generator_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ai_mix_widgets.dart';

class PasswordEditorScreen extends StatefulWidget {
  const PasswordEditorScreen({
    super.key,
    required this.controller,
    this.existing,
    this.initialPassword,
    this.initialFolderId,
  });

  final VaultController controller;
  final PasswordEntry? existing;
  final String? initialPassword;
  final String? initialFolderId;

  @override
  State<PasswordEditorScreen> createState() => _PasswordEditorScreenState();
}

class _PasswordEditorScreenState extends State<PasswordEditorScreen> {
  static const Uuid _uuid = Uuid();

  late final TextEditingController _titleCtrl;
  late final TextEditingController _urlCtrl;
  late final TextEditingController _userCtrl;
  late final TextEditingController _passCtrl;
  late final TextEditingController _notesCtrl;

  late PasswordCategory _category;
  String? _folderId;
  bool _isFavorite = false;
  bool _obscurePassword = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _titleCtrl = TextEditingController(text: e?.title ?? '');
    _urlCtrl = TextEditingController(text: e?.url ?? '');
    _userCtrl = TextEditingController(text: e?.username ?? '');
    _passCtrl = TextEditingController(
      text: e?.password ?? widget.initialPassword ?? '',
    );
    _notesCtrl = TextEditingController(text: e?.notes ?? '');
    _category = e?.category ?? PasswordCategory.other;
    _folderId = e?.folderId ?? widget.initialFolderId;
    _isFavorite = e?.isFavorite ?? false;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _urlCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final s = widget.controller.strings;
    final title = _titleCtrl.text.trim();
    final password = _passCtrl.text;

    if (title.isEmpty) {
      setState(() => _error = s.entryNameRequired);
      return;
    }
    if (password.isEmpty) {
      setState(() => _error = s.passwordRequired);
      return;
    }

    final now = DateTime.now().toUtc();
    final existing = widget.existing;
    final entry = existing == null
        ? PasswordEntry(
            id: _uuid.v4(),
            title: title,
            url: _urlCtrl.text.trim(),
            username: _userCtrl.text.trim(),
            password: password,
            notes: _notesCtrl.text.trim(),
            folderId: _folderId,
            category: _category,
            isFavorite: _isFavorite,
            createdAt: now,
            updatedAt: now,
          )
        : existing.copyWith(
            title: title,
            url: _urlCtrl.text.trim(),
            username: _userCtrl.text.trim(),
            password: password,
            notes: _notesCtrl.text.trim(),
            folderId: _folderId,
            category: _category,
            isFavorite: _isFavorite,
            updatedAt: now,
          );

    if (existing == null) {
      await widget.controller.addPassword(entry);
    } else {
      await widget.controller.updatePassword(entry);
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  void _quickGenerate() {
    final generated = widget.controller.generator.generate(
      const PasswordGeneratorOptions(length: 20),
    );
    setState(() {
      _passCtrl.text = generated;
      _obscurePassword = false;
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
    final folders = widget.controller.passwordFolders;
    final strength = widget.controller.generator.estimateStrength(
      _passCtrl.text,
    );

    // Ensure _folderId still exists (avoid DropdownButton assertion if deleted).
    final validFolderId = folders.any((f) => f.id == _folderId)
        ? _folderId
        : null;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? s.addPassword : s.editPassword),
        actions: <Widget>[
          IconButton(
            tooltip: s.favoritePin,
            onPressed: () => setState(() => _isFavorite = !_isFavorite),
            icon: Icon(
              _isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
              color: _isFavorite ? c.warning : c.textSecondary,
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            TextField(
              controller: _titleCtrl,
              textInputAction: TextInputAction.next,
              onChanged: (v) {
                if (widget.existing == null &&
                    _category == PasswordCategory.other) {
                  final guessed = PasswordCategory.inferFromText(
                    v,
                    _urlCtrl.text,
                  );
                  if (guessed != _category) {
                    setState(() => _category = guessed);
                  }
                }
              },
              decoration: InputDecoration(
                labelText: s.entryNameLabel,
                prefixIcon: const Icon(Icons.apps_rounded),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _urlCtrl,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: s.urlLabel,
                hintText: 'https://...',
                prefixIcon: const Icon(Icons.link_rounded),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _userCtrl,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: s.usernameLabel,
                prefixIcon: const Icon(Icons.person_outline_rounded),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _passCtrl,
              obscureText: _obscurePassword,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: s.passwordLabel,
                prefixIcon: const Icon(Icons.password_rounded),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    IconButton(
                      tooltip: s.generate,
                      icon: Icon(Icons.auto_awesome_rounded, color: c.cyan),
                      onPressed: _quickGenerate,
                    ),
                    IconButton(
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                      onPressed: () =>
                          setState(() => _obscurePassword = !_obscurePassword),
                    ),
                  ],
                ),
              ),
            ),
            if (_passCtrl.text.isNotEmpty) ...<Widget>[
              const SizedBox(height: 10),
              AiStrengthBar(
                result: strength,
                label: _strengthLabel(strength.level),
              ),
            ],
            const SizedBox(height: 14),
            DropdownButtonFormField<PasswordCategory>(
              initialValue: _category,
              decoration: InputDecoration(
                labelText: s.categoryLabel,
                prefixIcon: const Icon(Icons.category_outlined),
              ),
              items: PasswordCategory.values
                  .map(
                    (cat) => DropdownMenuItem<PasswordCategory>(
                      value: cat,
                      child: Text(s.categoryLabelFor(cat)),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _category = v);
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              initialValue: validFolderId,
              decoration: InputDecoration(
                labelText: s.folderLabel,
                prefixIcon: const Icon(Icons.folder_outlined),
              ),
              items: <DropdownMenuItem<String?>>[
                DropdownMenuItem<String?>(value: null, child: Text(s.unfiled)),
                ...folders.map(
                  (f) => DropdownMenuItem<String?>(
                    value: f.id,
                    child: Text(f.name),
                  ),
                ),
              ],
              onChanged: (v) => setState(() => _folderId = v),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _notesCtrl,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: s.notesLabel,
                alignLabelWithHint: true,
                prefixIcon: const Padding(
                  padding: EdgeInsets.only(bottom: 58),
                  child: Icon(Icons.notes_rounded),
                ),
              ),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: c.danger, fontWeight: FontWeight.w600),
              ),
            ],
            const SizedBox(height: 20),
            AiGradientButton(
              label: s.save,
              icon: Icons.check_rounded,
              onPressed: _save,
            ),
          ],
        ),
      ),
    );
  }
}
