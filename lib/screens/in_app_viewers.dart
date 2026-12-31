import 'dart:io';

import 'package:chewie/chewie.dart';
import 'package:flutter/services.dart';
import 'package:flutter_pdfview/flutter_pdfview.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../i18n/app_strings.dart';
import '../theme/app_theme.dart';

/// Shared item descriptor passed into LockDX built-in viewers.
class ViewerMediaRef {
  const ViewerMediaRef({
    required this.filePath,
    required this.fileName,
    required this.mimeType,
    this.driveFileId,
    this.webViewLink,
  });

  final String filePath;
  final String fileName;
  final String mimeType;
  final String? driveFileId;
  final String? webViewLink;
}

Future<void> _shareLocalFile(ViewerMediaRef item) async {
  await SharePlus.instance.share(
    ShareParams(
      files: <XFile>[
        XFile(item.filePath, name: item.fileName, mimeType: item.mimeType),
      ],
    ),
  );
}

Future<void> _openExternally(
  BuildContext context,
  ViewerMediaRef item,
  AppStrings s,
) async {
  final res = await OpenFilex.open(item.filePath, type: item.mimeType);
  if (res.type != ResultType.done && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res.type == ResultType.noAppToOpen ? s.noAppToOpen : res.message,
        ),
      ),
    );
  }
}

/// Full-screen swipeable photo gallery with pinch/double-tap zoom.
class PhotoGalleryViewerScreen extends StatefulWidget {
  const PhotoGalleryViewerScreen({
    super.key,
    required this.items,
    required this.initialIndex,
    required this.strings,
    required this.onSaveToDownloads,
    required this.onOpenInDrive,
  });

  final List<ViewerMediaRef> items;
  final int initialIndex;
  final AppStrings strings;
  final Future<void> Function(ViewerMediaRef item) onSaveToDownloads;
  final Future<void> Function(ViewerMediaRef item) onOpenInDrive;

  @override
  State<PhotoGalleryViewerScreen> createState() =>
      _PhotoGalleryViewerScreenState();
}

class _PhotoGalleryViewerScreenState extends State<PhotoGalleryViewerScreen> {
  late final PageController _pageController;
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex.clamp(0, widget.items.length - 1);
    _pageController = PageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  ViewerMediaRef get _current => widget.items[_currentIndex];

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black.withValues(alpha: 0.72),
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              _current.fileName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, color: Colors.white),
            ),
            if (widget.items.length > 1)
              Text(
                '${_currentIndex + 1} / ${widget.items.length}',
                style: const TextStyle(fontSize: 11.5, color: Colors.white70),
              ),
          ],
        ),
        actions: <Widget>[
          IconButton(
            tooltip: s.shareFile,
            icon: const Icon(Icons.share_rounded),
            onPressed: () => _shareLocalFile(_current),
          ),
          IconButton(
            tooltip: s.saveToDownloads,
            icon: const Icon(Icons.download_rounded),
            onPressed: () => widget.onSaveToDownloads(_current),
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'open_with') {
                await _openExternally(context, _current, s);
              } else if (v == 'open_drive') {
                await widget.onOpenInDrive(_current);
              }
            },
            itemBuilder: (_) => <PopupMenuEntry<String>>[
              PopupMenuItem<String>(
                value: 'open_with',
                child: Text(s.openWith),
              ),
              if (_current.driveFileId != null || _current.webViewLink != null)
                PopupMenuItem<String>(
                  value: 'open_drive',
                  child: Text(s.openInDrive),
                ),
            ],
          ),
        ],
      ),
      body: PageView.builder(
        controller: _pageController,
        itemCount: widget.items.length,
        onPageChanged: (i) => setState(() => _currentIndex = i),
        itemBuilder: (_, idx) =>
            _ZoomablePhotoPage(filePath: widget.items[idx].filePath),
      ),
    );
  }
}

class _ZoomablePhotoPage extends StatefulWidget {
  const _ZoomablePhotoPage({required this.filePath});
  final String filePath;

  @override
  State<_ZoomablePhotoPage> createState() => _ZoomablePhotoPageState();
}

class _ZoomablePhotoPageState extends State<_ZoomablePhotoPage> {
  final _transformCtrl = TransformationController();

  @override
  void dispose() {
    _transformCtrl.dispose();
    super.dispose();
  }

  void _handleDoubleTap() {
    if (_transformCtrl.value != Matrix4.identity()) {
      _transformCtrl.value = Matrix4.identity();
    } else {
      _transformCtrl.value = Matrix4.diagonal3Values(2.4, 2.4, 1.0);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onDoubleTap: _handleDoubleTap,
      child: InteractiveViewer(
        transformationController: _transformCtrl,
        minScale: 1.0,
        maxScale: 5.0,
        child: Center(
          child: Image.file(
            File(widget.filePath),
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const Icon(
              Icons.broken_image_outlined,
              color: Colors.white54,
              size: 64,
            ),
          ),
        ),
      ),
    );
  }
}

