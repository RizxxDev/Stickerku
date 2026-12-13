import 'package:material_ui/material_ui.dart';

import '../services/app_update_service.dart';
import '../services/native_bridge_service.dart';
import '../theme/app_theme.dart';
import 'stiker_ui.dart';

/// Shows an alert dialog when an internet-dependent action is triggered offline.
Future<void> showNoInternetAlert(
  BuildContext context, {
  required String featureName,
  String? offlineHint,
}) {
  final tokens = AppTheme.tokens(context);
  final textTheme = Theme.of(context).textTheme;

  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const Key('no_internet_alert_dialog'),
      backgroundColor: tokens.surfaceCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      title: Row(
        children: [
          TintedIconWell(
            icon: Icons.wifi_off_rounded,
            color: tokens.dangerCoral,
            size: 40,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              'Tidak Ada Koneksi Internet',
              style: textTheme.titleMedium,
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Fitur "$featureName" membutuhkan koneksi internet agar dapat terhubung dengan server.',
            style: textTheme.bodyMedium?.copyWith(color: tokens.textSecondary),
          ),
          if (offlineHint != null && offlineHint.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: tokens.surfaceElevated,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: tokens.borderSubtle),
              ),
              child: Text(
                offlineHint,
                style: textTheme.bodySmall?.copyWith(color: tokens.textPrimary),
              ),
            ),
          ],
        ],
      ),
      actions: [
        ElevatedButton(
          key: const Key('no_internet_alert_ok_btn'),
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Mengerti'),
        ),
      ],
    ),
  );
}

/// Shows an update alert dialog when a newer GitHub Release is available.
Future<void> showAppUpdateAlert(
  BuildContext context, {
  required AppUpdateInfo info,
  Future<bool> Function(String url)? onOpenUrl,
}) {
  final tokens = AppTheme.tokens(context);
  final textTheme = Theme.of(context).textTheme;

  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const Key('app_update_alert_dialog'),
      backgroundColor: tokens.surfaceCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      title: Row(
        children: [
          TintedIconWell(
            icon: Icons.system_update_rounded,
            color: tokens.emeraldBright,
            size: 40,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              'Update Tersedia!',
              style: textTheme.titleMedium,
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            StatusPill(
              dense: true,
              icon: Icons.new_releases_rounded,
              label: 'v${info.currentVersion} → v${info.latestVersion}',
              color: tokens.emeraldBright,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              info.releaseTitle,
              style: textTheme.titleSmall,
            ),
            if (info.releaseNotes.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: tokens.surfaceElevated,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: tokens.borderSubtle),
                ),
                child: Text(
                  info.releaseNotes,
                  style: textTheme.bodySmall?.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('app_update_later_btn'),
          onPressed: () async {
            await AppUpdateService.dismissVersion(info.latestVersion);
            if (ctx.mounted) Navigator.pop(ctx);
          },
          child: const Text('Nanti'),
        ),
        ElevatedButton.icon(
          key: const Key('app_update_download_btn'),
          onPressed: () async {
            final launcher = onOpenUrl ?? NativeBridgeService.openExternalUrl;
            final opened = await launcher(info.downloadUrl);
            if (!ctx.mounted) return;
            Navigator.pop(ctx);
            if (!opened && context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Tidak dapat membuka browser untuk mengunduh update.'),
                ),
              );
            }
          },
          icon: const Icon(Icons.download_rounded, size: 18),
          label: const Text('Unduh Update'),
        ),
      ],
    ),
  );
}
