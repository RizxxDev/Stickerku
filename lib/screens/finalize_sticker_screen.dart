import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../models/editor_layer.dart';
import '../models/sticker_item.dart';
import '../models/sticker_pack.dart';
import '../services/audio_service.dart';
import '../services/native_bridge_service.dart';
import '../services/sticker_renderer.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/checkerboard_painter.dart';
import '../widgets/export_options_sheet.dart';
import '../widgets/sound_sticker_wa_sheet.dart';
import '../widgets/whatsapp_export_helper.dart';

class FinalizeStickerScreen extends StatefulWidget {
  final EditorDocument document;
  final String? targetPackId;
  final StorageService storage;

  const FinalizeStickerScreen({
    super.key,
    required this.document,
    this.targetPackId,
    this.storage = const StorageService(),
  });

  @override
  State<FinalizeStickerScreen> createState() => _FinalizeStickerScreenState();
}

class _FinalizeStickerScreenState extends State<FinalizeStickerScreen> {
  final _formKey = GlobalKey<FormState>();
  final _stickerNameCtrl = TextEditingController();
  final _packNameCtrl = TextEditingController();
  final _authorCtrl = TextEditingController();
  final _audioService = AudioService();

  List<String> _previewPngPaths = [];
  int _frameDurationMs = 110;
  int _previewFrameIdx = 0;
  Timer? _previewTimer;
  bool _isRenderingPreview = true;

  List<StickerPack> _compatiblePacks = [];
  bool _createNewPack = true;
  String? _selectedPackId;
  final List<String> _selectedEmojis = ['😂', '✨'];

  bool _isSaving = false;
  bool _isPlayingAudio = false;
  late bool _highQualitySoundSticker = widget.document.highQualitySoundSticker;
  StreamSubscription<PlayerState>? _playerSub;

  StickerPack? _savedPack;
  StickerItem? _savedSticker;

  static const List<String> _emojiChoices = [
    '😂', '🔥', '❤️', '😎', '😭', '👍', '🎉', '💀', '🙏', '✨',
  ];

  @override
  void initState() {
    super.initState();
    _playerSub = _audioService.onPlayerStateChanged.listen((s) {
      if (mounted) {
        setState(() => _isPlayingAudio = s == PlayerState.playing);
      }
    });
    _initialize();
  }

  Future<void> _initialize() async {
    final lastAuthor = await widget.storage.getLastAuthor();
    final packs = await widget.storage.loadPacks();
    final isAnimated = widget.document.isAnimated;

    final compatible = packs
        .where((p) => p.isAnimated == isAnimated && !p.isFull)
        .toList();

    _authorCtrl.text = lastAuthor.isNotEmpty ? lastAuthor : 'Author StikerKu';
    _stickerNameCtrl.text = widget.document.textLayers.isNotEmpty
        ? widget.document.textLayers.first.text.replaceAll('\n', ' ')
        : (isAnimated ? 'Stiker Bergerak' : 'Stiker Keren');
    _packNameCtrl.text =
        isAnimated ? 'Pack Bergerak Ku' : 'Pack Stiker Ku';

    if (widget.targetPackId != null &&
        compatible.any((p) => p.identifier == widget.targetPackId)) {
      _createNewPack = false;
      _selectedPackId = widget.targetPackId;
    } else if (compatible.isNotEmpty) {
      _createNewPack = false;
      _selectedPackId = compatible.first.identifier;
    } else {
      _createNewPack = true;
    }

    if (mounted) {
      setState(() {
        _compatiblePacks = compatible;
      });
    }

    await _renderPreviewFrames();
  }

  Future<void> _renderPreviewFrames() async {
    try {
      final tempDir = await getTemporaryDirectory();
      final outDir =
          '${tempDir.path}/preview_${DateTime.now().millisecondsSinceEpoch}';
      final rendered = await StickerRenderer.renderAllExportFrames(
        doc: widget.document,
        outputDir: outDir,
      );
      if (!mounted) return;
      setState(() {
        _previewPngPaths = rendered.pngPaths;
        _frameDurationMs = rendered.frameDurationMs;
        _isRenderingPreview = false;
      });
      final disableAnimations = MediaQuery.disableAnimationsOf(context);
      if (_previewPngPaths.length > 1 && !disableAnimations) {
        _previewTimer = Timer.periodic(
          Duration(milliseconds: _frameDurationMs.clamp(33, 350)),
          (_) {
            if (!mounted || _previewPngPaths.isEmpty) return;
            setState(() {
              _previewFrameIdx =
                  (_previewFrameIdx + 1) % _previewPngPaths.length;
            });
          },
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isRenderingPreview = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal merender preview stiker: $e')),
        );
      }
    }
  }

