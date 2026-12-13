import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/changelog_entry.dart';
import '../theme/app_theme.dart';

class ChangelogScreen extends StatefulWidget {
  final List<ChangelogRelease> releases;

  const ChangelogScreen({
    super.key,
    this.releases = appChangelogReleases,
  });

  @override
  State<ChangelogScreen> createState() => _ChangelogScreenState();
}

class _ChangelogScreenState extends State<ChangelogScreen> {
  ChangelogCategory? _selectedCategory;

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
                        return Container(
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          decoration: BoxDecoration(
                            color: tokens.surfaceCard,
                            borderRadius: BorderRadius.circular(AppRadius.lg),
                            border: Border.all(
                              color: release.isLatest
                                  ? tokens.emerald.withValues(alpha: 0.45)
                                  : tokens.borderSubtle,
                            ),
                          ),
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
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: tokens.emerald
                                            .withValues(alpha: 0.18),
                                        borderRadius:
                                            BorderRadius.circular(AppRadius.sm),
                                      ),
                                      child: Text(
                                        'Terbaru',
                                        style: textTheme.labelSmall?.copyWith(
                                          color: tokens.emeraldBright,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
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
                                if (i > 0) const SizedBox(height: AppSpacing.sm),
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

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          constraints: const BoxConstraints(minWidth: 82),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: badgeColor.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(AppRadius.sm),
            border: Border.all(color: badgeColor.withValues(alpha: 0.45)),
          ),
          child: Text(
            item.category.label,
            style: textTheme.labelSmall?.copyWith(
              color: badgeColor,
              fontWeight: FontWeight.w800,
              fontSize: 11,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.title,
                style: textTheme.titleSmall?.copyWith(fontSize: 13.5),
              ),
              const SizedBox(height: 2),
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
    );
  }
}
