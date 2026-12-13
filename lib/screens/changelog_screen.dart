import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/changelog_entry.dart';
import '../services/app_update_service.dart';
import '../services/native_bridge_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_alerts.dart';
import '../widgets/stiker_ui.dart';

class ChangelogScreen extends StatefulWidget {
  final List<ChangelogRelease> releases;
  final Future<AppUpdateInfo?> Function()? onCheckUpdateOverride;

  const ChangelogScreen({
    super.key,
    this.releases = appChangelogReleases,
    this.onCheckUpdateOverride,
  });

  @override
  State<ChangelogScreen> createState() => _ChangelogScreenState();
}

class _ChangelogScreenState extends State<ChangelogScreen> {
  ChangelogCategory? _selectedCategory;
  bool _isCheckingUpdate = false;

  Future<void> _checkUpdateManually() async {
    if (_isCheckingUpdate) return;
    HapticFeedback.lightImpact();
    if (!await NativeBridgeService.isInternetAvailable()) {
      if (!mounted) return;
      await showNoInternetAlert(
        context,
        featureName: 'Cek Update Aplikasi',
      );
      return;
    }

    setState(() => _isCheckingUpdate = true);
    AppUpdateInfo? info;
    try {
      info = widget.onCheckUpdateOverride != null
          ? await widget.onCheckUpdateOverride!()
          : await AppUpdateService.checkForUpdate(respectDismissed: false);
    } finally {
      if (mounted) {
        setState(() => _isCheckingUpdate = false);
      }
    }
    if (!mounted) return;
    if (info != null) {
      await showAppUpdateAlert(context, info: info);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'StikerKu sudah versi terbaru (v$appCurrentVersion).',
          ),
        ),
      );
    }
  }

  Color _categoryColor(StikerKuTokens tokens, ChangelogCategory cat) =>
      switch (cat) {
        ChangelogCategory.feature => tokens.emeraldBright,
        ChangelogCategory.fix => tokens.dangerCoral,
        ChangelogCategory.improvement => tokens.animatedViolet,
      };

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;

    final visibleReleases = widget.releases
        .map((rel) {
          final items = _selectedCategory == null
              ? rel.items
              : rel.items
                  .where((item) => item.category == _selectedCategory)
                  .toList();
          return (release: rel, items: items);
        })
        .where((entry) => entry.items.isNotEmpty)
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Riwayat Pembaruan'),
        actions: [
          IconButton(
            key: const Key('changelog_check_update_btn'),
            tooltip: 'Cek Update Aplikasi',
            onPressed: _isCheckingUpdate ? null : _checkUpdateManually,
            icon: _isCheckingUpdate
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.system_update_alt_rounded),
          ),
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.md),
            child: Center(
              child: Container(
                key: const Key('changelog_version_badge'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: tokens.emerald.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(
                    color: tokens.emerald.withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  'v$appCurrentVersion',
                  style: textTheme.labelSmall?.copyWith(
                    color: tokens.emeraldBright,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 54,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: 6,
                ),
                children: [
                  ChoiceChip(
                    key: const Key('changelog_filter_all'),
                    label: const Text('Semua'),
                    selected: _selectedCategory == null,
                    onSelected: (_) {
                      HapticFeedback.selectionClick();
                      setState(() => _selectedCategory = null);
                    },
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    key: const Key('changelog_filter_feature'),
                    label: Text(ChangelogCategory.feature.label),
                    selected: _selectedCategory == ChangelogCategory.feature,
                    onSelected: (_) {
                      HapticFeedback.selectionClick();
                      setState(
                        () => _selectedCategory = ChangelogCategory.feature,
                      );
                    },
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    key: const Key('changelog_filter_fix'),
                    label: Text(ChangelogCategory.fix.label),
                    selected: _selectedCategory == ChangelogCategory.fix,
                    onSelected: (_) {
                      HapticFeedback.selectionClick();
                      setState(
                        () => _selectedCategory = ChangelogCategory.fix,
                      );
                    },
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    key: const Key('changelog_filter_improvement'),
                    label: Text(ChangelogCategory.improvement.label),
                    selected:
                        _selectedCategory == ChangelogCategory.improvement,
                    onSelected: (_) {
                      HapticFeedback.selectionClick();
                      setState(
                        () => _selectedCategory = ChangelogCategory.improvement,
                      );
                    },
                  ),
                ],
              ),
            ),
            Expanded(
              child: visibleReleases.isEmpty
                  ? Center(
                      child: Text(
                        'Belum ada catatan untuk kategori ini.',
                        style: textTheme.bodyMedium?.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        AppSpacing.sm,
                        AppSpacing.lg,
                        AppSpacing.xl,
                      ),
                      itemCount: visibleReleases.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: AppSpacing.md),
                      itemBuilder: (context, index) {
                        final entry = visibleReleases[index];
                        final release = entry.release;
                        return StudioSurfaceCard(
                          accentColor:
                              release.isLatest ? tokens.emerald : null,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    release.version,
                                    style: textTheme.titleLarge,
                                  ),
                                  const SizedBox(width: 8),
                                  if (release.isLatest)
                                    StatusPill(
                                      dense: true,
                                      label: 'Terbaru',
                                      color: tokens.emeraldBright,
                                    ),
                                  const Spacer(),
                                  Text(
                                    release.date,
                                    style: textTheme.bodySmall?.copyWith(
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                release.summary,
                                style: textTheme.bodySmall?.copyWith(
                                  color: tokens.textSecondary,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              for (var i = 0; i < entry.items.length; i++) ...[
                                if (i > 0) const SizedBox(height: 10),
                                _ChangelogItemRow(
                                  item: entry.items[i],
                                  badgeColor: _categoryColor(
                                    tokens,
                                    entry.items[i].category,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChangelogItemRow extends StatelessWidget {
  final ChangelogItem item;
  final Color badgeColor;

  const _ChangelogItemRow({
    required this.item,
    required this.badgeColor,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 3,
            margin: const EdgeInsets.symmetric(vertical: 2),
            decoration: BoxDecoration(
              color: badgeColor.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusPill(
                      dense: true,
                      label: item.category.label,
                      color: badgeColor,
                    ),
                    Text(
                      item.title,
                      style: textTheme.titleSmall?.copyWith(fontSize: 13.5),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  item.description,
                  style: textTheme.bodySmall?.copyWith(
                    color: tokens.textSecondary,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
