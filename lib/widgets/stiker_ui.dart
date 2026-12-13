import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Subtle tactile press wrapper (0.97 scale) that honors system reduced-motion.
class StudioPressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;

  const StudioPressable({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.97,
  });

  @override
  State<StudioPressable> createState() => _StudioPressableState();
}

class _StudioPressableState extends State<StudioPressable> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value || !mounted) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final scaled = AnimatedScale(
      scale: (_pressed && widget.onTap != null && !disableAnimations)
          ? widget.pressedScale
          : 1.0,
      duration: AppMotion.fast,
      curve: Curves.easeOutCubic,
      child: widget.child,
    );

    if (widget.onTap == null) return scaled;

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: scaled,
    );
  }
}

/// Layered studio surface container with crisp hairline border and soft ambient shadow.
class StudioSurfaceCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double radius;
  final Color? accentColor;
  final bool elevated;
  final bool pressable;
  final VoidCallback? onTap;

  const StudioSurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.margin,
    this.radius = AppRadius.lg,
    this.accentColor,
    this.elevated = false,
    this.pressable = true,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final topSurface = accentColor != null
        ? Color.alphaBlend(
            accentColor!.withValues(alpha: isDark ? 0.08 : 0.05),
            elevated ? tokens.surfaceElevated : tokens.surfaceGlass,
          )
        : (elevated ? tokens.surfaceElevated : tokens.surfaceGlass);
    final bottomSurface = elevated ? tokens.surfaceGlass : tokens.surfaceCard;
    final borderColor = accentColor != null
        ? accentColor!.withValues(alpha: isDark ? 0.42 : 0.35)
        : (elevated ? tokens.borderHighlight : tokens.borderSubtle);

    final decoration = BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [topSurface, bottomSurface],
      ),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: borderColor, width: 1.0),
      boxShadow: [
        BoxShadow(
          color: accentColor != null
              ? accentColor!.withValues(alpha: isDark ? 0.09 : 0.07)
              : tokens.shadowColor,
          blurRadius: 14,
          offset: const Offset(0, 5),
        ),
      ],
    );

    final content = Container(
      padding: padding,
      decoration: decoration,
      child: child,
    );

    Widget wrapped = onTap != null
        ? Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(radius),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(radius),
              child: content,
            ),
          )
        : content;

    if (onTap != null && pressable) {
      wrapped = StudioPressable(onTap: onTap, child: wrapped);
    }

    if (margin != null) {
      return Padding(padding: margin!, child: wrapped);
    }
    return wrapped;
  }
}

