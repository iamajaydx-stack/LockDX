import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../controllers/vault_controller.dart';
import '../models/vault_models.dart';
import '../services/vault_storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ai_mix_widgets.dart';
import 'secondary_screens.dart';

class VaultTab extends StatefulWidget {
  const VaultTab({super.key, required this.controller});

  final VaultController controller;

  @override
  State<VaultTab> createState() => _VaultTabState();
}

class _VaultTabState extends State<VaultTab> {
  VaultItemType? _selectedType;
  String? _selectedFolderId;
  bool _showAllDrive = false;
  bool _allDriveInitialized = false;
  final ImagePicker _imagePicker = ImagePicker();

  List<VaultMediaItem> _filtered(List<VaultMediaItem> items) {
    return items.where((item) {
      if (_selectedType != null && item.type != _selectedType) return false;
      if (_selectedFolderId != null && item.folderId != _selectedFolderId) {
        return false;
      }
      return true;
    }).toList();
  }

  String _folderLabel(VaultMediaItem item) {
    if (item.folderId != null) {
      for (final f in widget.controller.vaultFolders) {
        if (f.id == item.folderId) return f.name;
      }
    }
    return widget.controller.strings.vaultTypeLabel(item.type);
  }

  Future<void> _openDriveUrl(String? url) async {
    final target = url ?? 'https://drive.google.com/drive/my-drive';
    final uri = Uri.tryParse(target);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _showImportSheet() async {
    final c = context.aiColors;
    final s = widget.controller.strings;

    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ListTile(
                leading: Icon(Icons.description_rounded, color: c.blue),
                title: Text(s.pickDocument),
                subtitle: Text(s.autoSyncDocBadge),
                onTap: () => Navigator.of(ctx).pop('document'),
              ),
              ListTile(
                leading: Icon(Icons.photo_rounded, color: c.cyan),
                title: Text(s.pickPhoto),
                subtitle: Text(s.manualSyncBadge),
                onTap: () => Navigator.of(ctx).pop('photo'),
              ),
              ListTile(
                leading: Icon(Icons.videocam_rounded, color: c.pink),
                title: Text(s.pickVideo),
                subtitle: Text(s.manualSyncBadge),
                onTap: () => Navigator.of(ctx).pop('video'),
              ),
              ListTile(
                leading: Icon(Icons.attach_file_rounded, color: c.purple),
                title: Text(s.pickAnyFile),
                subtitle: Text(s.manualSyncBadge),
                onTap: () => Navigator.of(ctx).pop('any'),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    await _pickAndImport(choice);
  }

  Future<void> _pickAndImport(String choice) async {
    final s = widget.controller.strings;
    Stream<List<int>>? stream;
    String? origName;
    int? sizeBytes;
    VaultItemType? explicitType;

    try {
      if (choice == 'photo') {
        final xfile = await _imagePicker.pickImage(source: ImageSource.gallery);
        if (xfile == null) return;
        origName = xfile.name;
        sizeBytes = await xfile.length();
        stream = xfile.openRead();
        explicitType = VaultItemType.photo;
      } else if (choice == 'video') {
        final xfile = await _imagePicker.pickVideo(source: ImageSource.gallery);
        if (xfile == null) return;
        origName = xfile.name;
        sizeBytes = await xfile.length();
        stream = xfile.openRead();
        explicitType = VaultItemType.video;
      } else if (choice == 'document') {
        final picked = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: const <String>[
            'pdf',
            'doc',
            'docx',
            'xls',
            'xlsx',
            'ppt',
            'pptx',
            'txt',
            'csv',
          ],
        );
        if (picked == null) return;
        origName = picked.name;
        sizeBytes = (await picked.length()) ?? 0;
        stream = picked.readAsByteStream();
        explicitType = VaultItemType.document;
      } else {
        final picked = await FilePicker.pickFile(type: FileType.any);
        if (picked == null) return;
        origName = picked.name;
        sizeBytes = (await picked.length()) ?? 0;
        stream = picked.readAsByteStream();
        // Auto-detect VaultItemType strictly from lowercase extension.
        final ext = FileNameHelper.extractExtension(origName);
        explicitType = FileNameHelper.inferVaultType(ext);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.toString())));
      return;
    }

