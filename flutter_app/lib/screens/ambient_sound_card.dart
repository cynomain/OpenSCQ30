import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3e_core/m3e_core.dart';

import '../models/openscq30_models.dart';
import '../state/app_controller.dart';
import '../theme/ui_kit.dart';

class AmbientSoundCard extends StatelessWidget {
  const AmbientSoundCard({
    super.key,
    required this.device,
    required this.controller,
  });

  final DeviceStateSnapshot device;
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final ambient = device.setting('ambientSoundMode');
    final ancMode = device.setting('noiseCancelingMode');
    final manualAnc = device.setting('manualNoiseCanceling') ??
        device.setting('customNoiseCanceling');
    final manualAncId = device.setting('manualNoiseCanceling') != null
        ? 'manualNoiseCanceling'
        : 'customNoiseCanceling';
    final transparencyMode = device.setting('transparencyMode');
    final wind = device.setting('windNoiseSuppression');

    if (ambient == null && ancMode == null && wind == null) {
      return const SizedBox.shrink();
    }

    final activeMode =
        ambient is SelectSetting ? ambient.value.toLowerCase() : null;
    final isAnc = activeMode == null || activeMode.contains('noisecanceling');
    final isTransparency =
        activeMode == null || activeMode.contains('transparency');
    final isNormal = activeMode != null && activeMode.contains('normal');
    final isManualAnc = ancMode is! SelectSetting ||
        ancMode.value.toLowerCase().contains('manual') ||
        ancMode.value.toLowerCase().contains('custom');

