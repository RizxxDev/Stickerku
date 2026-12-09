import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/sticker_pack.dart';
import '../services/sticker_archive_service.dart';
import '../theme/app_theme.dart';
import 'checkerboard_painter.dart';

class ImportPreviewSheet extends StatefulWidget {
  final ImportInspectionResult inspection;
  final List<StickerPack> existingPacks;
  final StickerArchiveService archiveService;
  final String? preselectedMergePackId;

  const ImportPreviewSheet({
    super.key,
    required this.inspection,
    required this.existingPacks,
    this.archiveService = const StickerArchiveService(),
    this.preselectedMergePackId,
  });

  static Future<List<StickerPack>?> show(
    BuildContext context, {
    required ImportInspectionResult inspection,
    required List<StickerPack> existingPacks,
    StickerArchiveService archiveService = const StickerArchiveService(),
    String? preselectedMergePackId,
  }) {
    return showModalBottomSheet<List<StickerPack>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.tokens(context).surfaceCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => ImportPreviewSheet(
        inspection: inspection,
        existingPacks: existingPacks,
        archiveService: archiveService,
        preselectedMergePackId: preselectedMergePackId,
      ),
    );
  }

  @override
  State<ImportPreviewSheet> createState() => _ImportPreviewSheetState();
}

class _ImportPreviewSheetState extends State<ImportPreviewSheet> {
  late final TextEditingController _packNameCtrl;
  late final TextEditingController _authorCtrl;
  late final List<StickerPack> _compatiblePacks;
  bool _createNewPack = true;
  String? _selectedMergePackId;
  bool _isImporting = false;

  @override
  void initState() {
    super.initState();
    _packNameCtrl =
        TextEditingController(text: widget.inspection.suggestedPackName);
    _authorCtrl =
        TextEditingController(text: widget.inspection.suggestedAuthor);

    _compatiblePacks = widget.existingPacks.where((p) {
      if (p.isFull) return false;
      if (widget.inspection.isSinglePackStaticOnly && !p.isAnimated) return true;
      if (widget.inspection.isSinglePackAnimatedOnly && p.isAnimated) {
        return true;
      }
      return false;
    }).toList();

    if (widget.preselectedMergePackId != null &&
        _compatiblePacks
            .any((p) => p.identifier == widget.preselectedMergePackId)) {
      _createNewPack = false;
      _selectedMergePackId = widget.preselectedMergePackId;
    } else if (_compatiblePacks.isNotEmpty &&
        widget.inspection.candidates.length == 1) {
      _createNewPack = false;
      _selectedMergePackId = _compatiblePacks.first.identifier;
    }
  }

  Future<void> _executeImport() async {
    if (_isImporting) return;
    setState(() => _isImporting = true);
    HapticFeedback.mediumImpact();

    try {
      final packs = await widget.archiveService.executeImport(
        inspection: widget.inspection,
        packName: _packNameCtrl.text.trim(),
        author: _authorCtrl.text.trim(),
        mergeIntoPackId: _createNewPack ? null : _selectedMergePackId,
      );
      if (!mounted) return;
      Navigator.pop(context, packs);
    } catch (e) {
      if (mounted) {
        setState(() => _isImporting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal mengimpor stiker: $e')),
        );
      }
    }
  }