  Future<void> _toggleAudioPreview() async {
    if (!widget.document.hasAudio) return;
    HapticFeedback.selectionClick();
    if (_isPlayingAudio) {
      await _audioService.stopPlayback();
    } else {
      await _audioService.playAudio(widget.document.audioPath!);
    }
  }

  Future<void> _saveSticker() async {
    if (!_formKey.currentState!.validate()) {
      HapticFeedback.vibrate();
      return;
    }
    if (_previewPngPaths.isEmpty) return;

    setState(() => _isSaving = true);
    await _audioService.stopPlayback();

    try {
      final stickerName = _stickerNameCtrl.text.trim();
      final authorName = _authorCtrl.text.trim();
      final packName = _packNameCtrl.text.trim();
      await widget.storage.saveLastAuthor(authorName);

      StickerPack targetPack;
      if (_createNewPack || _selectedPackId == null) {
        final newId = StickerPack.createSafeIdentifier(packName);
        targetPack = StickerPack(
          identifier: newId,
          name: packName,
          author: authorName,
          isAnimated: widget.document.isAnimated,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
        );
      } else {
        final found = _compatiblePacks
            .firstWhere((p) => p.identifier == _selectedPackId);
        targetPack = found.copyWith(author: authorName);
      }

      final packDir = await widget.storage.getPackDir(targetPack.identifier);
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final stickerId = 'stk_$stamp';
      final webpFileName = '$stickerId.webp';
      final webpOutPath = '${packDir.path}/$webpFileName';

      final persistedFrames = <String>[];
      for (var i = 0; i < _previewPngPaths.length; i++) {
        final src = _previewPngPaths[i];
        final ext = src.toLowerCase().endsWith('.jpg') ||
                src.toLowerCase().endsWith('.jpeg')
            ? 'jpg'
            : 'png';
        final dest = '${packDir.path}/${stickerId}_f$i.$ext';
        await File(src).copy(dest);
        persistedFrames.add(dest);
      }

      String? persistedAudioPath;
      if (widget.document.hasAudio &&
          await File(widget.document.audioPath!).exists()) {
        final ext = widget.document.audioPath!.split('.').last;
        final destAudio = '${packDir.path}/${stickerId}_audio.$ext';
        await File(widget.document.audioPath!).copy(destAudio);
        persistedAudioPath = destAudio;
      }

      final emojis =
          _selectedEmojis.isEmpty ? const ['😀', '✨'] : List.of(_selectedEmojis);
      final exifMetadata = <String, dynamic>{
        'packId': targetPack.identifier,
        'packName': targetPack.name,
        'publisher': authorName,
        'emojis': emojis,
        'audioPath': ?persistedAudioPath,
      };

      if (widget.document.isAnimated && persistedFrames.length > 1) {
        final maxBytes =
            (_highQualitySoundSticker && widget.document.hasAudio)
                ? 950 * 1024
                : 495 * 1024;
        await NativeBridgeService.encodeAnimatedWebP(
          framePaths: persistedFrames,
          frameDurationMs: _frameDurationMs,
          outputPath: webpOutPath,
          exifMetadata: exifMetadata,
          maxBytes: maxBytes,
        );
      } else {
        await NativeBridgeService.encodeStaticWebP(
          inputPath: persistedFrames.first,
          outputPath: webpOutPath,
          exifMetadata: exifMetadata,
        );
      }

      final trayPath = '${packDir.path}/${targetPack.trayImageFile}';
      if (!await File(trayPath).exists()) {
        await NativeBridgeService.createTrayIcon(
          inputPath: persistedFrames.first,
          outputPath: trayPath,
        );
      }

      final newItem = StickerItem(
        id: stickerId,
        name: stickerName,
        imageFile: webpFileName,
        emojis: emojis,
        type: widget.document.stickerType,
        audioPath: persistedAudioPath,
        audioDurationMs: widget.document.audioDurationMs,
        previewPngPath: persistedFrames.first,
        renderedFramePaths: persistedFrames,
        frameDurationMs: _frameDurationMs,
        createdAtMs: stamp,
      );

      final updatedPack = await widget.storage.upsertPack(
        targetPack.copyWith(stickers: [...targetPack.stickers, newItem]),
      );

      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _savedPack = updatedPack;
        _savedSticker = newItem;
        _isSaving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Stiker "$stickerName" disimpan ke pack "${updatedPack.name}"!',
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal menyimpan stiker: $e')),
        );
      }
    }
  }

  Future<void> _addSavedPackToWhatsApp() async {
    final pack = _savedPack;
    if (pack == null) return;
    HapticFeedback.lightImpact();
    final res = await WhatsAppExportHelper.addPackWithFlexibleFlow(
      context: context,
      pack: pack,
      storage: widget.storage,
    );
    if (!mounted) return;
    if (res.updatedPack != null) {
      setState(() => _savedPack = res.updatedPack);
    }
    if (res.wantsAddMore) {
      Navigator.pop(
        context,
        EditorFlowResult(saved: true, addMoreToPackId: pack.identifier),
      );
    }
  }

  Future<void> _openSoundStickerWaBridge() async {
    final sticker = _savedSticker;
    if (sticker == null) return;
    await SoundStickerWaSheet.show(
      context,
      item: sticker,
      pack: _savedPack,
      storage: widget.storage,
    );
  }

  @override
  void dispose() {
    _previewTimer?.cancel();
    _playerSub?.cancel();
    _stickerNameCtrl.dispose();
    _packNameCtrl.dispose();
    _authorCtrl.dispose();
    _audioService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final isSaved = _savedPack != null;
    final stickerType = widget.document.stickerType;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Nama Stiker & Author By'),
        leading: IconButton(
          tooltip: 'Kembali',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () =>
              Navigator.pop(context, EditorFlowResult(saved: isSaved)),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _FinalizeStepIndicator(
                key: const Key('finalize_step_indicator'),
                currentStep: isSaved ? 3 : 2,
              ),
              const SizedBox(height: AppSpacing.md),
              Container(
                padding: const EdgeInsets.all(AppSpacing.lg),
                decoration: BoxDecoration(
                  color: tokens.surfaceCard,
                  borderRadius: BorderRadius.circular(AppRadius.xl),
                  border: Border.all(color: tokens.borderSubtle),
                ),
                child: Column(
                  children: [
                    Container(
                      width: 210,
                      height: 210,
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
                            if (_isRenderingPreview)
                              const Center(child: CircularProgressIndicator())
                            else if (_previewPngPaths.isNotEmpty)
                              Image.file(
                                File(_previewPngPaths[_previewFrameIdx]),
                                fit: BoxFit.contain,
                                gaplessPlayback: true,
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: 6,
                      alignment: WrapAlignment.center,
                      children: [
                        _TypePill(
                          label: stickerType.label,
                          color: stickerType.isAnimated
                              ? tokens.animatedViolet
                              : (stickerType.hasAudio
                                  ? tokens.audioAmber
                                  : tokens.emeraldBright),
                        ),
                        if (widget.document.hasAudio)
                          ActionChip(
                            avatar: Icon(
                              _isPlayingAudio
                                  ? Icons.stop_rounded
                                  : Icons.volume_up_rounded,
                              size: 18,
                              color: tokens.audioAmber,
                            ),
                            label: Text(
                              _isPlayingAudio ? 'Stop Audio' : 'Putar Audio',
                            ),
                            onPressed: _toggleAudioPreview,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              AnimatedSwitcher(
                duration: disableAnimations ? Duration.zero : AppMotion.normal,
                child: !isSaved
                    ? _buildFormSection(tokens, textTheme)
                    : _buildSavedSection(tokens, textTheme),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFormSection(StikerKuTokens tokens, TextTheme textTheme) {
    return Form(
      key: _formKey,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      child: Column(
        key: const ValueKey('finalize_form'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
                Text('Detail Stiker', style: textTheme.titleMedium),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  key: const Key('input_sticker_name'),
                  controller: _stickerNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nama Stiker',
                    hintText: 'Contoh: Ngakak Pol',
                    prefixIcon: Icon(Icons.label_outline_rounded),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Nama stiker tidak boleh kosong'
                      : null,
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  key: const Key('input_author_by'),
                  controller: _authorCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Author By (Pembuat)',
                    hintText: 'Contoh: Budi / @budi.stiker',
                    prefixIcon: Icon(Icons.person_outline_rounded),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Author By tidak boleh kosong'
                      : null,
                ),
                const SizedBox(height: AppSpacing.lg),
                Text('Pilih Sticker Pack', style: textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(
                  widget.document.isAnimated
                      ? 'Khusus Pack Stiker Bergerak (aturan pemisahan WA)'
                      : 'Khusus Pack Stiker Statis (aturan pemisahan WA)',
                  style: textTheme.bodySmall?.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    if (_compatiblePacks.isNotEmpty)
                      ChoiceChip(
                        label: const Text('Pack yang Ada'),
                        selected: !_createNewPack,
                        onSelected: (_) {
                          HapticFeedback.selectionClick();
                          setState(() => _createNewPack = false);
                        },
                      ),
                    ChoiceChip(
                      label: const Text('+ Buat Pack Baru'),
                      selected: _createNewPack,
                      onSelected: (_) {
                        HapticFeedback.selectionClick();
                        setState(() => _createNewPack = true);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                if (_createNewPack)
                  TextFormField(
                    key: const Key('input_pack_name'),
                    controller: _packNameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Nama Sticker Pack Baru',
                      hintText: 'Contoh: Stiker Lucu Harian',
                      prefixIcon: Icon(Icons.folder_special_outlined),
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Nama pack wajib diisi'
                        : null,
                  )
                else
                  DropdownButtonFormField<String>(
                    initialValue: _selectedPackId,
                    dropdownColor: tokens.surfaceElevated,
                    decoration: const InputDecoration(
                      labelText: 'Simpan ke Pack',
                      prefixIcon: Icon(Icons.collections_rounded),
                    ),
                    items: _compatiblePacks
                        .map(
                          (p) => DropdownMenuItem(
                            value: p.identifier,
                            child: Text('${p.name} (${p.stickerCount}/30)'),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setState(() => _selectedPackId = v),
                  ),
                const SizedBox(height: AppSpacing.lg),
                if (widget.document.isAnimated && widget.document.hasAudio) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.surfaceElevated,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: Border.all(
                        color: _highQualitySoundSticker
                            ? tokens.audioAmber
                            : tokens.borderSubtle,
                      ),
                    ),
                    child: SwitchListTile(
                      key: const Key('finalize_hd_sound_toggle'),
                      contentPadding: EdgeInsets.zero,
                      value: _highQualitySoundSticker,
                      onChanged: (v) {
                        HapticFeedback.selectionClick();
                        setState(() => _highQualitySoundSticker = v);
                      },
                      title: Text(
                        'Mode HD Sound Sticker (≤ 950 KB)',
                        style: textTheme.titleSmall,
                      ),
                      subtitle: Text(
                        'Lebih tajam untuk Kirim Langsung 🔊 di HP; standar Pack WA tetap ≤ 495 KB',
                        style: textTheme.bodySmall?.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                Text(
                  'Tag Emoji WhatsApp (maks 3)',
                  style: textTheme.labelSmall,
                ),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: _emojiChoices.map((e) {
                    final active = _selectedEmojis.contains(e);
                    return FilterChip(
                      label: Text(e, style: const TextStyle(fontSize: 18)),
                      selected: active,
                      onSelected: (sel) {
                        HapticFeedback.selectionClick();
                        setState(() {
                          if (sel && _selectedEmojis.length < 3) {
                            _selectedEmojis.add(e);
                          } else if (!sel && _selectedEmojis.length > 1) {
                            _selectedEmojis.remove(e);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    key: const Key('finalize_save_btn'),
                    onPressed: (_isRenderingPreview || _isSaving)
                        ? null
                        : _saveSticker,
                    icon: _isSaving
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: tokens.onEmerald,
                            ),
                          )
                        : const Icon(Icons.check_circle_rounded),
                    label: Text(
                      _isSaving
                          ? 'Menyimpan & Mengompresi WebP...'
                          : 'Simpan Stiker ke Pack',
                    ),
                  ),
                ),
              ],
            ),
          );
  }

  Widget _buildSavedSection(StikerKuTokens tokens, TextTheme textTheme) {
    final pack = _savedPack!;
    final progress = (pack.stickerCount / StickerPack.minWhatsAppStickers)
        .clamp(0.0, 1.0);

    return Column(
      key: const ValueKey('finalize_saved'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            color: tokens.emerald.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: tokens.emerald.withValues(alpha: 0.45)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.verified_rounded, color: tokens.emeraldBright),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    'Stiker Berhasil Disimpan!',
                    style: textTheme.titleMedium?.copyWith(
                      color: tokens.emeraldBright,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Pack: ${pack.name}\nAuthor by: ${pack.author}\nJumlah stiker di pack: ${pack.stickerCount}/30',
                style: textTheme.bodyMedium,
              ),
              if (!pack.isReadyForWhatsApp) ...[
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
                  'Tambah ${pack.missingForWhatsApp} stiker lagi untuk ekspor WhatsApp tanpa placeholder.',
                  style: textTheme.bodySmall?.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        ElevatedButton.icon(
          key: const Key('finalize_add_wa_btn'),
          onPressed: _addSavedPackToWhatsApp,
          icon: const Icon(Icons.send_to_mobile_rounded),
          label: Text(
            pack.isReadyForWhatsApp
                ? 'Add Pack ke WhatsApp'
                : 'Add ke WhatsApp (${pack.stickerCount}/3 stiker)',
          ),
        ),
        if (!pack.isFull) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('finalize_add_another_btn'),
            onPressed: () {
              HapticFeedback.lightImpact();
              Navigator.pop(
                context,
                EditorFlowResult(saved: true, addMoreToPackId: pack.identifier),
              );
            },
            icon: const Icon(Icons.add_photo_alternate_rounded),
            label: const Text('Buat 1 Stiker Lagi ke Pack Ini'),
          ),
        ],
        if (widget.document.hasAudio) ...[
          const SizedBox(height: AppSpacing.md),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: tokens.audioAmber.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: tokens.audioAmber.withValues(alpha: 0.4),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Sound Sticker Siap Dipakai',
                  style: textTheme.titleSmall?.copyWith(
                    color: tokens.audioAmber,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'WebP sudah disisipi EXIF WhatsApp (sound-sha256) & track suara Ogg/M4A. Gunakan tombol di bawah untuk menjadikannya Sound Sticker asli ber-ikon speaker di WhatsApp.',
                  style: textTheme.bodySmall?.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                ElevatedButton.icon(
                  key: const Key('finalize_sound_sticker_wa_btn'),
                  onPressed: _openSoundStickerWaBridge,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: tokens.audioAmber,
                    foregroundColor: tokens.onAudioAmber,
                  ),
                  icon: const Icon(Icons.volume_up_rounded),
                  label: const Text('Buat Sound Sticker Asli di WA'),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.sm),
        OutlinedButton.icon(
          key: const Key('finalize_export_pack_btn'),
          onPressed: () => ExportOptionsSheet.showForPack(
            context,
            pack: pack,
            storage: widget.storage,
          ),
          icon: const Icon(Icons.ios_share_rounded),
          label: const Text('Export Pack (.wastickers)'),
        ),
        const SizedBox(height: AppSpacing.sm),
        OutlinedButton.icon(
          onPressed: () =>
              Navigator.pop(context, const EditorFlowResult(saved: true)),
          icon: const Icon(Icons.home_rounded),
          label: const Text('Kembali ke Beranda'),
        ),
      ],
    );
  }
}

class _FinalizeStepIndicator extends StatelessWidget {
  final int currentStep;

  const _FinalizeStepIndicator({super.key, required this.currentStep});

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;
    const steps = ['1. Edit', '2. Detail & Pack', '3. Kirim WA'];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Row(
        children: [
          for (var i = 0; i < steps.length; i++) ...[
            if (i > 0)
              Expanded(
                child: Container(
                  height: 2,
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  color: (i + 1) <= currentStep
                      ? tokens.emerald
                      : tokens.borderSubtle,
                ),
              ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  (i + 1) < currentStep
                      ? Icons.check_circle_rounded
                      : ((i + 1) == currentStep
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_unchecked_rounded),
                  size: 16,
                  color: (i + 1) <= currentStep
                      ? tokens.emeraldBright
                      : tokens.textSecondary,
                ),
                const SizedBox(width: 4),
                Text(
                  steps[i],
                  style: textTheme.labelSmall?.copyWith(
                    color: (i + 1) <= currentStep
                        ? tokens.textPrimary
                        : tokens.textSecondary,
                    fontWeight: (i + 1) == currentStep
                        ? FontWeight.w800
                        : FontWeight.w600,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _TypePill extends StatelessWidget {
  final String label;
  final Color color;

  const _TypePill({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        label,
        style: textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