    return AppDisabledOverlay(
      enabled: device.isConnected,
      child: AppCard(
        padding: const EdgeInsets.all(18),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                _AnimatedAmbientHeaderIcon(
                  mode: activeMode ?? '',
                  color: cs.primary,
                ),
                const SizedBox(width: 10),
                Text(
                  'Ambient Sound',
                  style: tt.titleMedium?.copyWith(
                    color: cs.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            if (ambient is SelectSetting) ...[
              const SizedBox(height: 14),
              Builder(
                builder: (context) {
                  final options = _orderedAmbientOptions(ambient);
                  return M3ESegmentedRow(
                    outerRadius: 20,
                    innerRadius: 6,
                    gap: 3,
                    selectedRadius: 20,
                    pressedScale: 0.96,
                    color: cs.surfaceContainerHigh,
                    selectedColor: cs.primary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 14,
                    ),
                    isSelected: (i) => options[i].value == ambient.value,
                    onTap: (i) => controller.updateSetting(
                      'ambientSoundMode',
                      encodeSettingValue('string', options[i].value),
                    ),
                    children: [
                      for (final opt in options)
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _AnimatedAmbientIcon(
                              modeId: opt.value,
                              selected: opt.value == ambient.value,
                              color: opt.value == ambient.value
                                  ? cs.onPrimary
                                  : cs.onSurfaceVariant,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              opt.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: tt.labelMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: opt.value == ambient.value
                                    ? cs.onPrimary
                                    : cs.onSurface,
                              ),
                            ),
                          ],
                        ),
                    ],
                  );
                },
              ),
            ],
            if (isAnc && ancMode is SelectSetting) ...[
              const SizedBox(height: 14),
              _NestedAmbientDropdown(
                title: 'Mode',
                select: ancMode.select,
                current: ancMode.value,
                onSelected: (v) => controller.updateSetting(
                  'noiseCancelingMode',
                  encodeSettingValue('string', v),
                ),
              ),
            ],
            if (isTransparency && transparencyMode is SelectSetting) ...[
              const SizedBox(height: 14),
              _NestedAmbientDropdown(
                title: 'Mode',
                select: transparencyMode.select,
                current: transparencyMode.value,
                onSelected: (v) => controller.updateSetting(
                  'transparencyMode',
                  encodeSettingValue('string', v),
                ),
              ),
            ],
            if (isAnc && isManualAnc && manualAnc is RangeSetting) ...[
              const SizedBox(height: 12),
              AppDraftValue(
                value: manualAnc.value.toDouble(),
                onCommit: (v) => controller.updateSetting(
                  manualAncId,
                  encodeSettingValue('i32', v.round()),
                ),
                builder: (context, currentVal, onChanged, onChangeEnd) =>
                    Container(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            device.titleForSetting(manualAncId),
                            style: tt.labelLarge?.copyWith(color: cs.onSurface),
                          ),
                          Text(
                            '${currentVal.round()} / ${manualAnc.max}',
                            style: tt.labelLarge?.copyWith(
                              color: cs.primary,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      AppSlider(
                        value: currentVal,
                        min: manualAnc.min.toDouble(),
                        max: manualAnc.max.toDouble(),
                        divisions: ((manualAnc.max - manualAnc.min) ~/
                                (manualAnc.step == 0 ? 1 : manualAnc.step))
                            .clamp(1, 50),
                        label: '${currentVal.round()}',
                        onChanged: onChanged,
                        onChangeEnd: onChangeEnd,
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (!isNormal && wind is ToggleSetting) ...[
              const SizedBox(height: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: AppRow(
                  title: 'Wind Noise Reduction',
                  onTap: () => controller.updateSetting(
                    'windNoiseSuppression',
                    encodeSettingValue('bool', !wind.value),
                  ),
                  trailing: AppSwitch(
                    value: wind.value,
                    onChanged: (v) => controller.updateSetting(
                      'windNoiseSuppression',
                      encodeSettingValue('bool', v),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      ),
    );
  }

  /// Orders Ambient Sound options as: ANC | Normal | Transparency
  /// so Normal is always in the middle.
  List<({String value, String label})> _orderedAmbientOptions(
    SelectSetting ambient,
  ) {
    final items = <({String value, String label, int rank})>[];
    for (var i = 0; i < ambient.select.options.length; i++) {
      final id = ambient.select.options[i];
      final low = id.toLowerCase();
      final rank = low.contains('noisecanceling')
          ? 0
          : low.contains('normal')
              ? 1
              : low.contains('transparency')
                  ? 2
                  : 3 + i;
      items.add((
        value: id,
        label: _ambientLabel(id, ambient.select.labelAt(i)),
        rank: rank,
      ));
    }
    items.sort((a, b) => a.rank.compareTo(b.rank));
    return [
      for (final e in items) (value: e.value, label: e.label),
    ];
  }

  String _ambientLabel(String id, String localized) {
    final low = id.toLowerCase();
    if (low.contains('noisecanceling')) return 'ANC';
    if (low.contains('transparency')) return 'Transparency';
    if (low.contains('normal')) return 'Normal';
    return localized;
  }
}

/// Spring-physics animated icon for ANC, Normal, and Transparency modes.
class _AnimatedAmbientIcon extends StatefulWidget {
  const _AnimatedAmbientIcon({
    required this.modeId,
    required this.selected,
    required this.color,
  });

  final String modeId;
  final bool selected;
  final Color color;

  @override
  State<_AnimatedAmbientIcon> createState() => _AnimatedAmbientIconState();
}

class _AnimatedAmbientIconState extends State<_AnimatedAmbientIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController.unbounded(
    vsync: this,
    value: widget.selected ? 1.0 : 0.0,
  );

  @override
  void didUpdateWidget(covariant _AnimatedAmbientIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected != oldWidget.selected) {
      _ctrl.animateWith(
        SpringSimulation(
          Springs.expressiveFastSpatial,
          _ctrl.value,
          widget.selected ? 1.0 : 0.0,
          widget.selected ? 3.0 : -1.0,
        ),
      );
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final low = widget.modeId.toLowerCase();
    final kind = low.contains('noisecanceling')
        ? _AmbientIconKind.anc
        : low.contains('transparency')
            ? _AmbientIconKind.transparency
            : _AmbientIconKind.normal;

    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final t = _ctrl.value;
        final overshoot = (t - t.clamp(0.0, 1.0));
        final scale = (1.0 + overshoot * 0.4 + t.clamp(0.0, 1.0) * 0.06)
            .clamp(0.85, 1.25);

        if (kind == _AmbientIconKind.normal) {
          return Transform.translate(
            offset: Offset(0, -t * 1.5),
            child: Transform.scale(
              scale: scale,
              child: Icon(Icons.person_rounded, size: 22, color: widget.color),
            ),
          );
        }

        // Keep the crisp Material ear icon and animate the surrounding arcs/waves
        // with spring physics (ANC: 4 arcs tighten & rotate; Transparency: waves bloom).
        return Transform.scale(
          scale: scale,
          child: SizedBox(
            width: 26,
            height: 24,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CustomPaint(
                  size: const Size(26, 24),
                  painter: _AmbientArcsPainter(
                    isAnc: kind == _AmbientIconKind.anc,
                    t: t,
                    color: widget.color,
                  ),
                ),
                Transform.translate(
                  offset: Offset(kind == _AmbientIconKind.transparency ? 2 : 0, 0),
                  child: Icon(
                    Icons.hearing_rounded,
                    size: kind == _AmbientIconKind.anc ? 14 : 18,
                    color: widget.color,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

enum _AmbientIconKind { anc, normal, transparency }

class _AmbientArcsPainter extends CustomPainter {
  const _AmbientArcsPainter({
    required this.isAnc,
    required this.t,
    required this.color,
  });

  final bool isAnc;
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final clamped = t.clamp(0.0, 1.25);

    if (isAnc) {
      // 4 curved shield arcs (top, right, bottom, left) tighten inward & twist on select.
      final r = 10.8 - clamped * 1.6;
      final rot = clamped * 0.35;
      final rect = Rect.fromCircle(center: Offset(cx, cy), radius: r);
      final paint = Paint()
        ..color = color.withValues(alpha: (0.65 + t.clamp(0.0, 1.0) * 0.35))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.9
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < 4; i++) {
        final start = rot + i * (math.pi / 2) - 0.42;
        canvas.drawArc(rect, start, 0.84, false, paint);
      }
    } else {
      // 2 soundwave arcs on the left of the ear ripple outward when Transparency activates.
      final origin = Offset(cx + 2, cy - 1);
      for (var ring = 0; ring < 2; ring++) {
        final r = 8.5 + ring * 3.4 + clamped * (1.2 + ring * 1.1);
        final alpha = ring == 0
            ? (0.55 + t.clamp(0.0, 1.0) * 0.45)
            : (0.2 + t.clamp(0.0, 1.0) * 0.8);
        canvas.drawArc(
          Rect.fromCircle(center: origin, radius: r),
          math.pi * 0.72,
          math.pi * 0.56,
          false,
          Paint()
            ..color = color.withValues(alpha: alpha.clamp(0.0, 1.0))
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.7
            ..strokeCap = StrokeCap.round,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _AmbientArcsPainter oldDelegate) =>
      oldDelegate.t != t ||
      oldDelegate.color != color ||
      oldDelegate.isAnc != isAnc;
}

/// Animated header icon (person + reactive soundwaves) for the Ambient Sound card.
class _AnimatedAmbientHeaderIcon extends StatefulWidget {
  const _AnimatedAmbientHeaderIcon({
    required this.mode,
    required this.color,
  });

  final String mode;
  final Color color;

  @override
  State<_AnimatedAmbientHeaderIcon> createState() =>
      _AnimatedAmbientHeaderIconState();
}

class _AnimatedAmbientHeaderIconState extends State<_AnimatedAmbientHeaderIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController.unbounded(
    vsync: this,
    value: _targetFor(widget.mode),
  );

  double _targetFor(String mode) {
    if (mode.contains('transparency')) return 1.0;
    if (mode.contains('noisecanceling')) return 0.0;
    return 0.5;
  }

  @override
  void didUpdateWidget(covariant _AnimatedAmbientHeaderIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.mode != oldWidget.mode) {
      final target = _targetFor(widget.mode);
      _ctrl.animateWith(
        SpringSimulation(
          Springs.expressiveFastSpatial,
          _ctrl.value,
          target,
          target > _ctrl.value ? 2.5 : -2.5,
        ),
      );
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final t = _ctrl.value;
        return SizedBox(
          width: 22,
          height: 22,
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              Transform.scale(
                scale: (1.0 + (t - 0.5).abs() * 0.08).clamp(0.9, 1.15),
                child: Icon(Icons.person_rounded, size: 18, color: widget.color),
              ),
              Positioned.fill(
                child: CustomPaint(
                  painter: _HeaderWavesPainter(t: t, color: widget.color),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _HeaderWavesPainter extends CustomPainter {
  const _HeaderWavesPainter({required this.t, required this.color});

  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final origin = Offset(size.width * 0.48, size.height * 0.36);
    for (var i = 0; i < 2; i++) {
      final r = 4.2 + i * 3.0 + t.clamp(0.0, 1.2) * (1.2 + i * 0.9);
      final alpha = (0.3 + t.clamp(0.0, 1.0) * 0.7 - i * 0.15).clamp(0.15, 1.0);
      canvas.drawArc(
        Rect.fromCircle(center: origin, radius: r),
        -math.pi * 0.42,
        math.pi * 0.52,
        false,
        Paint()
          ..color = color.withValues(alpha: alpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HeaderWavesPainter oldDelegate) =>
      oldDelegate.t != t || oldDelegate.color != color;
}

class _NestedAmbientDropdown extends StatelessWidget {
  const _NestedAmbientDropdown({
    required this.title,
    required this.select,
    required this.current,
    required this.onSelected,
  });

  final String title;
  final SelectOptions select;
  final String current;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return AppDropdownTrigger<String>(
      selected: current,
      onSelected: onSelected,
      items: [
        for (var i = 0; i < select.options.length; i++)
          (value: select.options[i], label: select.labelAt(i)),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Text(title, style: tt.titleSmall?.copyWith(color: cs.onSurface)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                select.labelFor(current),
                textAlign: TextAlign.end,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.unfold_more_rounded,
                size: 18, color: cs.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

