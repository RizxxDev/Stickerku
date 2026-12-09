import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/sticker_item.dart';
import '../models/sticker_pack.dart';
import '../services/audio_service.dart';
import '../services/sticker_archive_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/checkerboard_painter.dart';
import '../widgets/export_options_sheet.dart';
import '../widgets/import_preview_sheet.dart';
import '../widgets/sound_sticker_wa_sheet.dart';
import '../widgets/whatsapp_export_helper.dart';

class PackDetailScreen extends StatefulWidget {
  final StickerPack pack;
  final Future<void> Function(String packId) onAddMoreSticker;
  final StorageService storage;

  const PackDetailScreen({
    super.key,
    required this.pack,
    required this.onAddMoreSticker,
    this.storage = const StorageService(),
  });

  @override
  State<PackDetailScreen> createState() => _PackDetailScreenState();
}

class _PackDetailScreenState extends State<PackDetailScreen> {
  late StickerPack _pack;
  String? _packDirPath;
  final _audioService = AudioService();
  String? _playingStickerId;
  StreamSubscription<PlayerState>? _playerSub;

  @override
  void initState() {
    super.initState();
    _pack = widget.pack;
    _resolveDir();
    _playerSub = _audioService.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      if (state != PlayerState.playing) {
        setState(() => _playingStickerId = null);
      }
    });
  }

  Future<void> _resolveDir() async {
    final dir = await widget.storage.getPackDir(_pack.identifier);
    if (mounted) setState(() => _packDirPath = dir.path);
  }

  Future<void> _reloadPack() async {
    final packs = await widget.storage.loadPacks();
    final updated =
        packs.where((p) => p.identifier == _pack.identifier).firstOrNull;
    if (!mounted) return;
    if (updated == null) {
      Navigator.pop(context, true);
    } else {
      setState(() => _pack = updated);
    }
  }

  Future<void> _togglePlay(StickerItem item) async {
    if (!item.hasAudio) return;
    HapticFeedback.selectionClick();
    if (_playingStickerId == item.id) {
      await _audioService.stopPlayback();
      setState(() => _playingStickerId = null);
    } else {
      setState(() => _playingStickerId = item.id);
      await _audioService.playAudio(item.audioPath!);
    }
  }

  Future<void> _importIntoCurrentPack() async {
    HapticFeedback.lightImpact();
    final picked = await FilePicker.pickFile(
      dialogTitle: 'Import Stiker / Pack ke "${_pack.name}"',
      type: FileType.custom,
      allowedExtensions: const ['wastickers', 'stikerku', 'zip', 'webp', 'png', 'jpg', 'jpeg'],
    );
    if (picked == null || picked.path == null || !mounted) return;
    try {
      final archiveService = StickerArchiveService(storage: widget.storage);
      final inspection = await archiveService.inspectImportFile(picked.path!);
      if (!mounted) return;
      final existing = await widget.storage.loadPacks();
      if (!mounted) return;
      final imported = await ImportPreviewSheet.show(
        context,
        inspection: inspection,
        existingPacks: existing,
        archiveService: archiveService,
        preselectedMergePackId: _pack.identifier,
      );
      if (imported != null && imported.isNotEmpty) {
        await _reloadPack();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Stiker berhasil di-import!')),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal mengimpor stiker: $e')),
        );
      }
    }
  }

  Future<void> _deleteSticker(StickerItem item) async {
    final tokens = AppTheme.tokens(context);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: tokens.surfaceCard,
        title: const Text('Hapus Stiker?'),
        content: Text('Hapus "${item.name}" dari pack "${_pack.name}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: tokens.dangerCoral,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    HapticFeedback.mediumImpact();
    final updated = await widget.storage.deleteStickerFromPack(
      packIdentifier: _pack.identifier,
      stickerId: item.id,
    );
    if (!mounted) return;
    if (updated == null) {
      Navigator.pop(context, true);
    } else {
      setState(() => _pack = updated);
    }
  }

  Future<void> _deletePack() async {
    final tokens = AppTheme.tokens(context);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: tokens.surfaceCard,
        title: const Text('Hapus Sticker Pack?'),
        content: Text(
          'Semua ${_pack.stickerCount} stiker di pack "${_pack.name}" akan dihapus permanen.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: tokens.dangerCoral,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus Pack'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    HapticFeedback.mediumImpact();
    await widget.storage.deletePack(_pack.identifier);
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _handleAddToWhatsApp() async {
    HapticFeedback.lightImpact();
    final res = await WhatsAppExportHelper.addPackWithFlexibleFlow(
      context: context,
      pack: _pack,
      storage: widget.storage,
    );
    if (!mounted) return;
    if (res.updatedPack != null) {
      setState(() => _pack = res.updatedPack!);
    }
    if (res.wantsAddMore) {
      await widget.onAddMoreSticker(_pack.identifier);
      await _reloadPack();
    }
  }

  void _openStickerPreviewModal(StickerItem item, String? imgPath) {
    HapticFeedback.selectionClick();
    showDialog<void>(
      context: context,
      builder: (ctx) => _StickerPreviewDialog(
        item: item,
        fallbackImagePath: imgPath,
        audioService: _audioService,
        playingStickerId: _playingStickerId,
        onToggleAudio: () => _togglePlay(item),
        onOpenSoundStickerWa: () {
          Navigator.pop(ctx);
          SoundStickerWaSheet.show(
            context,
            item: item,
            pack: _pack,
            storage: widget.storage,
          );
        },
        onOpenExport: () {
          Navigator.pop(ctx);
          ExportOptionsSheet.showForSticker(
            context,
            pack: _pack,
            item: item,
            storage: widget.storage,
          );
        },
        onDelete: () {
          Navigator.pop(ctx);
          _deleteSticker(item);
        },
      ),
    );
  }

  @override
  void dispose() {
    _playerSub?.cancel();
    _audioService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;
    final progress = (_pack.stickerCount / StickerPack.minWhatsAppStickers)
        .clamp(0.0, 1.0);

    return Scaffold(
      appBar: AppBar(
        title: Text(_pack.name),
        actions: [
          IconButton(
            onPressed: _importIntoCurrentPack,
            icon: const Icon(Icons.file_download_rounded),
            tooltip: 'Import Stiker',
          ),
          IconButton(
            onPressed: () => ExportOptionsSheet.showForPack(
              context,
              pack: _pack,
              storage: widget.storage,
            ),
            icon: const Icon(Icons.ios_share_rounded),
            tooltip: 'Export Pack (.wastickers)',
          ),
          IconButton(
            onPressed: _deletePack,
            icon: const Icon(Icons.delete_outline_rounded),
            tooltip: 'Hapus Pack',
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Container(
              margin: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.sm,
                AppSpacing.lg,
                AppSpacing.md,
              ),
              padding: const EdgeInsets.all(AppSpacing.lg),
              decoration: BoxDecoration(
                color: tokens.surfaceCard,
                borderRadius: BorderRadius.circular(AppRadius.lg),
                border: Border.all(color: tokens.borderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Author by ${_pack.author}',
                              style: textTheme.bodyMedium?.copyWith(
                                color: tokens.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: 6,
                              children: [
                                _InfoTag(
                                  label: _pack.isAnimated
                                      ? 'Pack Bergerak'
                                      : 'Pack Statis',
                                  color: _pack.isAnimated
                                      ? tokens.animatedViolet
                                      : tokens.emeraldBright,
                                ),
                                _InfoTag(
                                  label: '${_pack.stickerCount}/30 Stiker',
                                  color: _pack.isReadyForWhatsApp
                                      ? tokens.emeraldBright
                                      : tokens.audioAmber,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (!_pack.isFull) ...[
                        const SizedBox(width: AppSpacing.sm),
                        OutlinedButton.icon(
                          onPressed: () async {
                            HapticFeedback.lightImpact();
                            await widget.onAddMoreSticker(_pack.identifier);
                            await _reloadPack();
                          },
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Tambah'),
                        ),
                      ],
                    ],
                  ),
                  if (!_pack.isReadyForWhatsApp) ...[
                    const SizedBox(height: AppSpacing.md),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 7,
                        backgroundColor: tokens.surfaceElevated,
                        valueColor: AlwaysStoppedAnimation<Color>(tokens.emerald),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Butuh ${_pack.missingForWhatsApp} stiker lagi untuk memenuhi syarat minimal 3 stiker WhatsApp.',
                      style: textTheme.bodySmall?.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  4,
                  AppSpacing.lg,
                  AppSpacing.lg,
                ),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: AppSpacing.md,
                  mainAxisSpacing: AppSpacing.md,
                  childAspectRatio: 0.78,
                ),
                itemCount: _pack.stickers.length,
                itemBuilder: (context, index) {
                  final item = _pack.stickers[index];
                  final imgPath = item.previewPngPath != null &&
                          File(item.previewPngPath!).existsSync()
                      ? item.previewPngPath!
                      : (_packDirPath != null
                          ? '$_packDirPath/${item.imageFile}'
                          : null);
                  final isPlaying = _playingStickerId == item.id;

                  return Semantics(
                    button: true,
                    label: 'Stiker ${item.name}. Ketuk untuk perbesar preview.',
                    child: Material(
                      color: tokens.surfaceCard,
                      borderRadius: BorderRadius.circular(18),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () => _openStickerPreviewModal(item, imgPath),
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: tokens.borderSubtle),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: ClipRRect(
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(17),
                                  ),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      CustomPaint(
                                        painter:
                                            CheckerboardPainter.forTokens(tokens),
                                      ),
                                      if (imgPath != null &&
                                          File(imgPath).existsSync())
                                        Padding(
                                          padding: const EdgeInsets.all(8),
                                          child: Image.file(
                                            File(imgPath),
                                            fit: BoxFit.contain,
                                          ),
                                        ),
                                      Positioned(
                                        top: 0,
                                        right: 0,
                                        child: IconButton(
                                          tooltip: 'Hapus ${item.name}',
                                          onPressed: () => _deleteSticker(item),
                                          icon: Container(
                                            padding: const EdgeInsets.all(6),
                                            decoration: BoxDecoration(
                                              color: tokens.surfaceBase
                                                  .withValues(alpha: 0.85),
                                              shape: BoxShape.circle,
                                            ),
                                            child: Icon(
                                              Icons.close_rounded,
                                              size: 16,
                                              color: tokens.textPrimary,
                                            ),
                                          ),
                                        ),
                                      ),
                                      if (item.hasAudio)
                                        Positioned(
                                          bottom: 4,
                                          left: 4,
                                          child: Semantics(
                                            button: true,
                                            label: isPlaying
                                                ? 'Stop audio ${item.name}'
                                                : 'Putar audio ${item.name}',
                                            child: InkWell(
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                              onTap: () => _togglePlay(item),
                                              child: ConstrainedBox(
                                                constraints:
                                                    const BoxConstraints(
                                                  minHeight: 48,
                                                  minWidth: 48,
                                                ),
                                                child: Center(
                                                  child: Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 10,
                                                      vertical: 6,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      color: tokens.audioAmber,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                        12,
                                                      ),
                                                    ),
                                                    child: Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Icon(
                                                          isPlaying
                                                              ? Icons
                                                                  .stop_rounded
                                                              : Icons
                                                                  .volume_up_rounded,
                                                          size: 15,
                                                          color:
                                                              tokens.onAudioAmber,
                                                        ),
                                                        const SizedBox(width: 4),
                                                        Text(
                                                          isPlaying
                                                              ? 'Stop'
                                                              : 'Audio',
                                                          style: textTheme
                                                              .labelSmall
                                                              ?.copyWith(
                                                            color: tokens
                                                                .onAudioAmber,
                                                            fontWeight:
                                                                FontWeight.w800,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  10,
                                  4,
                                  4,
                                  4,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        item.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: textTheme.labelLarge?.copyWith(
                                          fontSize: 13.5,
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      onPressed: () =>
                                          ExportOptionsSheet.showForSticker(
                                        context,
                                        pack: _pack,
                                        item: item,
                                        storage: widget.storage,
                                      ),
                                      icon: Icon(
                                        Icons.ios_share_rounded,
                                        size: 20,
                                        color: item.hasAudio
                                            ? tokens.audioAmber
                                            : tokens.textSecondary,
                                      ),
                                      tooltip: 'Export / Sound Sticker',
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                4,
                AppSpacing.lg,
                AppSpacing.lg,
              ),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _handleAddToWhatsApp,
                  icon: const Icon(Icons.send_to_mobile_rounded),
                  label: Text(
                    _pack.isReadyForWhatsApp
                        ? 'Add Pack ke WhatsApp'
                        : 'Add ke WhatsApp (Butuh ${_pack.missingForWhatsApp} Lagi)',
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StickerPreviewDialog extends StatefulWidget {
  final StickerItem item;
  final String? fallbackImagePath;
  final AudioService audioService;
  final String? playingStickerId;
  final Future<void> Function() onToggleAudio;
  final VoidCallback onOpenSoundStickerWa;
  final VoidCallback onOpenExport;
  final VoidCallback onDelete;

  const _StickerPreviewDialog({
    required this.item,
    required this.fallbackImagePath,
    required this.audioService,
    required this.playingStickerId,
    required this.onToggleAudio,
    required this.onOpenSoundStickerWa,
    required this.onOpenExport,
    required this.onDelete,
  });

  @override
  State<_StickerPreviewDialog> createState() => _StickerPreviewDialogState();
}

class _StickerPreviewDialogState extends State<_StickerPreviewDialog> {
  late final List<String> _frames;
  int _frameIndex = 0;
  Timer? _frameTimer;
  bool _isPlaying = false;
  StreamSubscription<PlayerState>? _sub;

  @override
  void initState() {
    super.initState();
    _frames = widget.item.renderedFramePaths
        .where((p) => File(p).existsSync())
        .toList();
    _isPlaying = widget.playingStickerId == widget.item.id;
    _sub = widget.audioService.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      setState(() => _isPlaying = state == PlayerState.playing);
    });
    if (_frames.length > 1) {
      _frameTimer = Timer.periodic(
        Duration(milliseconds: widget.item.frameDurationMs.clamp(60, 350)),
        (_) {
          if (!mounted || _frames.isEmpty) return;
          setState(() => _frameIndex = (_frameIndex + 1) % _frames.length);
        },
      );
    }
  }

  Future<void> _handleSyncedToggle() async {
    if (!_isPlaying && _frames.isNotEmpty) {
      setState(() => _frameIndex = 0);
    }
    await widget.onToggleAudio();
  }

  @override
  void dispose() {
    _frameTimer?.cancel();
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;
    final activePath = _frames.isNotEmpty
        ? _frames[_frameIndex % _frames.length]
        : widget.fallbackImagePath;

    return Dialog(
      backgroundColor: tokens.surfaceCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        side: BorderSide(color: tokens.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.item.name, style: textTheme.titleLarge),
                      const SizedBox(height: 2),
                      Text(
                        widget.item.type.label,
                        style: textTheme.bodySmall?.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Tutup preview',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Center(
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  color: tokens.studioCanvasBg,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  border: Border.all(color: tokens.borderSubtle),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(19),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CustomPaint(
                        painter: CheckerboardPainter.forTokens(
                          tokens,
                          forceDarkStudio: true,
                        ),
                      ),
                      if (activePath != null && File(activePath).existsSync())
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Image.file(
                            File(activePath),
                            gaplessPlayback: true,
                            fit: BoxFit.contain,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            if (widget.item.hasAudio) ...[
              OutlinedButton.icon(
                onPressed: _handleSyncedToggle,
                icon: Icon(
                  _isPlaying ? Icons.stop_rounded : Icons.volume_up_rounded,
                  color: tokens.audioAmber,
                ),
                label: Text(
                  _isPlaying ? 'Hentikan Audio' : 'Putar Sinkron',
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              ElevatedButton.icon(
                onPressed: widget.onOpenSoundStickerWa,
                style: ElevatedButton.styleFrom(
                  backgroundColor: tokens.audioAmber,
                  foregroundColor: tokens.onAudioAmber,
                ),
                icon: const Icon(Icons.send_to_mobile_rounded),
                label: const Text('Buat Sound Sticker Asli di WA'),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            OutlinedButton.icon(
              onPressed: widget.onOpenExport,
              icon: const Icon(Icons.ios_share_rounded),
              label: const Text('Export / Simpan Stiker'),
            ),
            const SizedBox(height: AppSpacing.xs),
            TextButton.icon(
              onPressed: widget.onDelete,
              style: TextButton.styleFrom(
                foregroundColor: tokens.dangerCoral,
              ),
              icon: const Icon(Icons.delete_outline_rounded),
              label: const Text('Hapus Stiker Ini'),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoTag extends StatelessWidget {
  final String label;
  final Color color;

  const _InfoTag({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Text(
        label,
        style: textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
      ),
    );
  }
}
