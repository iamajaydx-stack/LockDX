import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../controllers/vault_controller.dart';
import '../models/vault_models.dart';
import '../theme/app_theme.dart';
import '../widgets/ai_mix_widgets.dart';
import '../widgets/password_reveal_dialog.dart';
import 'password_editor_screen.dart';
import 'secondary_screens.dart';

class PasswordsTab extends StatefulWidget {
  const PasswordsTab({super.key, required this.controller});

  final VaultController controller;

  @override
  State<PasswordsTab> createState() => _PasswordsTabState();
}

class _PasswordsTabState extends State<PasswordsTab>
    with WidgetsBindingObserver {
  static const Duration _autoHideDuration = Duration(seconds: 30);

  final _searchCtrl = TextEditingController();
  String _query = '';

  /// `null` = All, otherwise custom folder ID.
  String? _selectedFolderFilter;
  PasswordCategory? _selectedCategory;

  /// IDs of entries whose Username/Email + Password are temporarily revealed together.
  final Set<String> _revealedEntryIds = <String>{};
  final Map<String, Timer> _autoHideTimers = <String, Timer>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _hideAllRevealed();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hideAllRevealed(notify: false);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _hideAllRevealed({bool notify = true}) {
    for (final timer in _autoHideTimers.values) {
      timer.cancel();
    }
    _autoHideTimers.clear();
    if (_revealedEntryIds.isNotEmpty) {
      _revealedEntryIds.clear();
      if (notify && mounted) setState(() {});
    }
  }

  void _hideEntry(String id) {
    _autoHideTimers.remove(id)?.cancel();
    if (_revealedEntryIds.remove(id) && mounted) {
      setState(() {});
    }
  }

  Future<void> _toggleRevealEntry(PasswordEntry entry) async {
    if (_revealedEntryIds.contains(entry.id)) {
      _hideEntry(entry.id);
      return;
    }
    final verified = await showMasterPasswordRevealDialog(
      context,
      widget.controller,
    );
    if (!verified || !mounted) return;

    _autoHideTimers.remove(entry.id)?.cancel();
    setState(() => _revealedEntryIds.add(entry.id));
    _autoHideTimers[entry.id] = Timer(
      _autoHideDuration,
      () => _hideEntry(entry.id),
    );
  }

  List<PasswordEntry> _filteredEntries(List<PasswordEntry> all) {
    final q = _query.trim().toLowerCase();
    return all.where((e) {
      if (_selectedFolderFilter != null &&
          e.folderId != _selectedFolderFilter) {
        return false;
      }
      if (_selectedCategory != null && e.category != _selectedCategory) {
        return false;
      }
      if (q.isNotEmpty) {
        final match =
            e.title.toLowerCase().contains(q) ||
            e.username.toLowerCase().contains(q) ||
            e.url.toLowerCase().contains(q) ||
            e.notes.toLowerCase().contains(q);
        if (!match) return false;
      }
      return true;
    }).toList();
  }

  String? _folderName(String? folderId) {
    if (folderId == null) return null;
    for (final f in widget.controller.passwordFolders) {
      if (f.id == folderId) return f.name;
    }
    return null;
  }

  Future<void> _showRenameDialog(PasswordEntry entry) async {
    final s = widget.controller.strings;
    final ctrl = TextEditingController(text: entry.title);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.rename),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(labelText: s.entryNameLabel),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: Text(s.save),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (newName != null && newName.trim().isNotEmpty) {
      await widget.controller.renamePassword(entry.id, newName);
    }
  }

  Future<void> _showMoveFolderDialog(PasswordEntry entry) async {
    final s = widget.controller.strings;
    final folders = widget.controller.passwordFolders;
    final chosen = await showDialog<Object>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(s.moveToFolder),
        children: <Widget>[
          SimpleDialogOption(
            onPressed: () => Navigator.of(ctx).pop('__none__'),
            child: Row(
              children: <Widget>[
                const Icon(Icons.folder_off_outlined, size: 18),
                const SizedBox(width: 10),
                Text(s.noFolderOption),
              ],
            ),
          ),
          ...folders.map(
            (f) => SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(f.id),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.folder_rounded,
                    size: 18,
                    color: ctx.aiColors.folderColor(f.colorKey),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(f.name)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    if (chosen == null) return;
    await widget.controller.movePasswordToFolder(
      entry.id,
      chosen == '__none__' ? null : chosen as String,
    );
  }

  Future<void> _openEditor({PasswordEntry? existing}) async {
    _hideAllRevealed();
    await Navigator.of(context).push(
      MaterialPageRoute<bool>(
        builder: (_) => PasswordEditorScreen(
          controller: widget.controller,
          existing: existing,
          initialFolderId: _selectedFolderFilter,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    final ctrl = widget.controller;
    final s = ctrl.strings;

    // Clear stale folder filter if folder was deleted.
    if (_selectedFolderFilter != null &&
        !ctrl.passwordFolders.any((f) => f.id == _selectedFolderFilter)) {
      _selectedFolderFilter = null;
    }

    final filtered = _filteredEntries(ctrl.activePasswords);
    final pinned = filtered.where((e) => e.isFavorite).toList();
    final others = filtered.where((e) => !e.isFavorite).toList();

    final rows = <_PasswordListRow>[];
    if (pinned.isNotEmpty) {
      rows.add(_PasswordListRow.header(s.pinnedFavorites, pinned.length));
      for (final e in pinned) {
        rows.add(_PasswordListRow.entry(e));
      }
    }
    if (others.isNotEmpty) {
      if (pinned.isNotEmpty) {
        rows.add(_PasswordListRow.header(s.allPasswords, others.length));
      }
      for (final e in others) {
        rows.add(_PasswordListRow.entry(e));
      }
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: AiGradientFab(
        tooltip: s.addPassword,
        onPressed: () => _openEditor(),
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: s.searchPasswordsHint,
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _query = '');
                        },
                      ),
              ),
            ),
          ),
          // Folder chips: All, custom folders, + Folder (no Unfiled chip)
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: <Widget>[
                AiFilterChip(
                  label: s.all,
                  selected: _selectedFolderFilter == null,
                  onTap: () => setState(() => _selectedFolderFilter = null),
                ),
                ...ctrl.passwordFolders.map(
                  (f) => Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: AiFilterChip(
                      label: f.name,
                      icon: Icons.folder_rounded,
                      accentColor: c.folderColor(f.colorKey),
                      selected: _selectedFolderFilter == f.id,
                      onTap: () => setState(() => _selectedFolderFilter = f.id),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                AiFilterChip(
                  label: '+ ${s.folderLabel}',
                  icon: Icons.create_new_folder_outlined,
                  selected: false,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ManageFoldersScreen(
                          controller: ctrl,
                          initialScope: VaultFolderScope.passwords,
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          // Category filter chips
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: <Widget>[
                _CategoryChip(
                  label: s.all,
                  selected: _selectedCategory == null,
                  onTap: () => setState(() => _selectedCategory = null),
                ),
                ...PasswordCategory.values.map(
                  (cat) => Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: _CategoryChip(
                      label: s.categoryLabelFor(cat),
                      selected: _selectedCategory == cat,
                      onTap: () => setState(() => _selectedCategory = cat),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async {
                final res = await ctrl.syncNow(force: true);
                if (!context.mounted) return;
                if (!res.success && !res.skipped) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(res.message)));
                }
              },
              child: rows.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: <Widget>[
                        const SizedBox(height: 60),
                        _EmptyPasswordsState(
                          title: s.noPasswordsYet,
                          subtitle: s.noPasswordsHint,
                        ),
                      ],
                    )
                  : ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 92),
                      itemCount: rows.length,
                      itemBuilder: (context, idx) {
                        final row = rows[idx];
                        if (row.isHeader) {
                          return Padding(
                            padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
                            child: Row(
                              children: <Widget>[
                                Text(
                                  row.headerTitle!,
                                  style: TextStyle(
                                    color: c.textSecondary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.3,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '(${row.count})',
                                  style: TextStyle(color: c.cyan, fontSize: 12),
                                ),
                              ],
                            ),
                          );
                        }

                        final entry = row.entry!;
                        final isRevealed = _revealedEntryIds.contains(entry.id);
                        return _PasswordCard(
                          entry: entry,
                          folderName: _folderName(entry.folderId),
                          categoryLabel: s.categoryLabelFor(entry.category),
                          isRevealed: isRevealed,
                          onTap: () => _openEditor(existing: entry),
                          onToggleReveal: () => _toggleRevealEntry(entry),
                          onCopyUser: () async {
                            await ctrl.copySensitive(entry.username);
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(s.usernameCopied)),
                            );
                          },
                          onCopyPassword: () async {
                            await ctrl.copySensitive(entry.password);
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(s.passwordCopied)),
                            );
                          },
                          onMenuSelected: (action) async {
                            switch (action) {
                              case 'rename':
                                await _showRenameDialog(entry);
                              case 'move':
                                await _showMoveFolderDialog(entry);
                              case 'edit':
                                await _openEditor(existing: entry);
                              case 'pin':
                                await ctrl.togglePinPassword(entry.id);
                              case 'delete':
                                _hideEntry(entry.id);
                                await ctrl.softDeletePassword(entry.id);
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(s.movedToBin)),
                                );
                            }
                          },
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PasswordListRow {
  const _PasswordListRow._({this.headerTitle, this.count = 0, this.entry});

  factory _PasswordListRow.header(String title, int count) =>
      _PasswordListRow._(headerTitle: title, count: count);

  factory _PasswordListRow.entry(PasswordEntry entry) =>
      _PasswordListRow._(entry: entry);

  final String? headerTitle;
  final int count;
  final PasswordEntry? entry;

  bool get isHeader => headerTitle != null;
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? c.cyan : c.textSecondary,
        ),
      ),
      selected: selected,
      onSelected: (_) => onTap(),
      visualDensity: VisualDensity.compact,
      backgroundColor: c.surface,
      selectedColor: c.cyan.withValues(alpha: 0.14),
      side: BorderSide(
        color: selected ? c.cyan.withValues(alpha: 0.7) : c.border,
      ),
      showCheckmark: false,
    );
  }
}

