import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3e_core/m3e_core.dart';

/// Section header using Material 3 labelLarge typography.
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
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 20, 4, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: tt.labelMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      subtitle!,
                      style: tt.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant.withValues(alpha: 0.8),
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

/// Material 3 Expressive card powered by [M3ESegmentedItem].
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.selected = false,
    this.radius = 24,
  });

  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final bool selected;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return M3ESegmentedColumn(
      outerRadius: radius,
      innerRadius: radius,
      color: cs.surfaceContainer,
      selectedColor: cs.secondaryContainer,
      isSelected: (_) => selected,
      padding: padding,
      onTap: onTap != null ? (_) => onTap!() : null,
      children: [child],
    );
  }
}

/// Material 3 Expressive segmented grouped list powered by [M3ESegmentedColumn].
class AppGroupedColumn extends StatelessWidget {
  const AppGroupedColumn({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return M3ESegmentedColumn(
      outerRadius: 24,
      innerRadius: 6,
      gap: 3,
      color: cs.surfaceContainer,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      children: children,
    );
  }
}

class AppIconBadge extends StatelessWidget {
  const AppIconBadge({
    super.key,
    required this.icon,
    this.color,
    this.backgroundColor,
    this.size = 38,
    this.shape = Shapes.square,
  });

  final IconData icon;
  final Color? color;
  final Color? backgroundColor;
  final double size;
  final Shapes shape;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return M3EContainer(
      shape,
      width: size,
      height: size,
      color: backgroundColor ?? cs.primaryContainer,
      child: Icon(icon, size: size * 0.5, color: color ?? cs.onPrimaryContainer),
    );
  }
}

/// Full-width Material 3 Expressive segmented selector powered by [M3ESegmentedRow].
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
    if (segments.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return M3ESegmentedRow(
      outerRadius: 16,
      innerRadius: 6,
      gap: 3,
      selectedRadius: 16,
      pressedScale: 0.96,
      color: cs.surfaceContainerHigh,
      selectedColor: cs.primary,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      isSelected: (i) => segments[i].value == value,
      onTap: (i) => onChanged(segments[i].value),
      children: [
        for (final s in segments)
          Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (s.icon != null) ...[
                Icon(
                  s.icon,
                  size: 16,
                  color: s.value == value ? cs.onPrimary : cs.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  s.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: s.value == value ? cs.onPrimary : cs.onSurface,
                  ),
                ),
              ),
            ],
          ),
      ],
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
  Widget build(BuildContext context) =>
      Switch(value: value, onChanged: onChanged);
}

/// Shared Material 3 Expressive slider colors bound to the active [ColorScheme].
M3ESliderColors appSliderColors(ColorScheme cs) => M3ESliderColors(
      thumbColor: cs.primary,
      disabledThumbColor: cs.onSurface.withValues(alpha: 0.38),
      activeTrackColor: cs.primary,
      inactiveTrackColor: cs.surfaceContainerHighest,
      disabledActiveTrackColor: cs.onSurface.withValues(alpha: 0.38),
      disabledInactiveTrackColor: cs.onSurface.withValues(alpha: 0.12),
      activeTickColor: cs.onPrimary.withValues(alpha: 0.6),
      inactiveTickColor: cs.onSurfaceVariant.withValues(alpha: 0.4),
      disabledActiveTickColor: cs.onSurface.withValues(alpha: 0.2),
      disabledInactiveTickColor: cs.onSurface.withValues(alpha: 0.2),
    );

/// Material 3 Expressive slider powered by [M3ESlider].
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
    final cs = Theme.of(context).colorScheme;
    return M3ESlider(
      value: value.clamp(min, max),
      min: min,
      max: max,
      divisions: divisions,
      label: label,
      decoration: M3ESliderDecoration(
        trackHeight: 10,
        trackCornerRadius: 99,
        thumbWidth: 5,
        thumbHeight: 26,
        colors: appSliderColors(cs),
      ),
      onChanged: onChanged,
      onChangeEnd: onChangeEnd,
    );
  }
}

/// Buffers continuous slider drag edits locally and commits once on release.
class AppDraftValue extends StatefulWidget {
  const AppDraftValue({
    super.key,
    required this.value,
    required this.onCommit,
    required this.builder,
  });

  final double value;
  final ValueChanged<double> onCommit;
  final Widget Function(
    BuildContext context,
    double currentValue,
    ValueChanged<double> onChanged,
    ValueChanged<double> onChangeEnd,
  ) builder;

  @override
  State<AppDraftValue> createState() => _AppDraftValueState();
}

class _AppDraftValueState extends State<AppDraftValue> {
  double? _draft;

