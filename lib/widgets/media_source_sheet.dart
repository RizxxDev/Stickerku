import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

enum MediaSourceChoice {
  galleryPhoto,
  cameraPhoto,
  galleryVideo,
  galleryGif,
}

class MediaSourceSheet extends StatelessWidget {
  final String? targetPackName;

  const MediaSourceSheet({super.key, this.targetPackName});

  static Future<MediaSourceChoice?> show(
    BuildContext context, {
    String? targetPackName,
  }) {
    return showModalBottomSheet<MediaSourceChoice>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => MediaSourceSheet(targetPackName: targetPackName),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;

    return Container(
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.xl),
        ),
        border: Border(
          top: BorderSide(color: tokens.borderSubtle, width: 1.2),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.md,
        AppSpacing.xl,
        AppSpacing.xxl,
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: tokens.borderSubtle,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                'Pilih Media untuk Stiker',
                style: textTheme.headlineSmall,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                targetPackName != null
                    ? 'Stiker baru akan ditambahkan ke pack "$targetPackName".'
                    : 'Bisa dijadikan stiker No Audio, With Audio, maupun Stiker Bergerak di editor.',
                style: textTheme.bodySmall?.copyWith(
                  fontSize: 13,
                  color: tokens.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              _SourceOptionTile(
                key: const Key('source_gallery_photo'),
                icon: Icons.photo_library_rounded,
                accent: tokens.emerald,
                title: 'Foto dari Galeri',
                subtitle:
                    'Edit foto, hapus background AI, tambah teks, gerak & audio',
                onTap: () {
                  HapticFeedback.lightImpact();
                  Navigator.pop(context, MediaSourceChoice.galleryPhoto);
                },
              ),
              const SizedBox(height: AppSpacing.md),
              _SourceOptionTile(
                key: const Key('source_camera_photo'),
                icon: Icons.camera_alt_rounded,
                accent: Theme.of(context).brightness == Brightness.dark
                    ? const Color(0xFF38BDF8)
                    : const Color(0xFF0277BD),
                title: 'Ambil Foto Kamera',
                subtitle: 'Jepret ekspresi langsung lalu ubah jadi stiker WA',
                onTap: () {
                  HapticFeedback.lightImpact();
                  Navigator.pop(context, MediaSourceChoice.cameraPhoto);
                },
              ),
              const SizedBox(height: AppSpacing.md),
              _SourceOptionTile(
                key: const Key('source_gallery_video'),
                icon: Icons.movie_creation_rounded,
                accent: tokens.animatedViolet,
                title: 'Video (Stiker Bergerak)',
                subtitle: 'Potong durasi video & opsional ambil suara videonya',
                onTap: () {
                  HapticFeedback.lightImpact();
                  Navigator.pop(context, MediaSourceChoice.galleryVideo);
                },
              ),
              const SizedBox(height: AppSpacing.md),
              _SourceOptionTile(
                key: const Key('source_gallery_gif'),
                icon: Icons.gif_box_rounded,
                accent: tokens.audioAmber,
                title: 'File GIF Bergerak',
                subtitle: 'Impor GIF dari penyimpanan lalu tambahkan teks/kuas',
                onTap: () {
                  HapticFeedback.lightImpact();
                  Navigator.pop(context, MediaSourceChoice.galleryGif);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SourceOptionTile extends StatelessWidget {
  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _SourceOptionTile({
    super.key,
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      label: '$title. $subtitle',
      child: Material(
        color: tokens.surfaceElevated,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 72),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: tokens.borderSubtle),
              ),
              child: Row(
                children: [
                  ExcludeSemantics(
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      child: Icon(icon, color: accent, size: 24),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          title,
                          style: textTheme.titleSmall?.copyWith(fontSize: 15),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: textTheme.bodySmall?.copyWith(
                            color: tokens.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ExcludeSemantics(
                    child: Icon(
                      Icons.chevron_right_rounded,
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
