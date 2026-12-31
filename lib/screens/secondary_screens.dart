import 'package:material_ui/material_ui.dart';

import '../controllers/vault_controller.dart';
import '../models/vault_models.dart';
import '../theme/app_theme.dart';
import '../widgets/ai_mix_widgets.dart';

class ManageFoldersScreen extends StatefulWidget {
  const ManageFoldersScreen({
    super.key,
    required this.controller,
    this.initialScope = VaultFolderScope.passwords,
  });

  final VaultController controller;
  final VaultFolderScope initialScope;

  @override
  State<ManageFoldersScreen> createState() => _ManageFoldersScreenState();
}

class _ManageFoldersScreenState extends State<ManageFoldersScreen> {
  static const List<String> _colorKeys = <String>[
    'blue',
    'purple',
    'cyan',
    'pink',
  ];

  Future<void> _createOrRenameDialog({
    required VaultFolderScope scope,
    VaultFolder? existing,
  }) async {
    final s = widget.controller.strings;
    final ctrl = TextEditingController(text: existing?.name ?? '');
    var colorKey = existing?.colorKey ?? 'blue';

    final result = await showDialog<({String name, String colorKey})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(existing == null ? s.newFolder : s.renameFolder),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TextField(
                controller: ctrl,
                autofocus: true,
                decoration: InputDecoration(labelText: s.folderNameLabel),
              ),
              if (existing == null) ...<Widget>[
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: _colorKeys.map((key) {
                    final col = ctx.aiColors.folderColor(key);
                    final selected = colorKey == key;
                    return GestureDetector(
                      onTap: () => setDialogState(() => colorKey = key),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: col,
                          shape: BoxShape.circle,
                          border: selected
                              ? Border.all(color: Colors.white, width: 2.5)
                              : null,
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(s.cancel),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(ctx)
                      .pop((name: ctrl.text.trim(), colorKey: colorKey)),
              child: Text(s.save),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (result == null || result.name.isEmpty) return;

    if (existing == null) {
      await widget.controller.createFolder(
        name: result.name,
        scope: scope,
        colorKey: result.colorKey,
      );
    } else {
      await widget.controller.renameFolder(existing, result.name);
    }
  }

  Future<void> _confirmDeleteFolder(VaultFolder folder) async {
    final s = widget.controller.strings;
    final choice = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${s.deleteFolder}: ${folder.name}'),
        content: Text(s.deleteFolderConfirm),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              s.moveItemsToBin,
              style: TextStyle(color: ctx.aiColors.danger),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.moveItemsToUnfiled),
          ),
        ],
      ),
    );
    if (choice == null) return;
    await widget.controller.deleteFolderSafe(
      folder,
      moveItemsToRecycleBin: choice,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final s = ctrl.strings;
    return DefaultTabController(
      length: 2,
      initialIndex: widget.initialScope == VaultFolderScope.vault ? 1 : 0,
      child: Scaffold(
        appBar: AppBar(
          title: Text(s.manageFolders),
          bottom: TabBar(
            tabs: <Widget>[
              Tab(text: s.passwordFolders),
              Tab(text: s.vaultFolders),
            ],
          ),
        ),
        body: AnimatedBuilder(
          animation: ctrl,
          builder: (context, _) => TabBarView(
            children: <Widget>[
              _buildFolderList(
                VaultFolderScope.passwords,
                ctrl.passwordFolders,
              ),
              _buildFolderList(VaultFolderScope.vault, ctrl.vaultFolders),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFolderList(VaultFolderScope scope, List<VaultFolder> folders) {
    final c = context.aiColors;
    final s = widget.controller.strings;
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: AiGradientFab(
        tooltip: s.newFolder,
        onPressed: () => _createOrRenameDialog(scope: scope),
      ),
      body: folders.isEmpty
          ? Center(
              child: Text(
                s.folderEmpty,
                style: TextStyle(color: c.textSecondary),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 92),
              itemCount: folders.length,
              itemBuilder: (ctx, idx) {
                final f = folders[idx];
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    leading: Icon(
                      Icons.folder_rounded,
                      color: c.folderColor(f.colorKey),
                      size: 28,
                    ),
                    title: Text(
                      f.name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      scope == VaultFolderScope.passwords
                          ? s.t(
                              'Encrypted in App Data',
                              'App Data में एन्क्रिप्टेड',
                            )
                          : s.t(
                              'Visible Google Drive folder',
                              'Visible Google Drive फ़ोल्डर',
                            ),
                      style: TextStyle(color: c.textSecondary, fontSize: 12),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        IconButton(
                          tooltip: s.rename,
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () =>
                              _createOrRenameDialog(scope: scope, existing: f),
                        ),
                        IconButton(
                          tooltip: s.delete,
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            color: c.danger,
                          ),
                          onPressed: () => _confirmDeleteFolder(f),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class RecycleBinScreen extends StatelessWidget {
  const RecycleBinScreen({super.key, required this.controller});
  final VaultController controller;

  @override
  Widget build(BuildContext context) {
    final c = context.aiColors;
    final s = controller.strings;

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(s.recycleBin),
          bottom: TabBar(
            tabs: <Widget>[
              Tab(text: s.tabPasswords),
              Tab(text: s.tabVault),
            ],
          ),
        ),
        body: AnimatedBuilder(
          animation: controller,
          builder: (context, _) {
            final delPass = controller.deletedPasswords;
            final delMedia = controller.deletedMediaItems;

            return TabBarView(
              children: <Widget>[
                delPass.isEmpty
                    ? Center(
                        child: Text(
                          s.recycleBinEmpty,
                          style: TextStyle(color: c.textSecondary),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: delPass.length,
                        itemBuilder: (ctx, idx) {
                          final e = delPass[idx];
                          return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: ListTile(
                              leading: CategoryMonogramBadge(
                                title: e.title,
                                category: e.category,
                                size: 40,
                              ),
                              title: Text(
                                e.title,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                e.username,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  IconButton(
                                    tooltip: s.restore,
                                    icon: Icon(
                                      Icons.restore_rounded,
                                      color: c.success,
                                    ),
                                    onPressed: () =>
                                        controller.restorePassword(e.id),
                                  ),
                                  IconButton(
                                    tooltip: s.deleteForever,
                                    icon: Icon(
                                      Icons.delete_forever_rounded,
                                      color: c.danger,
                                    ),
                                    onPressed: () =>
                                        controller.deletePasswordForever(e.id),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                Column(
                  children: <Widget>[
                    Container(
                      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: c.blue.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: <Widget>[
                          Icon(
                            Icons.info_outline_rounded,
                            size: 18,
                            color: c.blue,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              s.driveTrashNote,
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: delMedia.isEmpty
                          ? Center(
                              child: Text(
                                s.recycleBinEmpty,
                                style: TextStyle(color: c.textSecondary),
                              ),
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.all(16),
                              itemCount: delMedia.length,
                              itemBuilder: (ctx, idx) {
                                final item = delMedia[idx];
                                return Card(
                                  margin: const EdgeInsets.only(bottom: 10),
                                  child: ListTile(
                                    leading: VaultTypeBadge(
                                      type: item.type,
                                      size: 40,
                                    ),
                                    title: Text(
                                      item.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    subtitle: Text(
                                      FileNameHelper.formatBytes(
                                        item.sizeBytes,
                                      ),
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: <Widget>[
                                        IconButton(
                                          tooltip: s.restore,
                                          icon: Icon(
                                            Icons.restore_rounded,
                                            color: c.success,
                                          ),
                                          onPressed: () =>
                                              controller.restoreVaultItem(item),
                                        ),
                                        IconButton(
                                          tooltip: s.deleteForever,
                                          icon: Icon(
                                            Icons.delete_forever_rounded,
                                            color: c.danger,
                                          ),
                                          onPressed: () => controller
                                              .deleteVaultItemForever(item),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