  @override
  void didUpdateWidget(covariant AppDraftValue oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _draft = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = _draft ?? widget.value;
    return widget.builder(
      context,
      current,
      (v) => setState(() => _draft = v),
      (v) {
        setState(() => _draft = v);
        widget.onCommit(v);
      },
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
    if (onDeleted != null) {
      return InputChip(
        label: Text(label),
        selected: selected,
        onPressed: onPressed,
        onDeleted: onDeleted,
      );
    }
    return FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onPressed(),
    );
  }
}

/// Material 3 Expressive button powered by [M3EButton].
class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.primary = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return M3EButton(
      onPressed: onPressed,
      style: primary ? M3EButtonStyle.filled : M3EButtonStyle.tonal,
      size: M3EButtonSize.sm,
      decoration: M3EButtonDecoration.styleFrom(
        backgroundColor: primary ? cs.primary : cs.surfaceContainerHigh,
        foregroundColor: primary ? cs.onPrimary : cs.onSurface,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 17),
            const SizedBox(width: 6),
          ],
          Text(label),
        ],
      ),
    );
  }
}

/// Material 3 Expressive list row powered by [M3EListItem].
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
    final item = M3EListItem(
      leading: leading,
      headline: Text(title),
      supportingText: subtitle != null ? Text(subtitle!) : null,
      trailing: trailing,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    );
    if (onTap == null) return item;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: item,
    );
  }
}

class AppTextField extends StatelessWidget {
  const AppTextField({
    super.key,
    required this.controller,
    this.hintText,
    this.maxLines = 1,
    this.autofocus = false,
    this.monospace = false,
    this.onChanged,
  });

