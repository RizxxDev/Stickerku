import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../models/editor_layer.dart';
import '../models/sticker_item.dart';
import '../models/sticker_pack.dart';
import '../models/sticker_type.dart';
import '../services/app_update_service.dart';
import '../services/audio_service.dart';
import '../services/native_bridge_service.dart';
import '../services/sticker_archive_service.dart';
import '../services/sticker_renderer.dart';
import '../services/storage_service.dart';
import '../services/theme_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_alerts.dart';
import '../widgets/checkerboard_painter.dart';
import '../widgets/export_options_sheet.dart';
import '../widgets/import_preview_sheet.dart';
import '../widgets/media_source_sheet.dart';
import '../widgets/sound_sticker_wa_sheet.dart';
import '../widgets/stiker_ui.dart';
import '../widgets/whatsapp_export_helper.dart';
import 'changelog_screen.dart';
import 'editor_screen.dart';
import 'pack_detail_screen.dart';
import 'video_trim_screen.dart';

class HomeScreen extends StatefulWidget {
  final StorageService storage;
  final ThemeController? themeController;
  final bool enableStartupUpdateCheck;

  const HomeScreen({
    super.key,
    this.storage = const StorageService(),
    this.themeController,
    this.enableStartupUpdateCheck = true,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _imagePicker = ImagePicker();
  final _audioService = AudioService();
  final _searchCtrl = TextEditingController();

  List<StickerPack> _packs = [];
  String? _rootDirPath;
  bool _isLoading = true;
  HomeFilter _activeFilter = HomeFilter.all;
  String _searchQuery = '';
  String? _playingStickerId;
  bool _waPaired = false;
  StreamSubscription<PlayerState>? _playerSub;

  @override
  void initState() {
    super.initState();
    _playerSub = _audioService.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      if (state != PlayerState.playing) {
        setState(() => _playingStickerId = null);
      }
    });
    NativeBridgeService.setIncomingFileListener((payload) {
      if (!mounted) return;
      _handleIncomingImportPath(payload.path);
    });
    _loadData();
    _refreshWaLinkStatus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkPendingIncomingFile();
      unawaited(StorageService.cleanupStaleTempCache());
      if (widget.enableStartupUpdateCheck) {
        unawaited(_checkForAppUpdateSilently());
      }
    });
  }

  Future<void> _checkForAppUpdateSilently() async {
    if (!await NativeBridgeService.isInternetAvailable()) return;
    final info = await AppUpdateService.checkForUpdate(respectDismissed: true);
    if (info != null && mounted) {
      await showAppUpdateAlert(context, info: info);
    }
  }

  Future<void> _refreshWaLinkStatus() async {
    final st = await NativeBridgeService.waBridgeGetStatus();
    if (mounted) {
      setState(() => _waPaired = st.isPaired);
    }
  }

  Future<void> _checkPendingIncomingFile() async {
    final pending = await NativeBridgeService.consumePendingIncomingFile();
    if (pending != null && mounted) {
      await _handleIncomingImportPath(pending.path);
    }
  }

  Future<void> _pickAndImportFile({required bool isPackMode}) async {
    HapticFeedback.lightImpact();
    final picked = await FilePicker.pickFile(
      dialogTitle: isPackMode
          ? 'Import Pack (.wastickers / .zip)'
          : 'Import Stiker (.webp / .png / .jpg)',
      type: FileType.custom,
      allowedExtensions: isPackMode
          ? const ['wastickers', 'stikerku', 'zip']
          : const ['webp', 'png', 'jpg', 'jpeg', 'wastickers', 'stikerku', 'zip'],
    );
    if (picked == null || picked.path == null || !mounted) return;
    await _handleIncomingImportPath(picked.path!);
  }

  Future<void> _handleIncomingImportPath(String filePath) async {
    try {
      final archiveService = StickerArchiveService(storage: widget.storage);
      final inspection = await archiveService.inspectImportFile(filePath);
      if (!mounted) return;
      final imported = await ImportPreviewSheet.show(
        context,
        inspection: inspection,
        existingPacks: _packs,
        archiveService: archiveService,
      );
      if (imported != null && imported.isNotEmpty) {
        await _loadData();
        if (mounted) {
          final count =
              imported.fold<int>(0, (sum, p) => sum + p.stickerCount);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Berhasil mengimpor ke ${imported.length} pack ($count total stiker)!',
              ),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal mengimpor file: $e')),
        );
      }
    }
  }

  Future<void> _showImportChoiceSheet() async {
    HapticFeedback.lightImpact();
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;
    final choice = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: tokens.surfaceCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl,
            AppSpacing.md,
            AppSpacing.xl,
            AppSpacing.xl,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SheetScaffoldHeader(
                title: 'Import Stiker ke StikerKu',
                subtitle:
                    'Mendukung file .wastickers, .zip, .webp (statis/animasi), PNG, dan JPG.',
                icon: Icons.file_download_rounded,
              ),
              const SizedBox(height: AppSpacing.lg),
              StudioSurfaceCard(
                padding: EdgeInsets.zero,
                onTap: () => Navigator.pop(ctx, true),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      TintedIconWell(
                        icon: Icons.folder_zip_rounded,
                        color: tokens.emeraldBright,
                        isCircle: true,
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Import Pack (.wastickers / .zip)',
                              style: textTheme.titleSmall,
                            ),
                            Text(
                              'Muat seluruh stiker, metadata, & audio',
                              style: textTheme.bodySmall?.copyWith(
                                color: tokens.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: tokens.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              StudioSurfaceCard(
                padding: EdgeInsets.zero,
                onTap: () => Navigator.pop(ctx, false),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      TintedIconWell(
                        icon: Icons.sticky_note_2_rounded,
                        color: tokens.audioAmber,
                        isCircle: true,
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Import Stiker Tunggal (.webp / Gambar)',
                              style: textTheme.titleSmall,
                            ),
                            Text(
                              'Otomatis normalisasi ke 512×512 WebP',
                              style: textTheme.bodySmall?.copyWith(
                                color: tokens.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: tokens.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    await _pickAndImportFile(isPackMode: choice);
  }

  Future<void> _loadData() async {
    final root = await widget.storage.getRootDir();
    final packs = await widget.storage.loadPacks();
    if (!mounted) return;
    setState(() {
      _rootDirPath = root.path;
      _packs = packs;
      _isLoading = false;
    });
  }

  List<StickerPack> get _filteredPacks {
    final query = _searchQuery.trim().toLowerCase();
    return _packs.where((pack) {
      final matchesFilter = switch (_activeFilter) {
        HomeFilter.all => true,
        HomeFilter.noAudio =>
          !pack.isAnimated &&
              pack.stickers.any((s) => s.type == StickerType.noAudio),
        HomeFilter.withAudio => pack.stickers.any((s) => s.hasAudio),
        HomeFilter.animated => pack.isAnimated,
      };
      if (!matchesFilter) return false;
      if (query.isEmpty) return true;
      return pack.name.toLowerCase().contains(query) ||
          pack.author.toLowerCase().contains(query);
    }).toList();
  }

  Future<void> _startCreateStickerFlow({String? targetPackId}) async {
    final targetPackName = targetPackId == null
        ? null
        : _packs
            .where((p) => p.identifier == targetPackId)
            .firstOrNull
            ?.name;

    final choice = await MediaSourceSheet.show(
      context,
      targetPackName: targetPackName,
    );
    if (choice == null || !mounted) return;
    await _handleMediaSourceChoice(choice, targetPackId: targetPackId);
  }

  Future<void> _handleMediaSourceChoice(
    MediaSourceChoice choice, {
    String? targetPackId,
  }) async {
    try {
      switch (choice) {
        case MediaSourceChoice.galleryPhoto:
          final xFile = await _imagePicker.pickImage(
            source: ImageSource.gallery,
            maxWidth: 1600,
            maxHeight: 1600,
          );
          if (xFile == null || !mounted) return;
          await _openEditor(
            EditorDocument(sourceFramePaths: [xFile.path]),
            targetPackId: targetPackId,
          );
          break;

        case MediaSourceChoice.cameraPhoto:
          final xFile = await _imagePicker.pickImage(
            source: ImageSource.camera,
            maxWidth: 1600,
            maxHeight: 1600,
          );
          if (xFile == null || !mounted) return;
          await _openEditor(
            EditorDocument(sourceFramePaths: [xFile.path]),
            targetPackId: targetPackId,
          );
          break;

        case MediaSourceChoice.galleryVideo:
          final xFile = await _imagePicker.pickVideo(
            source: ImageSource.gallery,
            maxDuration: const Duration(minutes: 2),
          );
          if (xFile == null || !mounted) return;
          final result = await AppPageRoute.push<Object?>(
            context,
            VideoTrimScreen(
              videoPath: xFile.path,
              targetPackId: targetPackId,
            ),
          );
          await _handleFlowResult(result);
          break;

        case MediaSourceChoice.galleryGif:
          final file = await FilePicker.pickFile(
            dialogTitle: 'Pilih File GIF',
            type: FileType.custom,
            allowedExtensions: const ['gif'],
          );
          if (file == null || file.path == null || !mounted) return;
          await _openGifInEditor(file.path!, targetPackId: targetPackId);
          break;
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal membuka media: $e')),
        );
      }
    }
  }

  Future<void> _openGifInEditor(String gifPath, {String? targetPackId}) async {
    final tokens = AppTheme.tokens(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        backgroundColor: tokens.surfaceCard,
        content: Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
              child: Text(
                'Memuat frame GIF...',
                style: TextStyle(color: tokens.textPrimary),
              ),
            ),
          ],
        ),
      ),
    );
    try {
      final tempDir = await getTemporaryDirectory();
      final outDir =
          '${tempDir.path}/gif_${DateTime.now().millisecondsSinceEpoch}';
      final decoded = await StickerRenderer.decodeGifToFrames(
        gifPath: gifPath,
        outputDir: outDir,
      );
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      if (decoded.framePaths.isEmpty || !mounted) return;

      await _openEditor(
        EditorDocument(
          sourceFramePaths: decoded.framePaths,
          sourceFrameDurationMs: decoded.frameDurationMs,
        ),
        targetPackId: targetPackId,
      );
    } catch (e) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal membaca GIF: $e')),
        );
      }
    }
  }

  Future<void> _openEditor(
    EditorDocument doc, {
    String? targetPackId,
  }) async {
    final result = await AppPageRoute.push<Object?>(
      context,
      EditorScreen(
        initialDocument: doc,
        targetPackId: targetPackId,
      ),
    );
    await _handleFlowResult(result);
  }

  Future<void> _handleFlowResult(Object? result) async {
    if (EditorFlowResult.didSave(result)) {
      await _loadData();
    }
    final nextPackId = EditorFlowResult.nextPackId(result);
    if (nextPackId != null && mounted) {
      await _startCreateStickerFlow(targetPackId: nextPackId);
    }
  }

  Future<void> _togglePlayStickerAudio(StickerItem item) async {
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

  Future<void> _handleAddPackToWhatsApp(StickerPack pack) async {
    HapticFeedback.lightImpact();
    final res = await WhatsAppExportHelper.addPackWithFlexibleFlow(
      context: context,
      pack: pack,
      storage: widget.storage,
    );
    if (res.updatedPack != null) {
      await _loadData();
    }
    if (res.wantsAddMore && mounted) {
      await _startCreateStickerFlow(targetPackId: pack.identifier);
    }
  }

  @override
  void dispose() {
    NativeBridgeService.setIncomingFileListener(null);
    _playerSub?.cancel();
    _searchCtrl.dispose();
    _audioService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;
    final packs = _filteredPacks;
    final totalStickers =
        _packs.fold<int>(0, (sum, p) => sum + p.stickerCount);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            ExcludeSemantics(
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      StikerKuTokens.dark.emeraldBright,
                      StikerKuTokens.dark.emeraldDim,
                    ],
                  ),
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: const Icon(
                  Icons.mood_rounded,
                  color: AppPrimitives.emerald950,
                  size: 22,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'StikerKu',
                    style: textTheme.headlineSmall?.copyWith(
                      fontSize: 20,
                      height: 1.05,
                    ),
                  ),
                  Text(
                    totalStickers > 0
                        ? '$totalStickers Stiker tersimpan'
                        : 'Pembuat Stiker WhatsApp',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: tokens.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          Center(
            child: Semantics(
              button: true,
              label: _waPaired
                  ? 'WhatsApp Tertaut (Kirim Sound Sticker)'
                  : 'Tautkan WhatsApp (Di HP)',
              child: StudioPressable(
                onTap: () async {
                  HapticFeedback.selectionClick();
                  await SoundStickerWaSheet.showPairingOnly(context);
                  await _refreshWaLinkStatus();
                },
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                  child: InkWell(
                    key: const Key('home_wa_link_btn'),
                    borderRadius: BorderRadius.circular(20),
                    onTap: () async {
                      HapticFeedback.selectionClick();
                      await SoundStickerWaSheet.showPairingOnly(context);
                      await _refreshWaLinkStatus();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: _waPaired
                            ? tokens.emerald.withValues(alpha: 0.16)
                            : tokens.surfaceCard,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: _waPaired
                              ? tokens.borderActive
                              : tokens.borderSubtle,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: _waPaired
                                  ? tokens.emeraldBright
                                  : tokens.textMuted,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _waPaired ? 'WA Siap' : 'Tautkan WA',
                            style: textTheme.labelSmall?.copyWith(
                              color: _waPaired
                                  ? tokens.emeraldBright
                                  : tokens.textSecondary,
                              fontWeight: FontWeight.w800,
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
          if (widget.themeController != null)
            ValueListenableBuilder<ThemeMode>(
              valueListenable: widget.themeController!,
              builder: (context, _, _) {
                final ctrl = widget.themeController!;
                return IconButton(
                  key: const Key('home_theme_toggle_btn'),
                  tooltip: 'Ganti Tema (${ctrl.modeLabel})',
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    ctrl.cycleMode();
                  },
                  icon: Icon(ctrl.modeIcon),
                );
              },
            ),
          PopupMenuButton<String>(
            key: const Key('home_more_menu_btn'),
            tooltip: 'Menu Lainnya',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (value) {
              HapticFeedback.selectionClick();
              if (value == 'import') {
                _showImportChoiceSheet();
              } else if (value == 'changelog') {
                AppPageRoute.push<void>(context, const ChangelogScreen());
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem<String>(
                key: const Key('home_import_btn'),
                value: 'import',
                child: Row(
                  children: [
                    Icon(
                      Icons.file_download_rounded,
                      size: 20,
                      color: tokens.emeraldBright,
                    ),
                    const SizedBox(width: AppSpacing.md),
                    const Expanded(
                      child: Text(
                        'Import Stiker / Pack',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuItem<String>(
                key: const Key('home_changelog_btn'),
                value: 'changelog',
                child: Row(
                  children: [
                    Icon(
                      Icons.history_rounded,
                      size: 20,
                      color: tokens.animatedViolet,
                    ),
                    const SizedBox(width: AppSpacing.md),
                    const Expanded(
                      child: Text(
                        'Riwayat & Cek Update',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildQuickCreateStrip(tokens, textTheme),
            if (_packs.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.xs,
                  AppSpacing.lg,
                  AppSpacing.xs,
                ),
                child: TextField(
                  key: const Key('home_search_input'),
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Cari nama pack atau author...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            tooltip: 'Bersihkan pencarian',
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _searchQuery = '');
                            },
                            icon: const Icon(Icons.close_rounded),
                          )
                        : null,
                  ),
                ),
              ),
            ],
            SizedBox(
              height: 54,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: 6,
                ),
                itemCount: HomeFilter.values.length,
                separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
                itemBuilder: (_, idx) {
                  final filter = HomeFilter.values[idx];
                  final selected = _activeFilter == filter;
                  return ChoiceChip(
                    key: Key('home_filter_${filter.name}'),
                    label: Text(filter.label),
                    selected: selected,
                    onSelected: (_) {
                      HapticFeedback.selectionClick();
                      setState(() => _activeFilter = filter);
                    },
                  );
                },
              ),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : AppMotion.fast,
                child: _isLoading
                    ? const StudioSkeletonList(key: ValueKey('home_loading'))
                    : packs.isEmpty
                        ? KeyedSubtree(
                            key: ValueKey(
                              'empty|${_activeFilter.name}|${_searchQuery.trim()}',
                            ),
                            child: _buildEmptyState(tokens, textTheme),
                          )
                        : RefreshIndicator(
                            key: const ValueKey('home_list'),
                            onRefresh: _loadData,
                            child: ListView.separated(
                              padding: const EdgeInsets.fromLTRB(
                                AppSpacing.lg,
                                AppSpacing.sm,
                                AppSpacing.lg,
                                108,
                              ),
                              itemCount: packs.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 14),
                              itemBuilder: (_, idx) =>
                                  _buildPackCard(packs[idx], tokens, textTheme),
                            ),
                          ),
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('home_add_sticker_fab'),
        onPressed: () {
          HapticFeedback.lightImpact();
          _startCreateStickerFlow();
        },
        icon: const Icon(Icons.add_rounded, size: 26),
        label: const Text('Buat Stiker'),
      ),
    );
  }

  Widget _buildQuickCreateStrip(StikerKuTokens tokens, TextTheme textTheme) {
    final camColor = tokens.cameraSky;

    final items = [
      (
        key: const Key('home_quick_create_photo'),
        icon: Icons.photo_library_rounded,
        label: 'Foto',
        color: tokens.emerald,
        choice: MediaSourceChoice.galleryPhoto,
      ),
      (
        key: const Key('home_quick_create_camera'),
        icon: Icons.camera_alt_rounded,
        label: 'Kamera',
        color: camColor,
        choice: MediaSourceChoice.cameraPhoto,
      ),
      (
        key: const Key('home_quick_create_video'),
        icon: Icons.movie_creation_rounded,
        label: 'Video',
        color: tokens.animatedViolet,
        choice: MediaSourceChoice.galleryVideo,
      ),
      (
        key: const Key('home_quick_create_gif'),
        icon: Icons.gif_box_rounded,
        label: 'GIF',
        color: tokens.audioAmber,
        choice: MediaSourceChoice.galleryGif,
      ),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        AppSpacing.xs,
      ),
      child: StudioSurfaceCard(
        padding: const EdgeInsets.all(AppSpacing.sm),
        radius: AppRadius.lg,
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: Semantics(
                  button: true,
                  label: 'Buat stiker dari ${items[i].label}',
                  child: StudioPressable(
                    onTap: () {
                      HapticFeedback.lightImpact();
                      _handleMediaSourceChoice(items[i].choice);
                    },
                    child: Material(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      child: InkWell(
                        key: items[i].key,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        onTap: () {
                          HapticFeedback.lightImpact();
                          _handleMediaSourceChoice(items[i].choice);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.surfaceCard.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(AppRadius.md),
                            border: Border.all(
                              color: items[i].color.withValues(alpha: 0.24),
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              TintedIconWell(
                                icon: items[i].icon,
                                color: items[i].color,
                                size: 38,
                                iconSize: 20,
                                radius: AppRadius.sm,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                items[i].label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.labelSmall?.copyWith(
                                  color: tokens.textPrimary,
                                  fontWeight: FontWeight.w700,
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
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(StikerKuTokens tokens, TextTheme textTheme) {
    final isSearching = _searchQuery.trim().isNotEmpty;
    final isFiltered = _activeFilter != HomeFilter.all;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xxl,
          vertical: AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TintedIconWell(
              icon: (isFiltered || isSearching)
                  ? Icons.filter_list_off_rounded
                  : Icons.auto_awesome_mosaic_rounded,
              color: tokens.emerald,
              size: 88,
              iconSize: 40,
              radius: 26,
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              isSearching
                  ? 'Pack "$_searchQuery" Tidak Ditemukan'
                  : (isFiltered
                      ? 'Belum Ada Stiker "${_activeFilter.label}"'
                      : 'Yuk Buat Stiker WA Pertamamu!'),
              textAlign: TextAlign.center,
              style: textTheme.headlineSmall,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              (isFiltered || isSearching)
                  ? 'Coba bersihkan pencarian atau pilih filter "Semua" untuk melihat semua pack.'
                  : 'Pilih Foto, Kamera, Video, atau GIF di atas untuk membuat stiker No Audio, With Audio, atau Bergerak.',
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: tokens.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            if (isFiltered || isSearching)
              OutlinedButton.icon(
                onPressed: () {
                  _searchCtrl.clear();
                  setState(() {
                    _searchQuery = '';
                    _activeFilter = HomeFilter.all;
                  });
                },
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Tampilkan Semua Pack'),
              )
            else ...[
              ElevatedButton.icon(
                key: const Key('home_empty_cta_btn'),
                onPressed: () {
                  HapticFeedback.lightImpact();
                  _startCreateStickerFlow();
                },
                icon: const Icon(Icons.add_photo_alternate_rounded),
                label: const Text('Buat Stiker Pertamamu'),
              ),
              const SizedBox(height: AppSpacing.lg),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                alignment: WrapAlignment.center,
                children: [
                  StatusPill(
                    icon: Icons.image_rounded,
                    label: 'No Audio',
                    color: tokens.emeraldBright,
                  ),
                  StatusPill(
                    icon: Icons.graphic_eq_rounded,
                    label: 'With Audio',
                    color: tokens.audioAmber,
                  ),
                  StatusPill(
                    icon: Icons.animation_rounded,
                    label: 'Bergerak',
                    color: tokens.animatedViolet,
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPackCard(
    StickerPack pack,
    StikerKuTokens tokens,
    TextTheme textTheme,
  ) {
    final previewItems = pack.stickers.take(4).toList();

    return StudioSurfaceCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      onTap: () async {
        HapticFeedback.selectionClick();
        final changed = await AppPageRoute.push<bool>(
          context,
          PackDetailScreen(
            pack: pack,
            storage: widget.storage,
            onAddMoreSticker: (id) =>
                _startCreateStickerFlow(targetPackId: id),
          ),
        );
        if (changed == true) {
          await _loadData();
        }
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pack.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleLarge,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Author by ${pack.author} • ${pack.stickerCount}/30 stiker',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              StatusPill(
                dense: true,
                icon: pack.isReadyForWhatsApp
                    ? Icons.verified_rounded
                    : Icons.hourglass_bottom_rounded,
                label: pack.isReadyForWhatsApp
                    ? 'Siap ke WA'
                    : '${pack.stickerCount}/3 Min WA',
                color: pack.isReadyForWhatsApp
                    ? tokens.emeraldBright
                    : tokens.textSecondary,
              ),
            ],
          ),
          if (previewItems.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            SizedBox(
              height: 82,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: previewItems.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(width: AppSpacing.sm),
                itemBuilder: (_, idx) {
                  final item = previewItems[idx];
                  final path = item.previewPngPath != null &&
                          File(item.previewPngPath!).existsSync()
                      ? item.previewPngPath!
                      : (_rootDirPath != null
                          ? '$_rootDirPath/${pack.identifier}/${item.imageFile}'
                          : null);
                  final isPlaying = _playingStickerId == item.id;
                  return Semantics(
                    button: item.hasAudio,
                    label: item.hasAudio
                        ? '${item.name}. Ketuk untuk ${isPlaying ? "hentikan" : "putar"} audio'
                        : item.name,
                    child: GestureDetector(
                      onTap: item.hasAudio
                          ? () => _togglePlayStickerAudio(item)
                          : null,
                      child: Container(
                        width: 82,
                        height: 82,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(AppRadius.md),
                          border: Border.all(color: tokens.borderSubtle),
                          boxShadow: [
                            BoxShadow(
                              color: tokens.shadowColor,
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(13),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              CustomPaint(
                                painter: CheckerboardPainter.forTokens(tokens),
                              ),
                              if (path != null && File(path).existsSync())
                                Padding(
                                  padding: const EdgeInsets.all(5),
                                  child: Image.file(
                                    File(path),
                                    fit: BoxFit.contain,
                                    cacheWidth: 164,
                                    filterQuality: FilterQuality.medium,
                                  ),
                                ),
                              if (item.hasAudio)
                                Positioned(
                                  bottom: 4,
                                  right: 4,
                                  child: Container(
                                    padding: const EdgeInsets.all(5),
                                    decoration: BoxDecoration(
                                      color: tokens.audioAmber,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      isPlaying
                                          ? Icons.stop_rounded
                                          : Icons.volume_up_rounded,
                                      size: 13,
                                      color: tokens.onAudioAmber,
                                    ),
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
          ],
          if (!pack.isReadyForWhatsApp) ...[
            const SizedBox(height: AppSpacing.md),
            WaReadinessBar(
              current: pack.stickerCount,
              requiredCount: StickerPack.minWhatsAppStickers,
              helperText:
                  'Tambah ${pack.missingForWhatsApp} stiker lagi untuk ekspor WhatsApp tanpa placeholder',
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Divider(height: 1, color: tokens.borderSubtle.withValues(alpha: 0.7)),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    StatusPill(
                      dense: true,
                      icon: pack.isAnimated
                          ? Icons.animation_rounded
                          : Icons.image_rounded,
                      label: pack.isAnimated ? 'Bergerak' : 'Statis',
                      color: pack.isAnimated
                          ? tokens.animatedViolet
                          : tokens.emeraldBright,
                    ),
                    if (pack.hasAudioStickers)
                      StatusPill(
                        dense: true,
                        icon: Icons.volume_up_rounded,
                        label: 'With Audio',
                        color: tokens.audioAmber,
                      ),
                  ],
                ),
              ),
              IconButton(
                key: Key('pack_export_${pack.identifier}'),
                tooltip: 'Export Pack (.wastickers)',
                onPressed: () => ExportOptionsSheet.showForPack(
                  context,
                  pack: pack,
                  storage: widget.storage,
                ),
                icon: const Icon(Icons.ios_share_rounded),
              ),
              const SizedBox(width: 4),
              ElevatedButton.icon(
                onPressed: () => _handleAddPackToWhatsApp(pack),
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  minimumSize: const Size(48, 48),
                ),
                icon: const Icon(Icons.add_to_photos_rounded, size: 18),
                label: const Text('Add WA'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
