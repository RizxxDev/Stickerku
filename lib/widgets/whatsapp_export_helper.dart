import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/sticker_pack.dart';
import '../services/native_bridge_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';

enum ShortPackAction {
  addMoreSticker,
  fillPlaceholdersAndAdd,
}

class WhatsAppExportHelper {
  /// Attempts to add [pack] to WhatsApp.
  /// If [pack] has fewer than 3 stickers, shows a flexible sheet letting the user
  /// either add another sticker to the pack OR auto-fill placeholder slots immediately.
  static Future<({StickerPack? updatedPack, bool wantsAddMore})>
      addPackWithFlexibleFlow({
    required BuildContext context,
    required StickerPack pack,
    StorageService storage = const StorageService(),
  }) async {
    var workingPack = pack;

    if (!workingPack.isReadyForWhatsApp) {
      final choice = await _showShortPackDialog(context, workingPack);
      if (choice == null || !context.mounted) {
        return (updatedPack: null, wantsAddMore: false);
      }
      if (choice == ShortPackAction.addMoreSticker) {
        return (updatedPack: null, wantsAddMore: true);
      }
      workingPack = await _runWithProgress<StickerPack>(
        context,
        'Menyiapkan ${workingPack.missingForWhatsApp} slot placeholder...',
        () => storage.fillPlaceholdersForWhatsApp(workingPack),
      );
      if (!context.mounted) {
        return (updatedPack: workingPack, wantsAddMore: false);
      }
    }

    try {
      final result = await NativeBridgeService.addStickerPackToWhatsApp(
        identifier: workingPack.identifier,
        name: workingPack.name,
      );
      if (!context.mounted) {
        return (updatedPack: workingPack, wantsAddMore: false);
      }
      if (result['added'] == true) {
        HapticFeedback.mediumImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Pack "${workingPack.name}" berhasil ditambahkan ke WhatsApp!',
            ),
          ),
        );
      } else if (result['cancelled'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Penambahan pack ke WhatsApp dibatalkan.'),
          ),
        );
      }
    } on PlatformException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e.message ?? 'Gagal menambahkan pack ke WhatsApp (${e.code}).',
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal menghubungkan ke WhatsApp: $e')),
        );
      }
    }

    return (updatedPack: workingPack, wantsAddMore: false);
  }

  static Future<ShortPackAction?> _showShortPackDialog(
    BuildContext context,
    StickerPack pack,
  ) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;
    final progress = (pack.stickerCount / StickerPack.minWhatsAppStickers)
        .clamp(0.0, 1.0);

    return showModalBottomSheet<ShortPackAction>(
      context: context,
      backgroundColor: tokens.surfaceCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadius.xl),
        ),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl,
              AppSpacing.lg,
              AppSpacing.xl,
              AppSpacing.xxl,
            ),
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
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: tokens.emerald.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      child: Icon(
                        Icons.info_outline_rounded,
                        color: tokens.emeraldBright,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Butuh Minimal 3 Stiker untuk WA',
                            style: textTheme.titleMedium,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Pack "${pack.name}" baru berisi ${pack.stickerCount}/3 stiker.',
                            style: textTheme.bodySmall?.copyWith(fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 8,
                    backgroundColor: tokens.surfaceElevated,
                    valueColor: AlwaysStoppedAnimation<Color>(tokens.emerald),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'Aturan resmi WhatsApp mewajibkan minimal 3 stiker per pack. Pilih cara cepat yang Anda mau:',
                  style: textTheme.bodySmall?.copyWith(fontSize: 13),
                ),
                const SizedBox(height: AppSpacing.lg),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      Navigator.pop(ctx, ShortPackAction.fillPlaceholdersAndAdd);
                    },
                    icon: const Icon(Icons.auto_awesome_rounded),
                    label: Text(
                      'Isi ${pack.missingForWhatsApp} Slot Placeholder & Add ke WA',
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      Navigator.pop(ctx, ShortPackAction.addMoreSticker);
                    },
                    icon: const Icon(Icons.add_photo_alternate_rounded),
                    label: const Text('Tambah Stiker Lagi ke Pack Ini'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  static Future<T> _runWithProgress<T>(
    BuildContext context,
    String message,
    Future<T> Function() task,
  ) async {
    final tokens = AppTheme.tokens(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          backgroundColor: tokens.surfaceCard,
          content: Row(
            children: [
              const CircularProgressIndicator(),
              const SizedBox(width: AppSpacing.lg),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(color: tokens.textPrimary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    try {
      return await task();
    } finally {
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    }
  }
}