/// Built-in video player powered by `video_player` + `chewie`, with
/// visible `Open with...` fallback for codecs better suited to VLC/MX Player.
class VideoPlayerViewerScreen extends StatefulWidget {
  const VideoPlayerViewerScreen({
    super.key,
    required this.item,
    required this.strings,
    required this.onSaveToDownloads,
    required this.onOpenInDrive,
  });

  final ViewerMediaRef item;
  final AppStrings strings;
  final Future<void> Function(ViewerMediaRef item) onSaveToDownloads;
  final Future<void> Function(ViewerMediaRef item) onOpenInDrive;

  @override
  State<VideoPlayerViewerScreen> createState() =>
      _VideoPlayerViewerScreenState();
}

class _VideoPlayerViewerScreenState extends State<VideoPlayerViewerScreen> {
  VideoPlayerController? _videoCtrl;
  ChewieController? _chewieCtrl;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initPlayer();
  }

  Future<void> _initPlayer() async {
    try {
      final ctrl = VideoPlayerController.file(File(widget.item.filePath));
      await ctrl.initialize();
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      final chewie = ChewieController(
        videoPlayerController: ctrl,
        autoPlay: true,
        looping: false,
        allowFullScreen: true,
        allowPlaybackSpeedChanging: true,
        playbackSpeeds: const <double>[0.5, 0.75, 1.0, 1.25, 1.5, 2.0],
        allowedScreenSleep: false,
      );
      setState(() {
        _videoCtrl = ctrl;
        _chewieCtrl = chewie;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    }
  }

  @override
  void dispose() {
    _chewieCtrl?.dispose();
    _videoCtrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final c = context.aiColors;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          widget.item.fileName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15, color: Colors.white),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: s.shareFile,
            icon: const Icon(Icons.share_rounded),
            onPressed: () => _shareLocalFile(widget.item),
          ),
          IconButton(
            tooltip: s.saveToDownloads,
            icon: const Icon(Icons.download_rounded),
            onPressed: () => widget.onSaveToDownloads(widget.item),
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'open_drive') {
                await widget.onOpenInDrive(widget.item);
              }
            },
            itemBuilder: (_) => <PopupMenuEntry<String>>[
              PopupMenuItem<String>(
                value: 'open_with',
                onTap: () => _openExternally(context, widget.item, s),
                child: Text(s.openWith),
              ),
              if (widget.item.driveFileId != null ||
                  widget.item.webViewLink != null)
                PopupMenuItem<String>(
                  value: 'open_drive',
                  child: Text(s.openInDrive),
                ),
            ],
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: Center(
              child: _error != null
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const Icon(
                            Icons.videocam_off_outlined,
                            color: Colors.white70,
                            size: 56,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12.5,
                            ),
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: () =>
                                _openExternally(context, widget.item, s),
                            icon: const Icon(Icons.open_in_new_rounded),
                            label: Text(s.openWith),
                          ),
                        ],
                      ),
                    )
                  : _chewieCtrl != null
                  ? Chewie(controller: _chewieCtrl!)
                  : CircularProgressIndicator(color: c.cyan),
            ),
          ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              color: Colors.black,
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      s.videoFallbackHint,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white38),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => _openExternally(context, widget.item, s),
                    icon: const Icon(Icons.open_in_new_rounded, size: 15),
                    label: Text(s.openWith),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Built-in PDF viewer powered by `flutter_pdfview` v2.11.0 (`androidx.pdf`).
class PdfViewerScreen extends StatefulWidget {
  const PdfViewerScreen({
    super.key,
    required this.item,
    required this.strings,
    required this.onSaveToDownloads,
    required this.onOpenInDrive,
  });

  final ViewerMediaRef item;
  final AppStrings strings;
  final Future<void> Function(ViewerMediaRef item) onSaveToDownloads;
  final Future<void> Function(ViewerMediaRef item) onOpenInDrive;

  @override
  State<PdfViewerScreen> createState() => _PdfViewerScreenState();
}

