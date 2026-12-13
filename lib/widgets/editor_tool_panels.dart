import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/editor_layer.dart';
import '../models/sticker_type.dart';
import '../theme/app_theme.dart';
import 'sticker_canvas_view.dart';
import 'stiker_ui.dart';

class EditorPalettes {
  static const List<Color> colors = [
    Color(0xFFFFFFFF),
    Color(0xFF000000),
    Color(0xFF25D366),
    Color(0xFFFFD600),
    Color(0xFFFF5252),
    Color(0xFF40C4FF),
    Color(0xFFFF6EC7),
    Color(0xFF8C6EFF),
    Color(0xFFFF9100),
  ];

  static const List<String> emojis = [
    '😂', '🔥', '❤️', '😍', '😎', '🤩', '😭', '🤯',
    '👍', '👏', '🙏', '💯', '✨', '💥', '🎉', '👑',
    '💀', '🤡', '🫶', '🫡', '😜', '🥳', '💢', '💬',
  ];
}

/// Dialog for creating or editing a sticker TextLayer with color, outline, font, and pill background.
Future<TextLayer?> showTextLayerDialog(
  BuildContext context, {
  TextLayer? existing,
}) async {
  final controller = TextEditingController(text: existing?.text ?? '');
  var textColor = existing?.textColor ?? Colors.white;
  var strokeColor = existing?.strokeColor ?? Colors.black;
  Color? bgColor = existing?.backgroundColor;
  var fontKey = existing?.fontStyleKey ?? 'impact';
  String? errorText;

  final tokens = AppTheme.tokens(context);
  final textTheme = Theme.of(context).textTheme;

  final result = await showModalBottomSheet<TextLayer>(
    context: context,
    isScrollControlled: true,
    backgroundColor: tokens.surfaceCard,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
    ),
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setModalState) {
          return SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.xl,
                AppSpacing.lg,
                AppSpacing.xl,
                MediaQuery.of(ctx).viewInsets.bottom + AppSpacing.xxl,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SheetScaffoldHeader(
                    title: existing == null ? 'Tambah Teks Stiker' : 'Edit Teks',
                    icon: Icons.text_fields_rounded,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Batal'),
                        ),
                        const SizedBox(width: 4),
                        ElevatedButton(
                          onPressed: () {
                            final text = controller.text.trim();
                            if (text.isEmpty) {
                              HapticFeedback.vibrate();
                              setModalState(() {
                                errorText =
                                    'Tulis minimal 1 huruf untuk stiker.';
                              });
                              return;
                            }
                            HapticFeedback.lightImpact();
                            final layer = (existing ??
                                    TextLayer(
                                      id: 'txt_${DateTime.now().millisecondsSinceEpoch}',
                                      text: text,
                                    ))
                                .copyWith(
                              text: text,
                              textColor: textColor,
                              strokeColor: strokeColor,
                              backgroundColor: bgColor,
                              clearBackground: bgColor == null,
                              fontStyleKey: fontKey,
                            );
                            Navigator.pop(ctx, layer);
                          },
                          child: const Text('Pasang'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: controller,
                    autofocus: true,
                    maxLines: 2,
                    onChanged: (_) {
                      if (errorText != null) {
                        setModalState(() => errorText = null);
                      }
                    },
                    style: textTheme.titleMedium?.copyWith(fontSize: 17),
                    decoration: InputDecoration(
                      hintText: 'Tulis kata-kata stiker di sini...',
                      errorText: errorText,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Gaya Font',
                    style: textTheme.labelSmall,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    children: [
                      for (final entry in const [
                        ('impact', 'Tebal WA'),
                        ('italic', 'Miring'),
                        ('serif', 'Klasik'),
                        ('mono', 'Mono'),
                      ])
                        ChoiceChip(
                          label: Text(entry.$2),
                          selected: fontKey == entry.$1,
                          onSelected: (_) {
                            HapticFeedback.selectionClick();
                            setModalState(() => fontKey = entry.$1);
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Warna Teks',
                    style: textTheme.labelSmall,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _ColorDotRow(
                    selected: textColor,
                    onSelect: (c) => setModalState(() => textColor = c),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Row(
                    children: [
                      Text(
                        'Latar Label (Pill)',
                        style: textTheme.labelSmall,
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          setModalState(() {
                            bgColor = bgColor == null
                                ? AppPrimitives.slate950
                                : (bgColor == AppPrimitives.slate950
                                    ? StikerKuTokens.dark.emerald
                                    : null);
                          });
                        },
                        icon: Icon(
                          bgColor == null
                              ? Icons.check_box_outline_blank_rounded
                              : Icons.check_box_rounded,
                          size: 18,
                        ),
                        label: Text(
                          bgColor == null
                              ? 'Tanpa Latar'
                              : (bgColor == StikerKuTokens.dark.emerald
                                  ? 'Latar Hijau'
                                  : 'Latar Gelap'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Warna Outline Teks',
                    style: textTheme.labelSmall,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _ColorDotRow(
                    selected: strokeColor,
                    onSelect: (c) => setModalState(() => strokeColor = c),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
  controller.dispose();
  return result;
}

class _ColorDotRow extends StatelessWidget {
  final Color selected;
  final ValueChanged<Color> onSelect;

  const _ColorDotRow({required this.selected, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: EditorPalettes.colors.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
        itemBuilder: (_, index) {
          final color = EditorPalettes.colors[index];
          final isSel = color.toARGB32() == selected.toARGB32();
          return Semantics(
            button: true,
            selected: isSel,
            label: 'Pilih warna ${index + 1}',
            child: InkWell(
              onTap: () {
                HapticFeedback.selectionClick();
                onSelect(color);
              },
              borderRadius: BorderRadius.circular(24),
              child: SizedBox(
                width: 48,
                height: 48,
                child: Center(
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isSel ? tokens.emeraldBright : tokens.borderSubtle,
                        width: isSel ? 3 : 1.5,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Renders the contextual bottom option panel for the currently selected [EditorTool].
class EditorToolPanel extends StatelessWidget {
  final EditorTool activeTool;
  final EditorDocument doc;
  final CutoutSubMode cutoutSubMode;
  final bool isSegmenting;
  final Color brushColor;
  final double brushSize;
  final double eraserSize;
  final bool isRecording;
  final bool isPlayingAudio;
  final int recordingSeconds;
  final String? selectedLayerId;

  final ValueChanged<CropShape> onCropShapeChanged;
  final VoidCallback onResetTransform;
  final VoidCallback onAutoCutout;
  final VoidCallback onResetCutout;
  final ValueChanged<CutoutSubMode> onCutoutSubModeChanged;
  final ValueChanged<double> onEraserSizeChanged;
  final ValueChanged<double> onOutlineWidthChanged;
  final ValueChanged<double>? onOutlineWidthChangeEnd;
  final ValueChanged<Color> onOutlineColorChanged;
  final ValueChanged<Color> onBrushColorChanged;
  final ValueChanged<double> onBrushSizeChanged;
  final VoidCallback onClearBrush;
  final VoidCallback onAddText;
  final VoidCallback onDeleteSelectedLayer;
  final ValueChanged<String> onAddEmoji;
  final ValueChanged<MotionPreset> onMotionPresetChanged;
  final VoidCallback onToggleRecordAudio;
  final VoidCallback onPickAudioFile;
  final VoidCallback onPickAudioFromVideo;
  final VoidCallback onTrimCurrentAudio;
  final VoidCallback onTogglePlayAudio;
  final VoidCallback onRemoveAudio;

  const EditorToolPanel({
    super.key,
    required this.activeTool,
    required this.doc,
    required this.cutoutSubMode,
    required this.isSegmenting,
    required this.brushColor,
    required this.brushSize,
    required this.eraserSize,
    required this.isRecording,
    required this.isPlayingAudio,
    required this.recordingSeconds,
    required this.selectedLayerId,
    required this.onCropShapeChanged,
    required this.onResetTransform,
    required this.onAutoCutout,
    required this.onResetCutout,
    required this.onCutoutSubModeChanged,
    required this.onEraserSizeChanged,
    required this.onOutlineWidthChanged,
    this.onOutlineWidthChangeEnd,
    required this.onOutlineColorChanged,
    required this.onBrushColorChanged,
    required this.onBrushSizeChanged,
    required this.onClearBrush,
    required this.onAddText,
    required this.onDeleteSelectedLayer,
    required this.onAddEmoji,
    required this.onMotionPresetChanged,
    required this.onToggleRecordAudio,
    required this.onPickAudioFile,
    required this.onPickAudioFromVideo,
    required this.onTrimCurrentAudio,
    required this.onTogglePlayAudio,
    required this.onRemoveAudio,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        10,
      ),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        border: Border(
          top: BorderSide(color: tokens.borderSubtle, width: 1),
        ),
      ),
      child: switch (activeTool) {
        EditorTool.crop => _buildCropPanel(tokens, textTheme),
        EditorTool.cutout => _buildCutoutPanel(tokens, textTheme),
        EditorTool.outline => _buildOutlinePanel(tokens, textTheme),
        EditorTool.brush => _buildBrushPanel(tokens, textTheme),
        EditorTool.text => _buildTextPanel(tokens),
        EditorTool.emoji => _buildEmojiPanel(tokens, textTheme),
        EditorTool.motion => _buildMotionPanel(tokens, textTheme),
        EditorTool.audio => _buildAudioPanel(tokens, textTheme),
      },
    );
  }

  Widget _buildCropPanel(StikerKuTokens tokens, TextTheme textTheme) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Bentuk Crop & Posisi Foto (Cubit/Geser)',
                style: textTheme.labelSmall,
              ),
            ),
            TextButton.icon(
              onPressed: onResetTransform,
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: const Text('Reset'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 48,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: CropShape.values.length,
            separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
            itemBuilder: (_, idx) {
              final shape = CropShape.values[idx];
              final selected = doc.cropShape == shape;
              return ChoiceChip(
                label: Text(shape.label),
                selected: selected,
                onSelected: (_) {
                  HapticFeedback.selectionClick();
                  onCropShapeChanged(shape);
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCutoutPanel(StikerKuTokens tokens, TextTheme textTheme) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              ElevatedButton.icon(
                onPressed: (isSegmenting || doc.isMultiFrameSource)
                    ? null
                    : onAutoCutout,
                icon: isSegmenting
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: tokens.onEmerald,
                        ),
                      )
                    : const Icon(Icons.auto_fix_high_rounded, size: 18),
                label: Text(
                  isSegmenting ? 'Memproses...' : 'Auto Cutout AI',
                ),
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              ChoiceChip(
                label: const Text('Magic Wand'),
                avatar: const Icon(Icons.colorize_rounded, size: 16),
                selected: cutoutSubMode == CutoutSubMode.magicWand,
                onSelected: doc.isMultiFrameSource
                    ? null
                    : (_) {
                        HapticFeedback.selectionClick();
                        onCutoutSubModeChanged(CutoutSubMode.magicWand);
                      },
              ),
              const SizedBox(width: AppSpacing.sm),
              ChoiceChip(
                label: const Text('Hapus Manual'),
                avatar: const Icon(Icons.cleaning_services_rounded, size: 16),
                selected: cutoutSubMode == CutoutSubMode.manualErase,
                onSelected: (_) {
                  HapticFeedback.selectionClick();
                  onCutoutSubModeChanged(CutoutSubMode.manualErase);
                },
              ),
              const SizedBox(width: AppSpacing.sm),
              ChoiceChip(
                label: const Text('Pulihkan'),
                avatar: const Icon(Icons.healing_rounded, size: 16),
                selected: cutoutSubMode == CutoutSubMode.manualRestore,
                onSelected: (_) {
                  HapticFeedback.selectionClick();
                  onCutoutSubModeChanged(CutoutSubMode.manualRestore);
                },
              ),
              const SizedBox(width: AppSpacing.sm),
              TextButton(
                onPressed: onResetCutout,
                child: const Text('Reset BG'),
              ),
            ],
          ),
        ),
        if (cutoutSubMode != CutoutSubMode.magicWand)
          Row(
            children: [
              Text('Ukuran Kuas', style: textTheme.labelSmall),
              Expanded(
                child: Slider(
                  value: eraserSize,
                  min: 8,
                  max: 72,
                  onChanged: onEraserSizeChanged,
                ),
              ),
              Text(
                '${eraserSize.round()}px',
                style: textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildOutlinePanel(StikerKuTokens tokens, TextTheme textTheme) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Text('Garis Tepi', style: textTheme.labelSmall),
            Expanded(
              child: Slider(
                key: const Key('editor_outline_slider'),
                value: doc.outlineWidth,
                min: 0,
                max: 24,
                onChanged: onOutlineWidthChanged,
                onChangeEnd: onOutlineWidthChangeEnd,
              ),
            ),
            Text(
              doc.outlineWidth < 0.5 ? 'Off' : '${doc.outlineWidth.round()}px',
              style: textTheme.labelMedium?.copyWith(
                color: tokens.emeraldBright,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        _ColorDotRow(
          selected: doc.outlineColor,
          onSelect: onOutlineColorChanged,
        ),
      ],
    );
  }

  Widget _buildBrushPanel(StikerKuTokens tokens, TextTheme textTheme) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Text('Kuas', style: textTheme.labelSmall),
            Expanded(
              child: Slider(
                value: brushSize,
                min: 4,
                max: 44,
                onChanged: onBrushSizeChanged,
              ),
            ),
            Text(
              '${brushSize.round()}px',
              style: textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            TextButton(
              onPressed: doc.brushStrokes.isEmpty ? null : onClearBrush,
              child: const Text('Hapus Coretan'),
            ),
          ],
        ),
        _ColorDotRow(
          selected: brushColor,
          onSelect: onBrushColorChanged,
        ),
      ],
    );
  }

  Widget _buildTextPanel(StikerKuTokens tokens) {
    return Row(
      children: [
        Expanded(
          child: ElevatedButton.icon(
            key: const Key('editor_add_text_btn'),
            onPressed: onAddText,
            icon: const Icon(Icons.text_fields_rounded),
            label: const Text('Tambah Teks Baru'),
          ),
        ),
        if (selectedLayerId != null) ...[
          const SizedBox(width: 10),
          OutlinedButton.icon(
            onPressed: onDeleteSelectedLayer,
            icon: Icon(
              Icons.delete_outline_rounded,
              color: tokens.dangerCoral,
            ),
            label: Text(
              'Hapus Layer',
              style: TextStyle(color: tokens.dangerCoral),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildEmojiPanel(StikerKuTokens tokens, TextTheme textTheme) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Ketuk Emoji untuk Menambahkan ke Kanvas',
                style: textTheme.labelSmall,
              ),
            ),
            if (selectedLayerId != null)
              TextButton.icon(
                onPressed: onDeleteSelectedLayer,
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 17,
                  color: tokens.dangerCoral,
                ),
                label: Text(
                  'Hapus',
                  style: TextStyle(color: tokens.dangerCoral),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 52,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: EditorPalettes.emojis.length,
            separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
            itemBuilder: (_, idx) {
              final e = EditorPalettes.emojis[idx];
              return Semantics(
                button: true,
                label: 'Tambah emoji $e',
                child: InkWell(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onAddEmoji(e);
                  },
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  child: Container(
                    width: 48,
                    height: 48,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: tokens.surfaceElevated,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: Border.all(color: tokens.borderSubtle),
                    ),
                    child: Text(e, style: const TextStyle(fontSize: 25)),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildMotionPanel(StikerKuTokens tokens, TextTheme textTheme) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          doc.isMultiFrameSource
              ? 'Sumber Video/GIF (sudah bergerak • efek opsional):'
              : 'Buat Foto Jadi Stiker Bergerak (Animated WebP):',
          style: textTheme.labelSmall,
        ),
        const SizedBox(height: AppSpacing.sm),
        SizedBox(
          height: 48,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: MotionPreset.values.length,
            separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
            itemBuilder: (_, idx) {
              final preset = MotionPreset.values[idx];
              final isSelected = doc.motionPreset == preset;
              return ChoiceChip(
                label: Text(preset.label),
                selected: isSelected,
                selectedColor: tokens.animatedViolet.withValues(alpha: 0.24),
                onSelected: (_) {
                  HapticFeedback.selectionClick();
                  onMotionPresetChanged(preset);
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildAudioPanel(StikerKuTokens tokens, TextTheme textTheme) {
    final hasAudio = doc.hasAudio;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isRecording) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: tokens.dangerCoral.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(
                color: tokens.dangerCoral.withValues(alpha: 0.45),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.fiber_manual_record_rounded,
                      color: tokens.dangerCoral,
                      size: 16,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Merekam suara • $recordingSeconds / 15 detik',
                      style: textTheme.labelMedium?.copyWith(
                        color: tokens.dangerCoral,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: (recordingSeconds / 15.0).clamp(0.0, 1.0),
                    minHeight: 6,
                    backgroundColor: tokens.surfaceElevated,
                    valueColor:
                        AlwaysStoppedAnimation<Color>(tokens.dangerCoral),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ] else if (hasAudio) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: tokens.audioAmber.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(
                color: tokens.audioAmber.withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              children: [
                IconButton(
                  tooltip: isPlayingAudio ? 'Hentikan audio' : 'Putar audio',
                  onPressed: onTogglePlayAudio,
                  icon: Icon(
                    isPlayingAudio
                        ? Icons.stop_circle_rounded
                        : Icons.play_circle_fill_rounded,
                    color: tokens.audioAmber,
                    size: 30,
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        doc.audioTitle ?? 'Audio Stiker Terpasang',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.labelLarge?.copyWith(fontSize: 13),
                      ),
                      Text(
                        isPlayingAudio
                            ? 'Preview Sinkron aktif • ${(doc.audioDurationMs / 1000).toStringAsFixed(1)} dtk'
                            : 'Audio Stiker • ${(doc.audioDurationMs / 1000).toStringAsFixed(1)} dtk',
                        style: textTheme.labelSmall?.copyWith(
                          color: isPlayingAudio
                              ? tokens.emeraldBright
                              : tokens.audioAmber,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const Key('editor_audio_trim_btn'),
                  onPressed: onTrimCurrentAudio,
                  icon: Icon(
                    Icons.content_cut_rounded,
                    color: tokens.audioAmber,
                  ),
                  tooltip: 'Potong Audio (1–10 detik)',
                ),
                IconButton(
                  onPressed: onRemoveAudio,
                  icon: Icon(
                    Icons.close_rounded,
                    color: tokens.textSecondary,
                  ),
                  tooltip: 'Hapus Audio (kembali No Audio)',
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: onToggleRecordAudio,
                style: ElevatedButton.styleFrom(
                  backgroundColor:
                      isRecording ? tokens.dangerCoral : tokens.audioAmber,
                  foregroundColor:
                      isRecording ? Colors.white : tokens.onAudioAmber,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                icon: Icon(
                  isRecording ? Icons.stop_rounded : Icons.mic_rounded,
                  size: 18,
                ),
                label: Text(
                  isRecording ? 'Stop (${recordingSeconds}d)' : 'Rekam',
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('editor_audio_pick_file_btn'),
                onPressed: isRecording ? null : onPickAudioFile,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                icon: const Icon(Icons.audio_file_rounded, size: 18),
                label: const Text('Audio'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('editor_audio_from_video_btn'),
                onPressed: isRecording ? null : onPickAudioFromVideo,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                icon: const Icon(Icons.movie_filter_rounded, size: 18),
                label: const Text('Video'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