class _PasswordCard extends StatelessWidget {
  const _PasswordCard({
    required this.entry,
    required this.folderName,
    required this.categoryLabel,
    required this.isRevealed,
    required this.onTap,
    required this.onToggleReveal,
    required this.onCopyUser,
    required this.onCopyPassword,
    required this.onMenuSelected,
  });

  final PasswordEntry entry;
  final String? folderName;
  final String categoryLabel;
  final bool isRevealed;
  final VoidCallback onTap;
  final VoidCallback onToggleReveal;
  final VoidCallback onCopyUser;
  final VoidCallback onCopyPassword;
  final ValueChanged<String> onMenuSelected;

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    final s = context
        .findAncestorWidgetOfExactType<PasswordsTab>()
        ?.controller
        .strings;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  CategoryMonogramBadge(
                    title: entry.title,
                    category: entry.category,
                    size: 46,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                entry.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: c.textPrimary,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            if (entry.isFavorite) ...<Widget>[
                              const SizedBox(width: 4),
                              Icon(
                                Icons.star_rounded,
                                size: 15,
                                color: c.warning,
                              ),
                            ],
                          ],
                        ),
                        if (entry.username.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 2),
                          Text(
                            isRevealed ? entry.username : '••••••••',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isRevealed
                                  ? c.textPrimary
                                  : c.textSecondary,
                              fontSize: 12.5,
                              letterSpacing: isRevealed ? 0 : 1.5,
                            ),
                          ),
                        ],
                        const SizedBox(height: 2),
                        Text(
                          isRevealed ? entry.password : '••••••••',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: isRevealed ? c.cyan : c.textSecondary,
                            fontSize: 12,
                            fontWeight: isRevealed
                                ? FontWeight.w600
                                : FontWeight.w400,
                            letterSpacing: isRevealed ? 0 : 1.5,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: <Widget>[
                            if (folderName != null)
                              _MiniTag(
                                label: folderName!,
                                icon: Icons.folder_outlined,
                                color: c.blue,
                              ),
                            _MiniTag(label: categoryLabel, color: c.purple),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: isRevealed
                        ? (s?.hideCredentials ?? 'Hide login details')
                        : (s?.showCredentials ?? 'Show login details'),
                    icon: Icon(
                      isRevealed
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 20,
                      color: isRevealed ? c.cyan : c.textSecondary,
                    ),
                    onPressed: onToggleReveal,
                  ),
                  IconButton(
                    tooltip: s?.copyPassword ?? 'Copy Password',
                    icon: Icon(Icons.copy_rounded, size: 20, color: c.cyan),
                    onPressed: onCopyPassword,
                  ),
                  PopupMenuButton<String>(
                    onSelected: onMenuSelected,
                    icon: Icon(Icons.more_vert_rounded, color: c.textSecondary),
                    itemBuilder: (_) => <PopupMenuEntry<String>>[
                      if (entry.username.isNotEmpty)
                        PopupMenuItem<String>(
                          value: 'copy_user',
                          onTap: onCopyUser,
                          child: Text(s?.copyUsername ?? 'Copy Username'),
                        ),
                      PopupMenuItem<String>(
                        value: 'rename',
                        child: Text(s?.rename ?? 'Rename'),
                      ),
                      PopupMenuItem<String>(
                        value: 'move',
                        child: Text(s?.moveToFolder ?? 'Move to Folder'),
                      ),
                      PopupMenuItem<String>(
                        value: 'edit',
                        child: Text(s?.edit ?? 'Edit'),
                      ),
                      PopupMenuItem<String>(
                        value: 'pin',
                        child: Text(
                          entry.isFavorite
                              ? (s?.unpin ?? 'Unpin')
                              : (s?.pin ?? 'Pin'),
                        ),
                      ),
                      const PopupMenuDivider(),
                      PopupMenuItem<String>(
                        value: 'delete',
                        child: Text(
                          s?.deleteToBin ?? 'Delete to Bin',
                          style: TextStyle(color: c.danger),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniTag extends StatelessWidget {
  const _MiniTag({required this.label, this.icon, required this.color});
  final String label;
  final IconData? icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 11, color: color),
            const SizedBox(width: 3),
          ],
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyPasswordsState extends StatelessWidget {
  const _EmptyPasswordsState({required this.title, required this.subtitle});
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.lock_outline_rounded, size: 48, color: c.purple),
            const SizedBox(height: 12),
            Text(
              title,
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