    if (sizeBytes > VaultMediaItem.maxSingleFileBytes) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.fileTooLarge)));
      return;
    }

    if (!mounted) return;
    final meta = await _promptImportMetadata(
      originalName: origName,
      detectedType: explicitType,
    );
    if (meta == null || !mounted) return;

    try {
      await widget.controller.importVaultMedia(
        byteStream: stream,
        originalFileName: origName,
        customDisplayName: meta.displayName,
        knownSizeBytes: sizeBytes,
        folderId: meta.folderId,
        explicitType: explicitType,
      );
    } on FileTooLargeException {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.fileTooLarge)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<({String displayName, String? folderId})?> _promptImportMetadata({
    required String originalName,
    required VaultItemType detectedType,
  }) async {
    final s = widget.controller.strings;
    final ext = FileNameHelper.extractExtension(originalName);
    final nameCtrl = TextEditingController(
      text: FileNameHelper.stripExtension(originalName),
    );
    String? chosenFolder = _selectedFolderId;
    final folders = widget.controller.vaultFolders;

    final result = await showDialog<({String displayName, String? folderId})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(s.importFile),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              TextField(
                controller: nameCtrl,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: s.displayNameLabel,
                  helperText: ext.isNotEmpty
                      ? '${s.extensionPreservedHint} (.$ext)'
                      : s.extensionPreservedHint,
                ),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String?>(
                initialValue: folders.any((f) => f.id == chosenFolder)
                    ? chosenFolder
                    : null,
                decoration: InputDecoration(labelText: s.folderLabel),
                items: <DropdownMenuItem<String?>>[
                  DropdownMenuItem<String?>(
                    value: null,
                    child: Text(s.vaultTypeLabel(detectedType)),
                  ),
                  ...folders.map(
                    (f) => DropdownMenuItem<String?>(
                      value: f.id,
                      child: Text(f.name),
                    ),
                  ),
                ],
                onChanged: (v) => setDialogState(() => chosenFolder = v),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(s.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx)
                  .pop((displayName: nameCtrl.text, folderId: chosenFolder)),
              child: Text(s.save),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    return result;
  }

  Future<void> _handleItemTap(VaultMediaItem item) async {
    if (item.type == VaultItemType.apk ||
        item.extension.toLowerCase() == 'apk') {
      await _showApkSafeActionsSheet(item);
      return;
    }

    if (!item.hasLocalCopy) {
      if (item.driveFileId != null) {
        final res = await widget.controller.downloadVaultItem(item);
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(res.message)));
      }
      return;
    }

    final file = File(item.localPath!);
    if (!await file.exists()) {
      if (item.driveFileId != null) {
        await widget.controller.downloadVaultItem(item);
      }
      return;
    }

    if (item.type == VaultItemType.photo && mounted) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          backgroundColor: Colors.black,
          insetPadding: const EdgeInsets.all(12),
          child: Stack(
            children: <Widget>[
              InteractiveViewer(
                child: Center(child: Image.file(file, fit: BoxFit.contain)),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: IconButton(
                  style: IconButton.styleFrom(backgroundColor: Colors.black54),
                  color: Colors.white,
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ),
            ],
          ),
        ),
      );
      return;
    }

    final res = await OpenFilex.open(file.path, type: item.mimeType);
    if (res.type != ResultType.done && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(res.message)));
    }
  }

  /// Safe `.apk` actions sheet — NO `REQUEST_INSTALL_PACKAGES` permission.
  Future<void> _showApkSafeActionsSheet(VaultMediaItem item) async {
    final c = context.aiColors;
    final s = widget.controller.strings;

    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  VaultTypeBadge(type: item.type, size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      item.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: c.cyan.withValues(alpha: 0.11),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: c.cyan.withValues(alpha: 0.3)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(Icons.security_rounded, color: c.cyan, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        s.apkSafeHint,
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              if (item.hasLocalCopy)
                ListTile(
                  leading: Icon(
                    Icons.download_for_offline_rounded,
                    color: c.success,
                  ),
                  title: Text(s.saveToDownloads),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _saveToDownloads(item);
                  },
                ),
              if (item.hasLocalCopy)
                ListTile(
                  leading: Icon(Icons.share_rounded, color: c.blue),
                  title: Text(s.shareFile),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _shareItem(item);
                  },
                ),
              if (item.driveFileId != null)
                ListTile(
                  leading: Icon(Icons.open_in_new_rounded, color: c.cyan),
                  title: Text(s.openInDrive),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _openDriveUrl(item.webViewLink);
                  },
                ),
              ListTile(
                leading: Icon(
                  item.hasLocalCopy
                      ? Icons.cloud_upload_rounded
                      : Icons.cloud_download_rounded,
                  color: c.purple,
                ),
                title: Text(
                  item.hasLocalCopy ? s.uploadToDrive : s.downloadFromDrive,
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _handleTransferAction(item);
                },
              ),
              ListTile(
                leading: const Icon(Icons.drive_file_rename_outline_rounded),
                title: Text(s.rename),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _showRenameDialog(item);
                },
              ),
              ListTile(
                leading: const Icon(Icons.drive_file_move_outlined),
                title: Text(s.moveToFolder),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _showMoveDialog(item);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _saveToDownloads(VaultMediaItem item) async {
    final s = widget.controller.strings;
    if (!item.hasLocalCopy) return;
    final file = File(item.localPath!);
    if (!await file.exists()) return;
    try {
      if (FilePicker.supportsSaveFileFromStream) {
        final uri = await FilePicker.saveFileFromStream(
          fileName: item.name,
          mimeType: item.mimeType,
          data: file.openRead().map(_toUint8List),
        );
        if (uri != null && mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(s.savedToLocation)));
        }
      } else {
        await _shareItem(item);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _shareItem(VaultMediaItem item) async {
    if (!item.hasLocalCopy) return;
    final file = File(item.localPath!);
    if (!await file.exists()) return;
    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[
          XFile(file.path, name: item.name, mimeType: item.mimeType),
        ],
      ),
    );
  }

  Future<void> _handleTransferAction(VaultMediaItem item) async {
    final res = item.hasLocalCopy
        ? await widget.controller.uploadVaultItem(item)
        : await widget.controller.downloadVaultItem(item);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(res.message)));
  }

  Future<void> _showRenameDialog(VaultMediaItem item) async {
    final s = widget.controller.strings;
    final ctrl = TextEditingController(
      text: FileNameHelper.stripExtension(item.name),
    );
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.rename),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(
            labelText: s.displayNameLabel,
            helperText: item.extension.isNotEmpty
                ? '${s.extensionPreservedHint} (.${item.extension})'
                : s.extensionPreservedHint,
          ),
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
      await widget.controller.renameVaultItem(item, newName);
    }
  }

  Future<void> _showMoveDialog(VaultMediaItem item) async {
    final s = widget.controller.strings;
    final folders = widget.controller.vaultFolders;
    final chosen = await showDialog<Object>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(s.moveToFolder),
        children: <Widget>[
          SimpleDialogOption(
            onPressed: () => Navigator.of(ctx).pop('__default__'),
            child: Row(
              children: <Widget>[
                const Icon(Icons.folder_outlined, size: 18),
                const SizedBox(width: 10),
                Text(s.vaultTypeLabel(item.type)),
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
    await widget.controller.moveVaultItemToFolder(
      item,
      chosen == '__default__' ? null : chosen as String,
    );
  }

  Future<void> _switchMode(bool showAllDrive) async {
    if (_showAllDrive == showAllDrive) return;
    setState(() => _showAllDrive = showAllDrive);
    if (showAllDrive && !_allDriveInitialized) {
      _allDriveInitialized = true;
      await widget.controller.loadAllDriveFolder();
    }
  }

  Future<void> _refreshLockDxVault() async {
    final res = await widget.controller.syncNow(force: true);
    if (!mounted) return;
    if (!res.success && !res.skipped) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(res.message)));
    }
  }

  Widget _buildErrorCard({
    required String message,
    required VoidCallback onRetry,
    VoidCallback? onDismiss,
    String? hint,
  }) {
    final c = context.aiColors;
    final s = widget.controller.strings;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.danger.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.danger.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(Icons.error_outline_rounded, color: c.danger, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  hint ?? message,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ),
              if (onDismiss != null)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  icon: Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: c.textSecondary,
                  ),
                  onPressed: onDismiss,
                ),
            ],
          ),
          if (hint != null && message.isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              message,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.textSecondary, fontSize: 11),
            ),
          ],
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                foregroundColor: c.danger,
                side: BorderSide(color: c.danger.withValues(alpha: 0.5)),
              ),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 15),
              label: Text(s.retry, style: const TextStyle(fontSize: 12)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLockDxVaultBody(BuildContext context) {
    final c = context.aiColors;
    final ctrl = widget.controller;
    final s = ctrl.strings;
    final filtered = _filtered(ctrl.activeMediaItems);
    final pendingCount = ctrl.pendingUploadMediaItems.length;

    return Column(
      children: <Widget>[
        // Unencrypted Google Drive banner
        AiGradientBorderCard(
          margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(Icons.folder_open_rounded, color: c.cyan, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.vaultBannerTitle,
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                s.vaultBannerSubtitle,
                style: TextStyle(color: c.textSecondary, fontSize: 11.5),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: <Widget>[
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => _openDriveUrl(ctrl.rootDriveWebViewLink),
                    icon: const Icon(Icons.open_in_new_rounded, size: 15),
                    label: Text(
                      s.openDriveFolder,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  if (pendingCount > 0)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        side: BorderSide(
                          color: c.warning.withValues(alpha: 0.6),
                        ),
                        foregroundColor: c.warning,
                      ),
                      onPressed: () async {
                        final res = await ctrl.syncPendingMediaBatch();
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context)
                            .showSnackBar(SnackBar(content: Text(res.message)));
                      },
                      icon: const Icon(Icons.cloud_upload_rounded, size: 15),
                      label: Text(
                        '${s.syncPendingMedia} ($pendingCount)',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        if (ctrl.lastDriveError != null)
          _buildErrorCard(
            message: ctrl.lastDriveError!,
            onRetry: _refreshLockDxVault,
            onDismiss: ctrl.clearDriveError,
          ),
        // Concise Google Photos picker note
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
          child: Row(
            children: <Widget>[
              Icon(
                Icons.info_outline_rounded,
                size: 14,
                color: c.textSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  s.photosPickerNote,
                  style: TextStyle(
                    color: c.textSecondary,
                    fontSize: 11,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
        ),
        // Type filter chips: All, Documents, Photos, Videos, APKs, Other Files
        SizedBox(
          height: 38,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: <Widget>[
              AiFilterChip(
                label: s.all,
                selected: _selectedType == null,
                onTap: () => setState(() => _selectedType = null),
              ),
              ...VaultItemType.values.map(
                (t) => Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: AiFilterChip(
                    label: s.vaultTypeLabel(t),
                    selected: _selectedType == t,
                    onTap: () => setState(() => _selectedType = t),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        // Custom Vault folder chips
        SizedBox(
          height: 34,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: <Widget>[
              ChoiceChip(
                label: Text(s.all),
                selected: _selectedFolderId == null,
                onSelected: (_) => setState(() => _selectedFolderId = null),
                visualDensity: VisualDensity.compact,
                showCheckmark: false,
              ),
              ...ctrl.vaultFolders.map(
                (f) => Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: ChoiceChip(
                    avatar: Icon(
                      Icons.folder_rounded,
                      size: 14,
                      color: c.folderColor(f.colorKey),
                    ),
                    label: Text(f.name),
                    selected: _selectedFolderId == f.id,
                    onSelected: (_) => setState(() => _selectedFolderId = f.id),
                    visualDensity: VisualDensity.compact,
                    showCheckmark: false,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: ActionChip(
                  avatar: const Icon(
                    Icons.create_new_folder_outlined,
                    size: 14,
                  ),
                  label: Text(s.newFolder),
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ManageFoldersScreen(
                          controller: ctrl,
                          initialScope: VaultFolderScope.vault,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _refreshLockDxVault,
            child: filtered.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(28),
                    children: <Widget>[
                      const SizedBox(height: 32),
                      Icon(Icons.cloud_outlined, size: 48, color: c.cyan),
                      const SizedBox(height: 12),
                      Text(
                        s.noVaultItems,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        s.noVaultItemsHint,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 13,
                          height: 1.4,
                        ),
                      ),
                    ],
                  )
                : ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 92),
                    itemCount: filtered.length,
                    itemBuilder: (context, idx) {
                      final item = filtered[idx];
                      final progress = ctrl.transferProgressFor(item.id);
                      final isUploading = ctrl.isItemUploading(item.id);
                      final isApk =
                          item.type == VaultItemType.apk ||
                          item.extension.toLowerCase() == 'apk';

                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => _handleItemTap(item),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
                            child: Column(
                              children: <Widget>[
                                Row(
                                  children: <Widget>[
                                    if (item.type == VaultItemType.photo &&
                                        item.hasLocalCopy &&
                                        File(item.localPath!).existsSync())
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(12),
                                        child: Image.file(
                                          File(item.localPath!),
                                          width: 46,
                                          height: 46,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) =>
                                              VaultTypeBadge(
                                                type: item.type,
                                                size: 46,
                                              ),
                                        ),
                                      )
                                    else
                                      VaultTypeBadge(type: item.type, size: 46),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: <Widget>[
                                          Text(
                                            item.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: c.textPrimary,
                                              fontWeight: FontWeight.w700,
                                              fontSize: 14.5,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            '${_folderLabel(item)} • ${FileNameHelper.formatBytes(item.sizeBytes)}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: c.textSecondary,
                                              fontSize: 12,
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          SyncStatusBadge(
                                            status: item.syncStatus,
                                            label: s.syncStatusLabel(
                                              item.syncStatus,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    PopupMenuButton<String>(
                                      icon: Icon(
                                        Icons.more_vert_rounded,
                                        color: c.textSecondary,
                                      ),
                                      onSelected: (action) async {
                                        switch (action) {
                                          case 'open_drive':
                                            await _openDriveUrl(
                                              item.webViewLink,
                                            );
                                          case 'save_downloads':
                                            await _saveToDownloads(item);
                                          case 'share':
                                            await _shareItem(item);
                                          case 'rename':
                                            await _showRenameDialog(item);
                                          case 'move':
                                            await _showMoveDialog(item);
                                          case 'transfer':
                                            await _handleTransferAction(item);
                                          case 'remove_local':
                                            await ctrl.removeLocalMediaCopy(
                                              item,
                                            );
                                          case 'delete':
                                            await ctrl.softDeleteVaultItem(
                                              item,
                                            );
                                            if (!context.mounted) return;
                                            ScaffoldMessenger.of(context)
                                                .showSnackBar(
                                                  SnackBar(
                                                    content: Text(s.movedToBin),
                                                  ),
                                                );
                                        }
                                      },
                                      itemBuilder: (_) =>
                                          <PopupMenuEntry<String>>[
                                            if (isApk && item.hasLocalCopy)
                                              PopupMenuItem<String>(
                                                value: 'save_downloads',
                                                child: Text(s.saveToDownloads),
                                              ),
                                            if (item.hasLocalCopy)
                                              PopupMenuItem<String>(
                                                value: 'share',
                                                child: Text(s.shareFile),
                                              ),
                                            if (item.driveFileId != null)
                                              PopupMenuItem<String>(
                                                value: 'open_drive',
                                                child: Text(s.openInDrive),
                                              ),
                                            PopupMenuItem<String>(
                                              value: 'transfer',
                                              child: Text(
                                                item.hasLocalCopy
                                                    ? s.uploadToDrive
                                                    : s.downloadFromDrive,
                                              ),
                                            ),
                                            PopupMenuItem<String>(
                                              value: 'rename',
                                              child: Text(s.rename),
                                            ),
                                            PopupMenuItem<String>(
                                              value: 'move',
                                              child: Text(s.moveToFolder),
                                            ),
                                            if (item.hasLocalCopy &&
                                                item.driveFileId != null)
                                              PopupMenuItem<String>(
                                                value: 'remove_local',
                                                child: Text(s.removeLocalCopy),
                                              ),
                                            const PopupMenuDivider(),
                                            PopupMenuItem<String>(
                                              value: 'delete',
                                              child: Text(
                                                s.deleteToBin,
                                                style: TextStyle(
                                                  color: c.danger,
                                                ),
                                              ),
                                            ),
                                          ],
                                    ),
                                  ],
                                ),
                                if (progress != null) ...<Widget>[
                                  const SizedBox(height: 10),
                                  Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                          child: LinearProgressIndicator(
                                            value: progress,
                                            minHeight: 5,
                                            backgroundColor: c.surfaceElevated,
                                            color: isUploading
                                                ? c.cyan
                                                : c.purple,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          isUploading
                                              ? s.uploadingPercent(
                                                  (progress * 100).round(),
                                                )
                                              : s.downloadingPercent(
                                                  (progress * 100).round(),
                                                ),
                                          style: TextStyle(
                                            color: c.cyan,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildAllDriveBody(BuildContext context) {
    final c = context.aiColors;
    final ctrl = widget.controller;
    final s = ctrl.strings;
    final crumbs = ctrl.allDriveBreadcrumbs;
    final currentParent = crumbs.isNotEmpty ? crumbs.last : null;
    final items = ctrl.allDriveItems;

    return Column(
      children: <Widget>[
        // Read-only notice + breadcrumbs
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
          child: Row(
            children: <Widget>[
              Icon(Icons.visibility_outlined, size: 15, color: c.cyan),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  s.allDriveReadOnlyNote,
                  style: TextStyle(color: c.textSecondary, fontSize: 11.5),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: crumbs.length,
            separatorBuilder: (_, _) => Icon(
              Icons.chevron_right_rounded,
              size: 16,
              color: c.textSecondary,
            ),
            itemBuilder: (_, idx) {
              final crumb = crumbs[idx];
              final isLast = idx == crumbs.length - 1;
              return ActionChip(
                avatar: idx == 0
                    ? Icon(Icons.cloud_outlined, size: 14, color: c.blue)
                    : null,
                label: Text(
                  crumb.name,
                  style: TextStyle(
                    fontWeight: isLast ? FontWeight.w700 : FontWeight.w500,
                    fontSize: 12,
                  ),
                ),
                visualDensity: VisualDensity.compact,
                onPressed: isLast
                    ? null
                    : () => ctrl.loadAllDriveFolder(
                        parentId: crumb.id,
                        folderName: crumb.name,
                      ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        if (ctrl.allDriveError != null || ctrl.allDriveScopeDenied)
          _buildErrorCard(
            hint: ctrl.allDriveScopeDenied ? s.allDriveScopeHint : null,
            message: ctrl.allDriveError ?? '',
            onRetry: () => ctrl.loadAllDriveFolder(
              parentId: currentParent?.id,
              folderName: currentParent?.name,
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => ctrl.loadAllDriveFolder(
              parentId: currentParent?.id,
              folderName: currentParent?.name,
            ),
            child: ctrl.allDriveLoading && items.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : items.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(28),
                    children: <Widget>[
                      const SizedBox(height: 32),
                      Icon(
                        Icons.folder_open_outlined,
                        size: 46,
                        color: c.textSecondary,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        s.driveEmptyFolder,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  )
                : ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                    itemCount: items.length + (ctrl.allDriveHasMore ? 1 : 0),
                    itemBuilder: (_, idx) {
                      if (idx >= items.length) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Center(
                            child: OutlinedButton.icon(
                              onPressed: ctrl.allDriveLoading
                                  ? null
                                  : () => ctrl.loadAllDriveFolder(
                                      parentId: currentParent?.id,
                                      folderName: currentParent?.name,
                                      loadMore: true,
                                    ),
                              icon: ctrl.allDriveLoading
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.expand_more_rounded),
                              label: Text(s.loadMore),
                            ),
                          ),
                        );
                      }

                      final entry = items[idx];
                      final modStr = entry.modifiedTime != null
                          ? DateFormat('MMM d, y')
                                .format(entry.modifiedTime!.toLocal())
                          : null;
                      final subtitleParts = <String>[
                        if (!entry.isFolder && entry.sizeBytes > 0)
                          FileNameHelper.formatBytes(entry.sizeBytes),
                        ?modStr,
                      ];

                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          leading: entry.isFolder
                              ? Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    color: c.blue.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(
                                    Icons.folder_rounded,
                                    color: c.blue,
                                  ),
                                )
                              : VaultTypeBadge(
                                  type: entry.inferredType,
                                  size: 42,
                                ),
                          title: Text(
                            entry.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: c.textPrimary,
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                          subtitle: subtitleParts.isNotEmpty
                              ? Text(
                                  subtitleParts.join(' • '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: c.textSecondary,
                                    fontSize: 12,
                                  ),
                                )
                              : null,
                          trailing: Icon(
                            entry.isFolder
                                ? Icons.chevron_right_rounded
                                : Icons.open_in_new_rounded,
                            size: 19,
                            color: c.textSecondary,
                          ),
                          onTap: () {
                            if (entry.isFolder) {
                              ctrl.loadAllDriveFolder(
                                parentId: entry.id,
                                folderName: entry.name,
                              );
                            } else {
                              _openDriveUrl(entry.webViewLink);
                            }
                          },
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.controller.strings;

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: _showAllDrive
          ? null
          : AiGradientFab(tooltip: s.importFile, onPressed: _showImportSheet),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: Row(
              children: <Widget>[
                AiFilterChip(
                  label: s.lockdxVaultTab,
                  selected: !_showAllDrive,
                  onTap: () => _switchMode(false),
                ),
                const SizedBox(width: 8),
                AiFilterChip(
                  label: s.allDriveTab,
                  selected: _showAllDrive,
                  onTap: () => _switchMode(true),
                ),
              ],
            ),
          ),
          Expanded(
            child: _showAllDrive
                ? _buildAllDriveBody(context)
                : _buildLockDxVaultBody(context),
          ),
        ],
      ),
    );
  }
}

Uint8List _toUint8List(List<int> input) {
  return input is Uint8List ? input : Uint8List.fromList(input);
}