  @override
  void dispose() {
    _packNameCtrl.dispose();
    _authorCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;
    final ins = widget.inspection;
    final previewItems = ins.candidates.take(12).toList();

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.md,
          AppSpacing.xl,
          MediaQuery.of(context).viewInsets.bottom + AppSpacing.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: tokens.borderSubtle,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Text('Preview Import Stiker', style: textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Periksa isi file sebelum disimpan ke koleksi StikerKu.',
              style: textTheme.bodySmall?.copyWith(color: tokens.textSecondary),
            ),
            const SizedBox(height: AppSpacing.md),
            SizedBox(
              height: 76,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: previewItems.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final cand = previewItems[idx];
                  return Container(
                    width: 76,
                    decoration: BoxDecoration(
                      color: tokens.studioCanvasBg,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: Border.all(color: tokens.borderSubtle),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(15),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CustomPaint(
                            painter: CheckerboardPainter.forTokens(
                              tokens,
                              forceDarkStudio: true,
                            ),
                          ),
                          if (File(cand.stagedImagePath).existsSync())
                            Padding(
                              padding: const EdgeInsets.all(6),
                              child: Image.file(
                                File(cand.stagedImagePath),
                                fit: BoxFit.contain,
                              ),
                            ),
                          if (cand.hasAudio)
                            Positioned(
                              right: 4,
                              bottom: 4,
                              child: CircleAvatar(
                                radius: 10,
                                backgroundColor: tokens.audioAmber,
                                child: Icon(
                                  Icons.volume_up_rounded,
                                  size: 12,
                                  color: tokens.onAudioAmber,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _BadgeChip(
                  label: '${ins.candidates.length} Stiker',
                  color: tokens.emeraldBright,
                ),
                if (ins.staticCount > 0)
                  _BadgeChip(
                    label: '${ins.staticCount} Statis',
                    color: tokens.textSecondary,
                  ),
                if (ins.animatedCount > 0)
                  _BadgeChip(
                    label: '${ins.animatedCount} Bergerak',
                    color: tokens.animatedViolet,
                  ),
                if (ins.audioCount > 0)
                  _BadgeChip(
                    label: '${ins.audioCount} Bersuara',
                    color: tokens.audioAmber,
                  ),
              ],
            ),
            if (ins.willSplitMixedTypes ||
                ins.plannedPackCount > 1 ||
                ins.needsNormalizationCount > 0) ...[
              const SizedBox(height: AppSpacing.md),
              Container(
                key: const Key('import_auto_normalize_banner'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: tokens.audioAmber.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(
                    color: tokens.audioAmber.withValues(alpha: 0.4),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (ins.willSplitMixedTypes)
                      Text(
                        '• Arsip mencampur statis & bergerak — otomatis dipisah agar diterima WhatsApp.',
                        style: textTheme.bodySmall,
                      ),
                    if (ins.plannedPackCount > 1 && !ins.willSplitMixedTypes)
                      Text(
                        '• Jumlah > 30 stiker — otomatis dipecah menjadi ${ins.plannedPackCount} pack (maks 30/pack WA).',
                        style: textTheme.bodySmall,
                      ),
                    if (ins.needsNormalizationCount > 0)
                      Text(
                        '• ${ins.needsNormalizationCount} file akan dinormalisasi otomatis ke format 512×512 WebP WhatsApp.',
                        style: textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            if (_compatiblePacks.isNotEmpty) ...[
              Row(
                children: [
                  ChoiceChip(
                    label: const Text('Buat Pack Baru'),
                    selected: _createNewPack,
                    onSelected: (_) => setState(() => _createNewPack = true),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('Gabung ke Pack Ada'),
                    selected: !_createNewPack,
                    onSelected: (_) => setState(() {
                      _createNewPack = false;
                      _selectedMergePackId ??=
                          _compatiblePacks.first.identifier;
                    }),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            if (!_createNewPack && _compatiblePacks.isNotEmpty)
              DropdownButtonFormField<String>(
                initialValue: _selectedMergePackId,
                decoration: const InputDecoration(
                  labelText: 'Pilih Sticker Pack Tujuan',
                  prefixIcon: Icon(Icons.collections_bookmark_rounded),
                ),
                items: _compatiblePacks
                    .map(
                      (p) => DropdownMenuItem(
                        value: p.identifier,
                        child: Text(
                          '${p.name} (${p.stickerCount}/30)',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setState(() => _selectedMergePackId = v),
              )
            else ...[
              TextField(
                key: const Key('import_pack_name_input'),
                controller: _packNameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nama Sticker Pack',
                  prefixIcon: Icon(Icons.folder_special_rounded),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                key: const Key('import_author_input'),
                controller: _authorCtrl,
                decoration: const InputDecoration(
                  labelText: 'Author By',
                  prefixIcon: Icon(Icons.person_outline_rounded),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            ElevatedButton.icon(
              key: const Key('import_confirm_btn'),
              onPressed: _isImporting ? null : _executeImport,
              icon: _isImporting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.file_download_done_rounded),
              label: Text(
                _isImporting
                    ? 'Mengimpor Stiker...'
                    : 'Import Sekarang (${ins.candidates.length})',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BadgeChip extends StatelessWidget {
  final String label;
  final Color color;

  const _BadgeChip({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}