/// Clean uppercase studio section header with optional trailing badge or action.
class StudioSectionHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  const StudioSectionHeader({
    super.key,
    required this.title,
    this.trailing,
    this.padding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Text(
              title.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.labelSmall?.copyWith(
                color: tokens.textSecondary,
                letterSpacing: 0.75,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppSpacing.sm),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// Softly pulsing skeleton placeholder list matching Pack card geometry.
class StudioSkeletonList extends StatefulWidget {
  final int itemCount;

  const StudioSkeletonList({
    super.key,
    this.itemCount = 2,
  });

  @override
  State<StudioSkeletonList> createState() => _StudioSkeletonListState();
}

class _StudioSkeletonListState extends State<StudioSkeletonList>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _controller.value = 0.6;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        108,
      ),
      itemCount: widget.itemCount,
      separatorBuilder: (_, _) => const SizedBox(height: 14),
      itemBuilder: (_, _) => AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final opacity =
              disableAnimations ? 0.65 : (0.45 + _controller.value * 0.45);
          return Opacity(opacity: opacity, child: child);
        },
        child: StudioSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SkeletonBox(
                          width: 150,
                          height: 16,
                          color: tokens.surfaceElevated,
                        ),
                        const SizedBox(height: 6),
                        _SkeletonBox(
                          width: 112,
                          height: 12,
                          color: tokens.surfaceElevated,
                        ),
                      ],
                    ),
                  ),
                  _SkeletonBox(
                    width: 82,
                    height: 24,
                    radius: AppRadius.sm,
                    color: tokens.surfaceElevated,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  for (var i = 0; i < 3; i++) ...[
                    if (i > 0) const SizedBox(width: AppSpacing.sm),
                    _SkeletonBox(
                      width: 72,
                      height: 72,
                      radius: AppRadius.md,
                      color: tokens.surfaceElevated,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              _SkeletonBox(
                width: double.infinity,
                height: 36,
                radius: AppRadius.md,
                color: tokens.surfaceElevated,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SkeletonBox extends StatelessWidget {
  final double width;
  final double height;
  final double radius;
  final Color color;

  const _SkeletonBox({
    required this.width,
    required this.height,
    this.radius = 6,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// Centered studio processing overlay shown over the editor canvas during AI tasks.
class StudioProcessingOverlay extends StatelessWidget {
  final String label;
  final String? subtitle;

  const StudioProcessingOverlay({
    super.key,
    required this.label,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;

    return Positioned.fill(
      child: AbsorbPointer(
        child: Container(
          decoration: BoxDecoration(
            color: tokens.scrimOverlay,
            borderRadius: BorderRadius.circular(AppRadius.xl),
          ),
          alignment: Alignment.center,
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xl,
              vertical: AppSpacing.lg,
            ),
            decoration: BoxDecoration(
              color: tokens.surfaceCard,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: tokens.borderHighlight),
              boxShadow: [
                BoxShadow(
                  color: tokens.shadowColor,
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 30,
                  height: 30,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.8,
                    color: tokens.emeraldBright,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: textTheme.titleSmall,
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle!,
                    textAlign: TextAlign.center,
                    style: textTheme.bodySmall?.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Bottom studio dock item with top active indicator bar, feature dot, and press micro-interaction.
class StudioDockTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final Color? indicatorColor;
  final VoidCallback onTap;

  const StudioDockTile({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.indicatorColor,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Semantics(
      button: true,
      selected: selected,
      label: 'Alat $label',
      child: StudioPressable(
        onTap: onTap,
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(AppRadius.md),
            child: AnimatedContainer(
              duration: AppMotion.fast,
              width: 78,
              constraints: const BoxConstraints(minHeight: 56),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: selected
                    ? tokens.emerald.withValues(alpha: isDark ? 0.16 : 0.12)
                    : tokens.surfaceCard,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(
                  color: selected ? tokens.borderActive : tokens.borderSubtle,
                  width: selected ? 1.25 : 1.0,
                ),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (selected)
                    Positioned(
                      top: 0,
                      left: 16,
                      right: 16,
                      child: Container(
                        height: 2.5,
                        decoration: BoxDecoration(
                          color: tokens.emeraldBright,
                          borderRadius: const BorderRadius.vertical(
                            bottom: Radius.circular(3),
                          ),
                        ),
                      ),
                    ),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        icon,
                        size: 20,
                        color: selected
                            ? tokens.emeraldBright
                            : tokens.textSecondary,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.labelSmall?.copyWith(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: selected
                              ? tokens.emeraldBright
                              : tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  if (indicatorColor != null)
                    Positioned(
                      top: 6,
                      right: 8,
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: indicatorColor,
                          shape: BoxShape.circle,
                        ),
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

/// Softly tinted icon container for quick-create actions, sheet headers, and empty states.
class TintedIconWell extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  final double iconSize;
  final double radius;
  final bool isCircle;

  const TintedIconWell({
    super.key,
    required this.icon,
    required this.color,
    this.size = 44.0,
    this.iconSize = 22.0,
    this.radius = AppRadius.md,
    this.isCircle = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.16 : 0.12),
        shape: isCircle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: isCircle ? null : BorderRadius.circular(radius),
        border: Border.all(color: color.withValues(alpha: isDark ? 0.34 : 0.28)),
      ),
      child: Icon(icon, color: color, size: iconSize),
    );
  }
}

/// High-contrast semantic capsule badge used uniformly across cards, headers, and changelogs.
class StatusPill extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;
  final bool dense;

  const StatusPill({
    super.key,
    required this.label,
    required this.color,
    this.icon,
    this.dense = false,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 8 : 10,
        vertical: dense ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.16 : 0.12),
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: color.withValues(alpha: isDark ? 0.36 : 0.30)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: dense ? 13 : 14, color: color),
            SizedBox(width: dense ? 4 : 5),
          ],
          Text(
            label,
            style: textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

/// Consistent drag-handle and title header for StikerKu modal bottom sheets.
class SheetScaffoldHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color? accentColor;
  final Widget? trailing;

  const SheetScaffoldHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.accentColor,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;
    final accent = accentColor ?? tokens.emerald;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 42,
            height: 4,
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: tokens.borderHighlight,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (icon != null) ...[
              TintedIconWell(
                icon: icon!,
                color: accent,
                size: 44,
                iconSize: 22,
                isCircle: true,
              ),
              const SizedBox(width: AppSpacing.md),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: textTheme.titleLarge),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: textTheme.bodySmall?.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: AppSpacing.sm),
              trailing!,
            ],
          ],
        ),
      ],
    );
  }
}

/// Sleek WhatsApp minimum-3 readiness meter with gradient fill and caption.
class WaReadinessBar extends StatelessWidget {
  final int current;
  final int requiredCount;
  final String helperText;

  const WaReadinessBar({
    super.key,
    required this.current,
    this.requiredCount = 3,
    required this.helperText,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;
    final fraction = (current / requiredCount).clamp(0.0, 1.0);
    final ready = current >= requiredCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  height: 7,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(color: tokens.surfaceElevated),
                      FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: fraction,
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: ready
                                  ? [tokens.emerald, tokens.emeraldBright]
                                  : [tokens.audioAmber, tokens.emerald],
                            ),
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '$current/$requiredCount',
              style: textTheme.labelSmall?.copyWith(
                color: ready ? tokens.emeraldBright : tokens.textSecondary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Text(
          helperText,
          style: textTheme.bodySmall?.copyWith(
            color: tokens.textSecondary,
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}