  final TextEditingController controller;
  final String? hintText;
  final int maxLines;
  final bool autofocus;
  final bool monospace;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return TextField(
      controller: controller,
      autofocus: autofocus,
      maxLines: maxLines,
      onChanged: onChanged,
      style: TextStyle(
        fontSize: monospace ? 12 : 14,
        fontFamily: monospace ? 'monospace' : null,
      ),
      decoration: InputDecoration(
        hintText: hintText,
        filled: true,
        fillColor: cs.surfaceContainerHighest.withValues(alpha: 0.6),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}

/// Material 3 Expressive anchored dropdown menu powered by [M3EMenuAnchor],
/// opening right-aligned under the trigger's trailing value.
class AppDropdownTrigger<T> extends StatelessWidget {
  const AppDropdownTrigger({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
    required this.child,
  });

  final List<({T value, String label})> items;
  final T selected;
  final ValueChanged<T> onSelected;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return M3EMenuAnchor(
      menuChildren: [
        for (final item in items)
          M3EMenuItemButton(
            onPressed: () => onSelected(item.value),
            trailingIcon: item.value == selected
                ? Icon(Icons.check_rounded, size: 18, color: cs.primary)
                : null,
            child: Text(
              item.label,
              style: TextStyle(
                color: item.value == selected ? cs.primary : cs.onSurface,
                fontWeight:
                    item.value == selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
      ],
      builder: (ctx, controller, child) => InkWell(
        onTap: () {
          if (controller.isOpen) {
            controller.close();
          } else {
            final box = ctx.findRenderObject() as RenderBox?;
            final pos = box != null
                ? Offset(box.size.width, box.size.height)
                : null;
            controller.open(position: pos);
          }
        },
        borderRadius: BorderRadius.circular(14),
        child: child,
      ),
      child: child,
    );
  }
}

/// Maps a Soundcore setting ID to an appropriate Material rounded icon.
IconData iconForSettingId(String id) {
  final k = id.toLowerCase();
  if (k.contains('wind')) return Icons.air_rounded;
  if (k.contains('gaming') || k.contains('game')) {
    return Icons.sports_esports_rounded;
  }
  if (k.contains('wear') || k.contains('ear')) return Icons.hearing_rounded;
  if (k.contains('touch') || k.contains('button') || k.contains('lock')) {
    return Icons.touch_app_rounded;
  }
  if (k.contains('tone') || k.contains('prompt') || k.contains('voice')) {
    return Icons.notifications_active_rounded;
  }
  if (k.contains('bass') ||
      k.contains('spatial') ||
      k.contains('3d') ||
      k.contains('ldac')) {
    return Icons.graphic_eq_rounded;
  }
  if (k.contains('multi') || k.contains('dual') || k.contains('bluetooth')) {
    return Icons.devices_rounded;
  }
  if (k.contains('power') || k.contains('sleep') || k.contains('auto')) {
    return Icons.bedtime_rounded;
  }
  if (k.contains('volume') || k.contains('limiter') || k.contains('hearing')) {
    return Icons.volume_up_rounded;
  }
  if (k.contains('light') || k.contains('led') || k.contains('color')) {
    return Icons.light_mode_rounded;
  }
  return Icons.tune_rounded;
}

/// Renders the bundled Soundcore product photo for [modelCode] (e.g.
/// `SoundcoreA3947`), falling back to a headphones icon if unavailable.
class DeviceImage extends StatelessWidget {
  const DeviceImage({
    super.key,
    required this.modelCode,
    required this.size,
  });

  final String modelCode;
  final double size;

  static const _assets = <String, String>{
    'a3004': 'webp',
    'a3005': 'webp',
    'a3027': 'webp',
    'a3028': 'webp',
    'a3029': 'webp',
    'a3033': 'webp',
    'a3035': 'webp',
    'a3040': 'webp',
    'a3062': 'webp',
    'a3116': 'webp',
    'a3330': 'webp',
    'a3388': 'webp',
    'a3876': 'png',
    'a3909': 'webp',
    'a3926': 'webp',
    'a3930': 'webp',
    'a3931': 'webp',
    'a3933': 'webp',
    'a3935': 'webp',
    'a3936': 'webp',
    'a3939': 'webp',
    'a3944': 'webp',
    'a3945': 'webp',
    'a3947': 'webp',
    'a3948': 'webp',
    'a3949': 'webp',
    'a3951': 'webp',
    'a3952': 'png',
    'a3953': 'webp',
    'a3954': 'webp',
    'a3955': 'webp',
    'a3957': 'webp',
    'a3959': 'webp',
    'a3968': 'webp',
    'd1101': 'webp',
    'd1202': 'png',
    'd1202c': 'png',
    'd1301': 'webp',
    'd1402': 'png',
  };

  static String? assetPathFor(String modelCode) {
    var code = modelCode
        .replaceFirst(RegExp(r'^soundcore', caseSensitive: false), '')
        .toLowerCase();
    if (code == 'd1202') code = 'd1202c';
    final ext = _assets[code];
    return ext != null ? 'assets/devices/$code.$ext' : null;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final path = assetPathFor(modelCode);
    Widget fallback() => M3EContainer(
          Shapes.l4LeafClover,
          width: size,
          height: size,
          color: cs.primaryContainer,
          child: Icon(
            Icons.headphones_rounded,
            size: size * 0.46,
            color: cs.onPrimaryContainer,
          ),
        );

    if (path == null) return fallback();
    return Image.asset(
      path,
      width: size,
      height: size,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => fallback(),
    );
  }
}

/// Tactile M3E spring bounce driven by [SpringSimulation] on press/release
/// or whenever [triggerKey] changes.
class AppSpringBounce extends StatefulWidget {
  const AppSpringBounce({
    super.key,
    required this.child,
    this.triggerKey,
    this.spring = Springs.expressiveFastSpatial,
    this.pressScale = 0.92,
  });

  final Widget child;
  final Object? triggerKey;
  final SpringDescription spring;
  final double pressScale;

  @override
  State<AppSpringBounce> createState() => _AppSpringBounceState();
}

class _AppSpringBounceState extends State<AppSpringBounce>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl =
      AnimationController.unbounded(vsync: this, value: 1.0);

  @override
  void didUpdateWidget(covariant AppSpringBounce oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerKey != oldWidget.triggerKey) {
      _ctrl.animateWith(SpringSimulation(widget.spring, 0.86, 1.0, 2.2));
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _press() => _ctrl.animateWith(
        SpringSimulation(widget.spring, _ctrl.value, widget.pressScale, 0),
      );

  void _release() => _ctrl.animateWith(
        SpringSimulation(widget.spring, _ctrl.value, 1.0, 1.8),
      );

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _press(),
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, child) => Transform.scale(
          scale: _ctrl.value.clamp(0.75, 1.25),
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}

/// Presents a Material 3 modal bottom sheet with 28dp top corners, drag handle,
/// and proper keyboard / safe-area insets.
/// shortcut: bypasses m3e_core's M3EBottomSheet (which renders an un-animated
/// square overshoot slab and double-animates over showModalBottomSheet); revisit
/// if m3e_core fixes M3EBottomSheet's layout.
Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final cs = Theme.of(context).colorScheme;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: cs.surfaceContainerLow,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    clipBehavior: Clip.antiAlias,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (ctx) => ScrollConfiguration(
      behavior: ScrollConfiguration.of(ctx).copyWith(scrollbars: false),
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: builder(ctx),
          ),
        ),
      ),
    ),
  );
}

/// Dims and blocks interaction on settings when the device is disconnected
/// or a parent toggle disables them.
class AppDisabledOverlay extends StatelessWidget {
  const AppDisabledOverlay({
    super.key,
    required this.enabled,
    required this.child,
  });

  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !enabled,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        opacity: enabled ? 1.0 : 0.42,
        child: child,
      ),
    );
  }
}

/// Shows a compact floating Material 3 snackbar when a ScaffoldMessenger exists.
void showAppSnackBar(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
}

/// Returns true when the currently focused widget is an editable text field.
bool isTextInputFocused() {
  final ctx = FocusManager.instance.primaryFocus?.context;
  if (ctx == null) return false;
  if (ctx.widget is EditableText) return true;
  return ctx.findAncestorWidgetOfExactType<EditableText>() != null;
}
