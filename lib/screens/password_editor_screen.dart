import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../controllers/vault_controller.dart';
import '../models/vault_models.dart';
import '../services/password_strength_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ai_mix_widgets.dart';
import '../widgets/password_reveal_dialog.dart';

class PasswordEditorScreen extends StatefulWidget {
  const PasswordEditorScreen({
    super.key,
    required this.controller,
    this.existing,
    this.initialFolderId,
  });

  final VaultController controller;
  final PasswordEntry? existing;
  final String? initialFolderId;

  @override
  State<PasswordEditorScreen> createState() => _PasswordEditorScreenState();
}

class _PasswordEditorScreenState extends State<PasswordEditorScreen>
    with WidgetsBindingObserver {
  static const Uuid _uuid = Uuid();
  static const Duration autoHideDuration = Duration(seconds: 30);

  late final TextEditingController _titleCtrl;
  late final TextEditingController _urlCtrl;
  late final TextEditingController _userCtrl;
  late final TextEditingController _passCtrl;
  late final TextEditingController _notesCtrl;

  late PasswordCategory _category;
  String? _folderId;
  bool _isFavorite = false;

  /// Linked visibility flag: for existing saved entries, BOTH Username/Email
  /// and Password stay masked (`obscureText: true`, `readOnly: true`) until the
  /// user verifies their Master Password. Saves preserve the original encrypted
  /// values untouched if the user never unhid them.
  bool _obscureCredentials = true;
  bool _isVerifiedReveal = false;
  Timer? _autoHideTimer;
  String? _error;

  bool get _isEditingExisting => widget.existing != null;
  bool get _maskExistingFields => _isEditingExisting && _obscureCredentials;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final e = widget.existing;
    _titleCtrl = TextEditingController(text: e?.title ?? '');
    _urlCtrl = TextEditingController(text: e?.url ?? '');
    _userCtrl = TextEditingController(text: e?.username ?? '');
    _passCtrl = TextEditingController(text: e?.password ?? '');
    _notesCtrl = TextEditingController(text: e?.notes ?? '');
    _category = e?.category ?? PasswordCategory.other;
    _folderId = e?.folderId ?? widget.initialFolderId;
    _isFavorite = e?.isFavorite ?? false;
    // New unsaved entries allow direct typo checks via Eye toggle.
    _obscureCredentials = _isEditingExisting;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _hideCredentialsImmediately();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autoHideTimer?.cancel();
    _titleCtrl.dispose();
    _urlCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  void _hideCredentialsImmediately() {
    _autoHideTimer?.cancel();
    _autoHideTimer = null;
    if (mounted && (!_obscureCredentials || _isVerifiedReveal)) {
      setState(() {
        _obscureCredentials = true;
        _isVerifiedReveal = false;
      });
    }
  }

  Future<void> _toggleCredentialsVisibility() async {
    // Brand-new unsaved password entry: toggle directly for typo checks.
    if (!_isEditingExisting) {
      setState(() => _obscureCredentials = !_obscureCredentials);
      return;
    }

    // Already revealed? Hide both immediately.
    if (!_obscureCredentials) {
      _hideCredentialsImmediately();
      return;
    }

    // Existing saved entry: require app-open Master Password verification once
    // to unhide BOTH Username/Email and Password together.
    final verified = await showMasterPasswordRevealDialog(
      context,
      widget.controller,
    );
    if (!verified || !mounted) return;

    _autoHideTimer?.cancel();
    setState(() {
      _obscureCredentials = false;
      _isVerifiedReveal = true;
    });
    _autoHideTimer = Timer(autoHideDuration, _hideCredentialsImmediately);
  }

  Future<void> _save() async {
    final s = widget.controller.strings;
    final title = _titleCtrl.text.trim();
    // If editing an existing entry without unhiding, strictly preserve the
    // original encrypted Username/Email and Password verbatim.
    final username = _maskExistingFields
        ? widget.existing!.username
        : _userCtrl.text.trim();
    final password = _maskExistingFields
        ? widget.existing!.password
        : _passCtrl.text;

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
            username: username,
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
            username: username,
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
    final strength = PasswordStrengthEstimator.estimate(_passCtrl.text);
    final validFolderId = folders.any((f) => f.id == _folderId)
        ? _folderId
        : null;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        title: Text(_isEditingExisting ? s.editPassword : s.addPassword),
        actions: <Widget>[
          IconButton(
            tooltip: s.favoritePin,
            onPressed: () => setState(() => _isFavorite = !_isFavorite),
            icon: Icon(
              _isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
              color: _isFavorite ? c.warning : c.textSecondary,
            ),
          ),
          IconButton(
            tooltip: s.save,
            onPressed: _save,
            icon: Icon(Icons.check_rounded, color: c.cyan, size: 26),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(16, 16, 16, 28 + bottomInset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              TextField(
                controller: _titleCtrl,
                textInputAction: TextInputAction.next,
                onChanged: (v) {
                  if (!_isEditingExisting &&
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
                obscureText: _maskExistingFields,
                readOnly: _maskExistingFields,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: s.usernameLabel,
                  prefixIcon: const Icon(Icons.person_outline_rounded),
                  suffixIcon: _isEditingExisting
                      ? IconButton(
                          tooltip: _obscureCredentials
                              ? s.showCredentials
                              : s.hideCredentials,
                          icon: Icon(
                            _obscureCredentials
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: _toggleCredentialsVisibility,
                        )
                      : null,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _passCtrl,
                obscureText: _obscureCredentials,
                readOnly: _maskExistingFields,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: s.passwordLabel,
                  prefixIcon: const Icon(Icons.password_rounded),
                  helperText: _isEditingExisting && _isVerifiedReveal
                      ? s.autoHideNote
                      : null,
                  suffixIcon: IconButton(
                    tooltip: _obscureCredentials
                        ? s.showPassword
                        : s.hidePassword,
                    icon: Icon(
                      _obscureCredentials
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                    onPressed: _toggleCredentialsVisibility,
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
                  labelText: s.folderOptionalLabel,
                  prefixIcon: const Icon(Icons.folder_outlined),
                ),
                items: <DropdownMenuItem<String?>>[
                  DropdownMenuItem<String?>(
                    value: null,
                    child: Text(s.noFolderOption),
                  ),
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
                  style: TextStyle(
                    color: c.danger,
                    fontWeight: FontWeight.w600,
                  ),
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
      ),
    );
  }
}