class _PdfViewerScreenState extends State<PdfViewerScreen> {
  int _pageCount = 0;
  int _currentPage = 0;
  String? _error;

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final c = context.aiColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              widget.item.fileName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15),
            ),
            if (_pageCount > 0)
              Text(
                '${_currentPage + 1} / $_pageCount',
                style: TextStyle(color: c.textSecondary, fontSize: 11.5),
              ),
          ],
        ),
        actions: <Widget>[
          IconButton(
            tooltip: s.shareFile,
            icon: const Icon(Icons.share_rounded),
            onPressed: () => _shareLocalFile(widget.item),
          ),
          IconButton(
            tooltip: s.saveToDownloads,
            icon: const Icon(Icons.download_rounded),
            onPressed: () => widget.onSaveToDownloads(widget.item),
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'open_with') {
                await _openExternally(context, widget.item, s);
              } else if (v == 'open_drive') {
                await widget.onOpenInDrive(widget.item);
              }
            },
            itemBuilder: (_) => <PopupMenuEntry<String>>[
              PopupMenuItem<String>(
                value: 'open_with',
                child: Text(s.openWith),
              ),
              if (widget.item.driveFileId != null ||
                  widget.item.webViewLink != null)
                PopupMenuItem<String>(
                  value: 'open_drive',
                  child: Text(s.openInDrive),
                ),
            ],
          ),
        ],
      ),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      Icons.picture_as_pdf_outlined,
                      size: 54,
                      color: c.danger,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: c.textSecondary, fontSize: 13),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () => _openExternally(context, widget.item, s),
                      icon: const Icon(Icons.open_in_new_rounded),
                      label: Text(s.openWith),
                    ),
                  ],
                ),
              ),
            )
          : PDFView(
              filePath: widget.item.filePath,
              enableSwipe: true,
              swipeHorizontal: false,
              autoSpacing: true,
              pageFling: false,
              pageSnap: false,
              nightMode: isDark,
              fitPolicy: FitPolicy.WIDTH,
              minZoom: 1.0,
              maxZoom: 4.0,
              onRender: (pages) {
                if (mounted && pages != null) {
                  setState(() => _pageCount = pages);
                }
              },
              onPageChanged: (page, total) {
                if (mounted) {
                  setState(() {
                    _currentPage = page ?? 0;
                    if (total != null) _pageCount = total;
                  });
                }
              },
              onError: (err) {
                if (mounted) setState(() => _error = err.toString());
              },
              onPageError: (_, err) {
                if (mounted) setState(() => _error = err.toString());
              },
            ),
    );
  }
}

/// Selectable plain-text / code viewer guarding files > 2 MB.
class TextCodeViewerScreen extends StatefulWidget {
  const TextCodeViewerScreen({
    super.key,
    required this.item,
    required this.strings,
    required this.onSaveToDownloads,
    required this.onOpenInDrive,
  });

  final ViewerMediaRef item;
  final AppStrings strings;
  final Future<void> Function(ViewerMediaRef item) onSaveToDownloads;
  final Future<void> Function(ViewerMediaRef item) onOpenInDrive;

  @override
  State<TextCodeViewerScreen> createState() => _TextCodeViewerScreenState();
}

class _TextCodeViewerScreenState extends State<TextCodeViewerScreen> {
  static const int _maxPreviewBytes = 2 * 1024 * 1024; // 2 MB

  String _content = '';
  bool _loading = true;
  bool _truncated = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadText();
  }

  Future<void> _loadText() async {
    try {
      final file = File(widget.item.filePath);
      final len = await file.length();
      if (len > _maxPreviewBytes) {
        final raf = await file.open();
        try {
          final bytes = await raf.read(_maxPreviewBytes);
          if (!mounted) return;
          setState(() {
            _content = String.fromCharCodes(bytes);
            _truncated = true;
            _loading = false;
          });
        } finally {
          await raf.close();
        }
      } else {
        final text = await file.readAsString();
        if (!mounted) return;
        setState(() {
          _content = text;
          _loading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final c = context.aiColors;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.item.fileName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: s.copyAll,
            icon: const Icon(Icons.copy_all_rounded),
            onPressed: _content.isEmpty
                ? null
                : () async {
                    await Clipboard.setData(ClipboardData(text: _content));
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(s.copied)));
                  },
          ),
          IconButton(
            tooltip: s.shareFile,
            icon: const Icon(Icons.share_rounded),
            onPressed: () => _shareLocalFile(widget.item),
          ),
          IconButton(
            tooltip: s.saveToDownloads,
            icon: const Icon(Icons.download_rounded),
            onPressed: () => widget.onSaveToDownloads(widget.item),
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'open_with') {
                await _openExternally(context, widget.item, s);
              } else if (v == 'open_drive') {
                await widget.onOpenInDrive(widget.item);
              }
            },
            itemBuilder: (_) => <PopupMenuEntry<String>>[
              PopupMenuItem<String>(
                value: 'open_with',
                child: Text(s.openWith),
              ),
              if (widget.item.driveFileId != null ||
                  widget.item.webViewLink != null)
                PopupMenuItem<String>(
                  value: 'open_drive',
                  child: Text(s.openInDrive),
                ),
            ],
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, style: TextStyle(color: c.danger)),
              ),
            )
          : Column(
              children: <Widget>[
                if (_truncated)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    color: c.warning.withValues(alpha: 0.14),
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
                            s.textPreviewTruncated,
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () =>
                              _openExternally(context, widget.item, s),
                          child: Text(s.openWith),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(14),
                    child: SelectableText(
                      _content,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12.5,
                        height: 1.45,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
