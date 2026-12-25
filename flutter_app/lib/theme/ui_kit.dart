import 'package:flutter/widgets.dart';
import 'package:m3e_core/m3e_core.dart';
import 'package:material_ui/material_ui.dart' as m3;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../state/theme_controller.dart';

class AppDesignScope extends InheritedWidget {
  const AppDesignScope({
    super.key,
    required this.designSystem,
    required super.child,
  });

  final AppDesignSystem designSystem;

  static AppDesignSystem of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppDesignScope>();
    return scope?.designSystem ?? AppDesignSystem.m3e;
  }

  static bool isPrism(BuildContext context) =>
      of(context) == AppDesignSystem.prism;

  @override
  bool updateShouldNotify(AppDesignScope oldWidget) =>
      designSystem != oldWidget.designSystem;
}

class AppPalette {
  const AppPalette({
    required this.brightness,
    required this.primary,
    required this.onPrimary,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.secondary,
    required this.secondaryContainer,
    required this.onSecondaryContainer,
    required this.tertiary,
    required this.surface,
    required this.surfaceLow,
    required this.surfaceContainer,
    required this.surfaceHigh,
    required this.onSurface,
    required this.onSurfaceVariant,
    required this.outlineVariant,
    required this.error,
    required this.errorContainer,
    required this.onErrorContainer,
  });

  final Brightness brightness;
  final Color primary;
  final Color onPrimary;
  final Color primaryContainer;
  final Color onPrimaryContainer;
  final Color secondary;
  final Color secondaryContainer;
  final Color onSecondaryContainer;
  final Color tertiary;
  final Color surface;
  final Color surfaceLow;
  final Color surfaceContainer;
  final Color surfaceHigh;
  final Color onSurface;
  final Color onSurfaceVariant;
  final Color outlineVariant;
  final Color error;
  final Color errorContainer;
  final Color onErrorContainer;

  bool get isDark => brightness == Brightness.dark;

  static AppPalette of(BuildContext context) {
    if (AppDesignScope.isPrism(context)) {
      final cs = prism.Theme.of(context).colorScheme;
      return AppPalette(
        brightness: cs.brightness,
        primary: cs.primary,
        onPrimary: cs.onPrimary,
        primaryContainer: cs.primaryContainer,
        onPrimaryContainer: cs.onPrimaryContainer,
        secondary: cs.secondary,
        secondaryContainer: cs.secondaryContainer,
        onSecondaryContainer: cs.onSecondaryContainer,
        tertiary: cs.tertiary,
        surface: cs.surface,
        surfaceLow: cs.surfaceContainerLow,
        surfaceContainer: cs.surfaceContainer,
        surfaceHigh: cs.surfaceContainerHigh,
        onSurface: cs.onSurface,
        onSurfaceVariant: cs.onSurfaceVariant,
        outlineVariant: cs.outlineVariant,
        error: cs.error,
        errorContainer: cs.errorContainer,
        onErrorContainer: cs.onErrorContainer,
      );
    }
    final cs = m3.Theme.of(context).colorScheme;
    return AppPalette(
      brightness: cs.brightness,
      primary: cs.primary,
      onPrimary: cs.onPrimary,
      primaryContainer: cs.primaryContainer,
      onPrimaryContainer: cs.onPrimaryContainer,
      secondary: cs.secondary,
      secondaryContainer: cs.secondaryContainer,
      onSecondaryContainer: cs.onSecondaryContainer,
      tertiary: cs.tertiary,
      surface: cs.surface,
      surfaceLow: cs.surfaceContainerLow,
      surfaceContainer: cs.surfaceContainer,
      surfaceHigh: cs.surfaceContainerHigh,
      onSurface: cs.onSurface,
      onSurfaceVariant: cs.onSurfaceVariant,
      outlineVariant: cs.outlineVariant,
      error: cs.error,
      errorContainer: cs.errorContainer,
      onErrorContainer: cs.onErrorContainer,
    );
  }
}

class AppSectionHeader extends StatelessWidget {
  const AppSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: p.onSurface,
                  ),
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      subtitle!,
                      style: TextStyle(
                        fontSize: 12,
                        color: p.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.accent = false,
  });

  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    if (AppDesignScope.isPrism(context)) {
      return prism.Card(
        inert: onTap == null,
        onPressed: onTap,
        radius: 22,
        fill: accent ? p.primaryContainer : p.surfaceContainer,
        padding: padding,
        child: child,
      );
    }

    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(24),
    );
    return m3.Material(
      color: accent ? p.primaryContainer : p.surfaceContainer,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: onTap != null
          ? m3.InkWell(
              onTap: onTap,
              child: Padding(padding: padding, child: child),
            )
          : Padding(padding: padding, child: child),
    );
  }
}

/// Renders a vertical group of rows using `M3ESegmentedColumn` in M3E mode
/// (expressive outer/inner corner radii) and an iOS-style grouped `prism.Card`
/// in Prism UI mode.
class AppGroupedColumn extends StatelessWidget {
  const AppGroupedColumn({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    final p = AppPalette.of(context);

    if (AppDesignScope.isPrism(context)) {
      return prism.Card(
        inert: true,
        radius: 20,
        fill: p.surfaceContainer,
        padding: EdgeInsets.zero,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: children[i],
              ),
              if (i < children.length - 1)
                Container(
                  height: 0.6,
                  margin: const EdgeInsets.only(left: 16),
                  color: p.outlineVariant.withValues(alpha: 0.5),
                ),
            ],
          ],
        ),
      );
    }

    return M3ESegmentedColumn(
      outerRadius: 22,
      innerRadius: 6,
      gap: 3,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      color: p.surfaceContainer,
      children: children,
    );
  }
}

