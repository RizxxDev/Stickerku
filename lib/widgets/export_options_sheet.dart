import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/sticker_item.dart';
import '../models/sticker_pack.dart';
import '../services/native_bridge_service.dart';
import '../services/sticker_archive_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import 'sound_sticker_wa_sheet.dart';

class ExportOptionsSheet {
  static Future<void> showForPack(
    BuildContext context, {
    required StickerPack pack,
    StorageService storage = const StorageService(),
  }) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;
    final archiveService = StickerArchiveService(storage: storage);

    Future<void> runExport({required bool saveToDownloads}) async {
      Navigator.pop(context);
      try {
        final outFile = await archiveService.exportPackAsWastickers(pack);
        final fileName = outFile.uri.pathSegments.last;
        if (saveToDownloads) {
          final saved = await NativeBridgeService.saveFileToDownloads(
            sourcePath: outFile.path,
            fileName: fileName,
            mimeType: 'application/octet-stream',
          );
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Pack tersimpan ke $saved')),
            );
          }
        } else {
          await NativeBridgeService.shareFileGeneric(
            filePath: outFile.path,
            mimeType: 'application/octet-stream',
            text:
                'Sticker Pack "${pack.name}" oleh ${pack.author} (buka dengan StikerKu / Sticker Maker)',
            subject: '${pack.name}.wastickers',
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Gagal mengekspor pack: $e')),
          );
        }
      }
    }

    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: tokens.surfaceCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => SafeArea(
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
              _HandleBar(tokens: tokens),
              Text('Export Pack "${pack.name}"', style: textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(
                'Format .wastickers extended — membawa semua stiker WebP, metadata, dan audio StikerKu.',
                style: textTheme.bodySmall?.copyWith(color: tokens.textSecondary),
              ),
              const SizedBox(height: AppSpacing.lg),
              _ExportTile(
                key: const Key('export_pack_share_btn'),
                icon: Icons.share_rounded,
                color: tokens.emeraldBright,
                title: 'Bagikan Pack (.wastickers)',
                subtitle: 'Kirim via WhatsApp, Telegram, atau aplikasi lain',
                onTap: () => runExport(saveToDownloads: false),
              ),
              const SizedBox(height: AppSpacing.sm),
              _ExportTile(
                key: const Key('export_pack_downloads_btn'),
                icon: Icons.download_done_rounded,
                color: tokens.animatedViolet,
                title: 'Simpan ke Downloads/StikerKu',
                subtitle: 'Simpan file .wastickers langsung ke memori HP',
                onTap: () => runExport(saveToDownloads: true),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Future<void> showForSticker(
    BuildContext context, {
    required StickerPack pack,
    required StickerItem item,
    StorageService storage = const StorageService(),
  }) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;

    Future<void> handleSingleFile({
      required String sourcePath,
      required String fileName,
      required String mimeType,
      required bool saveToDownloads,
    }) async {
      Navigator.pop(context);
      if (!await File(sourcePath).exists()) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('File stiker tidak ditemukan.')),
          );
        }
        return;
      }
      try {
        if (saveToDownloads) {
          final saved = await NativeBridgeService.saveFileToDownloads(
            sourcePath: sourcePath,
            fileName: fileName,
            mimeType: mimeType,
          );
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Tersimpan ke $saved')),
            );
          }
        } else {
          await NativeBridgeService.shareFileGeneric(
            filePath: sourcePath,
            mimeType: mimeType,
            text: '${item.name} • by ${pack.author}',
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Gagal memproses file: $e')),
          );
        }
      }
    }

    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: tokens.surfaceCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => SafeArea(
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
              _HandleBar(tokens: tokens),
              Text('Export "${item.name}"', style: textTheme.titleLarge),
              const SizedBox(height: AppSpacing.md),
              if (item.hasAudio) ...[
                _ExportTile(
                  icon: Icons.volume_up_rounded,
                  color: tokens.audioAmber,
                  title: 'Buat Sound Sticker Asli di WA',
                  subtitle: 'Siapkan di Galeri untuk Pembuat Stiker Bersuara WA',
                  onTap: () {
                    Navigator.pop(context);
                    SoundStickerWaSheet.show(
                      context,
                      item: item,
                      pack: pack,
                      storage: storage,
                    );
                  },
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              _ExportTile(
                icon: Icons.sticky_note_2_rounded,
                color: tokens.emeraldBright,
                title: 'Simpan File Stiker (.webp)',
                subtitle: 'Tersimpan di Downloads/StikerKu dengan EXIF WhatsApp',
                onTap: () async {
                  final path = await storage.resolveStickerFilePath(
                    pack.identifier,
                    item.imageFile,
                  );
                  if (!context.mounted) return;
                  await handleSingleFile(
                    sourcePath: path,
                    fileName: '${_safeName(item.name)}.webp',
                    mimeType: 'image/webp',
                    saveToDownloads: true,
                  );
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              _ExportTile(
                icon: Icons.share_rounded,
                color: tokens.emerald,
                title: 'Bagikan File Stiker (.webp)',
                subtitle: 'Kirim file .webp untuk di-import ulang atau dicadangkan',
                onTap: () async {
                  final path = await storage.resolveStickerFilePath(
                    pack.identifier,
                    item.imageFile,
                  );
                  if (!context.mounted) return;
                  await handleSingleFile(
                    sourcePath: path,
                    fileName: '${_safeName(item.name)}.webp',
                    mimeType: 'image/webp',
                    saveToDownloads: false,
                  );
                },
              ),
              if (item.previewPngPath != null) ...[
                const SizedBox(height: AppSpacing.sm),
                _ExportTile(
                  icon: Icons.image_rounded,
                  color: tokens.animatedViolet,
                  title: 'Simpan sebagai PNG Transparan',
                  subtitle: 'Simpan gambar preview 512×512 ke Downloads/StikerKu',
                  onTap: () => handleSingleFile(
                    sourcePath: item.previewPngPath!,
                    fileName: '${_safeName(item.name)}.png',
                    mimeType: 'image/png',
                    saveToDownloads: true,
                  ),
                ),
              ],
              if (item.hasAudio) ...[
                const SizedBox(height: AppSpacing.sm),
                _ExportTile(
                  icon: Icons.music_note_rounded,
                  color: tokens.audioAmber,
                  title: 'Simpan File Suara Stiker',
                  subtitle: 'Simpan track audio asli ke Downloads/StikerKu',
                  onTap: () {
                    final ext = item.audioPath!.split('.').last;
                    handleSingleFile(
                      sourcePath: item.audioPath!,
                      fileName: '${_safeName(item.name)}_audio.$ext',
                      mimeType: ext == 'ogg' ? 'audio/ogg' : 'audio/mp4',
                      saveToDownloads: true,
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static String _safeName(String name) {
    final cleaned = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return cleaned.isEmpty ? 'stiker' : cleaned;
  }
}

class _HandleBar extends StatelessWidget {
  final StikerKuTokens tokens;

  const _HandleBar({required this.tokens});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 40,
        height: 4,
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          color: tokens.borderSubtle,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}

class _ExportTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _ExportTile({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;

    return Material(
      color: tokens.surfaceElevated,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: tokens.borderSubtle),
          ),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: color.withValues(alpha: 0.16),
                child: Icon(icon, color: color, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: textTheme.labelLarge),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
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
    );
  }
}