class AppSegmentedSwitch<T> extends StatelessWidget {
  const AppSegmentedSwitch({
    super.key,
    required this.segments,
    required this.value,
    required this.onChanged,
  });

  final List<({T value, String label, IconData? icon})> segments;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    if (AppDesignScope.isPrism(context)) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: prism.SegmentedControl<T>(
          segments: [for (final s in segments) (s.value, s.label)],
          value: value,
          onChanged: onChanged,
        ),
      );
    }

    // M3E expressive connected pill switcher with smooth container morphing
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: p.surfaceHigh,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          for (final s in segments)
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(s.value),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  padding:
                      const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                  decoration: BoxDecoration(
                    color: s.value == value ? p.primary : m3.Colors.transparent,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (s.icon != null) ...[
                        Icon(
                          s.icon,
                          size: 16,
                          color: s.value == value
                              ? p.onPrimary
                              : p.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                      ],
                      Flexible(
                        child: Text(
                          s.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: s.value == value
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: s.value == value
                                ? p.onPrimary
                                : p.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class AppSwitch extends StatelessWidget {
  const AppSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    if (AppDesignScope.isPrism(context)) {
      return prism.Switch(value: value, onChanged: onChanged);
    }
    return m3.Switch(value: value, onChanged: onChanged);
  }
}

class AppSlider extends StatelessWidget {
  const AppSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    this.divisions,
    this.label,
    required this.onChanged,
    this.onChangeEnd,
  });

  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String? label;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final clamped = value.clamp(min, max);
    if (AppDesignScope.isPrism(context)) {
      return prism.Slider(
        value: clamped,
        min: min,
        max: max,
        divisions: divisions,
        label: label,
        onChanged: onChanged,
        onChangeEnd: onChangeEnd,
      );
    }
    return M3ESlider(
      value: clamped,
      min: min,
      max: max,
      divisions: divisions,
      label: label,
      onChanged: onChanged,
      onChangeEnd: onChangeEnd,
    );
  }
}

class AppChip extends StatelessWidget {
  const AppChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
    this.onDeleted,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;
  final VoidCallback? onDeleted;

  @override
  Widget build(BuildContext context) {
    if (AppDesignScope.isPrism(context)) {
      return prism.Chip(
        label: label,
        selected: selected,
        onPressed: onPressed,
        onDeleted: onDeleted,
      );
    }
    if (onDeleted != null) {
      return m3.InputChip(
        label: Text(label),
        selected: selected,
        onPressed: onPressed,
        onDeleted: onDeleted,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      );
    }
    return m3.ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onPressed(),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    );
  }
}

class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.primary = true,
    this.destructive = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool primary;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    if (AppDesignScope.isPrism(context)) {
      return prism.Card(
        onPressed: onPressed,
        isSelected: primary && !destructive,
        fillsSelection: primary && !destructive,
        isError: destructive,
        fill: primary || destructive ? null : p.surfaceHigh,
        radius: 14,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 16,
                color: destructive
                    ? p.onErrorContainer
                    : primary
                        ? p.onPrimary
                        : p.primary,
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: destructive
                    ? p.onErrorContainer
                    : primary
                        ? p.onPrimary
                        : p.onSurface,
              ),
            ),
          ],
        ),
      );
    }

    final child = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 17),
          const SizedBox(width: 6),
        ],
        Text(label),
      ],
    );

    if (destructive) {
      return m3.FilledButton.tonal(
        onPressed: onPressed,
        style: m3.FilledButton.styleFrom(
          backgroundColor: p.errorContainer,
          foregroundColor: p.onErrorContainer,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        child: child,
      );
    }
    if (primary) {
      return m3.FilledButton(
        onPressed: onPressed,
        style: m3.FilledButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        child: child,
      );
    }
    return m3.FilledButton.tonal(
      onPressed: onPressed,
      style: m3.FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      child: child,
    );
  }
}

class AppRow extends StatelessWidget {
  const AppRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final row = Row(
      children: [
        if (leading != null) ...[
          leading!,
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: p.onSurface,
                ),
              ),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    subtitle!,
                    style: TextStyle(
                      fontSize: 12,
                      color: p.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 12),
          trailing!,
        ],
      ],
    );

    if (onTap == null) return row;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: row,
    );
  }
}

/// Shows a bottom sheet / dialog that works identically under both MaterialApp
/// (M3E) and PrismApp (Prism UI) without depending on MaterialLocalizations.
Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final p = AppPalette.of(context);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Dismiss',
    barrierColor: const Color(0x88000000),
    transitionDuration: const Duration(milliseconds: 240),
    pageBuilder: (ctx, _, _) => Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 620),
        child: Container(
          margin: const EdgeInsets.fromLTRB(12, 24, 12, 12),
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          decoration: BoxDecoration(
            color: p.surfaceLow,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(
              color: p.outlineVariant.withValues(alpha: 0.35),
            ),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: p.outlineVariant,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                Flexible(child: builder(ctx)),
              ],
            ),
          ),
        ),
      ),
    ),
    transitionBuilder: (ctx, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.2),
          end: Offset.zero,
        ).animate(curved),
        child: FadeTransition(opacity: curved, child: child),
      );
    },
  );
}
