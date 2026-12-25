import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Icons;

import '../models/openscq30_models.dart';
import '../state/app_controller.dart';
import '../theme/ui_kit.dart';

class OverviewScreen extends StatelessWidget {
  const OverviewScreen({
    super.key,
    required this.controller,
    required this.onOpenDevices,
    required this.onOpenEqualizer,
  });

  final AppController controller;
  final VoidCallback onOpenDevices;
  final VoidCallback onOpenEqualizer;

  @override
  Widget build(BuildContext context) {
    final device = controller.activeDevice;
    if (device == null) {
      return _EmptyDeviceState(onOpenDevices: onOpenDevices);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 780;
        final heroCard = _HeroDeviceCard(
          device: device,
          isNativeBackend: controller.isNativeBackend,
          onSwitchDevice: onOpenDevices,
          onDisconnect: controller.disconnect,
        );
        final soundCard = _AmbientSoundCard(
          device: device,
          controller: controller,
        );
        final presetsCard = _QuickPresetsCard(
          device: device,
          controller: controller,
        );
        final eqShortcutCard = _EqSummaryCard.maybe(
          device: device,
          onOpenEqualizer: onOpenEqualizer,
        );

        if (isWide) {
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 5,
                  child: Column(
                    children: [
                      heroCard,
                      const SizedBox(height: 14),
                      presetsCard,
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  flex: 6,
                  child: Column(
                    children: [
                      soundCard,
                      if (eqShortcutCard != null) ...[
                        const SizedBox(height: 14),
                        eqShortcutCard,
                      ],
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            heroCard,
            const SizedBox(height: 14),
            soundCard,
            const SizedBox(height: 14),
            presetsCard,
            if (eqShortcutCard != null) ...[
              const SizedBox(height: 14),
              eqShortcutCard,
            ],
          ],
        );
      },
    );
  }
}

class _EmptyDeviceState extends StatelessWidget {
  const _EmptyDeviceState({required this.onOpenDevices});

  final VoidCallback onOpenDevices;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: AppCard(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: p.primaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.headphones_rounded,
                    size: 36,
                    color: p.onPrimaryContainer,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'No Soundcore Connected',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: p.onSurface,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Connect a paired Soundcore headset or launch a Demo device to explore ANC, EQ, and touch controls.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: p.onSurfaceVariant),
                ),
                const SizedBox(height: 20),
                AppButton(
                  label: 'Connect Device',
                  icon: Icons.bluetooth_searching_rounded,
                  onPressed: onOpenDevices,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HeroDeviceCard extends StatelessWidget {
  const _HeroDeviceCard({
    required this.device,
    required this.isNativeBackend,
    required this.onSwitchDevice,
    required this.onDisconnect,
  });

  final DeviceStateSnapshot device;
  final bool isNativeBackend;
  final VoidCallback onSwitchDevice;
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final batteries = _extractBatteries(device);

    return AppCard(
      accent: true,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: p.primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(
                  batteries.length > 1
                      ? Icons.earbuds_rounded
                      : Icons.headphones_rounded,
                  size: 30,
                  color: p.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      device.modelName,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                        color: p.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: device.isConnected
                                ? const Color(0xFF22C55E)
                                : p.error,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            '${device.isConnected ? 'Connected' : 'Disconnected'} • ${device.macAddress}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color:
                                  p.onPrimaryContainer.withValues(alpha: 0.78),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (batteries.isNotEmpty) ...[
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (final b in batteries) _BatteryRing(item: b),
              ],
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: 'Switch',
                  icon: Icons.swap_horiz_rounded,
                  primary: false,
                  onPressed: onSwitchDevice,
                ),
              ),
              const SizedBox(width: 10),
              AppButton(
                label: 'Disconnect',
                icon: Icons.link_off_rounded,
                primary: false,
                onPressed: onDisconnect,
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<_BatteryItem> _extractBatteries(DeviceStateSnapshot d) {
    final items = <_BatteryItem>[];
    final single = _parseBatteryPercent(d.setting('batteryLevel'));
    final left = _parseBatteryPercent(d.setting('batteryLevelLeft'));
    final right = _parseBatteryPercent(d.setting('batteryLevelRight'));
    final caseBat = _parseBatteryPercent(d.setting('caseBatteryLevel'));

    if (left != null) {
      items.add(_BatteryItem(
        label: 'Left',
        percent: left,
        charging: _isCharging(d.setting('isChargingLeft')),
      ));
    }
    if (right != null) {
      items.add(_BatteryItem(
        label: 'Right',
        percent: right,
        charging: _isCharging(d.setting('isChargingRight')),
      ));
    }
    if (caseBat != null) {
      items.add(_BatteryItem(label: 'Case', percent: caseBat, charging: false));
    }
    if (items.isEmpty && single != null) {
      items.add(_BatteryItem(
        label: 'Battery',
        percent: single,
        charging: _isCharging(d.setting('isCharging')),
      ));
    }
    return items;
  }

  double? _parseBatteryPercent(SettingModel? s) {
    if (s is! InformationSetting) return null;
    final match = RegExp(r'(\d+)').firstMatch(s.value) ??
        RegExp(r'(\d+)').firstMatch(s.translatedValue);
    if (match == null) return null;
    final raw = int.tryParse(match.group(1)!);
    if (raw == null) return null;
    // Some Soundcore models report 0..5 bars instead of 0..100%.
    if (raw <= 5 && !s.value.contains('%') && !s.translatedValue.contains('%')) {
      return (raw * 20).clamp(0, 100) / 100.0;
    }
    return raw.clamp(0, 100) / 100.0;
  }

  bool _isCharging(SettingModel? s) {
    if (s is InformationSetting) {
      final v = s.value.toLowerCase();
      return v == 'true' || v == '1' || v == 'charging';
    }
    return false;
  }
}

class _BatteryItem {
  const _BatteryItem({
    required this.label,
    required this.percent,
    required this.charging,
  });

  final String label;
  final double percent;
  final bool charging;
}

class _BatteryRing extends StatelessWidget {
  const _BatteryRing({required this.item});

  final _BatteryItem item;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final pct = (item.percent * 100).round();
    final ringColor = pct <= 20
        ? p.error
        : pct <= 45
            ? const Color(0xFFF59E0B)
            : p.primary;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 68,
          height: 68,
          child: CustomPaint(
            painter: _BatteryArcPainter(
              progress: item.percent,
              activeColor: ringColor,
              trackColor: p.onPrimaryContainer.withValues(alpha: 0.14),
            ),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (item.charging)
                    Icon(
                      Icons.bolt_rounded,
                      size: 14,
                      color: p.onPrimaryContainer,
                    ),
                  Text(
                    '$pct%',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: p.onPrimaryContainer,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          item.label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: p.onPrimaryContainer.withValues(alpha: 0.8),
          ),
        ),
      ],
    );
  }
}

class _BatteryArcPainter extends CustomPainter {
  const _BatteryArcPainter({
    required this.progress,
    required this.activeColor,
    required this.trackColor,
  });

  final double progress;
  final Color activeColor;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 6.5;
    final rect = Offset.zero & size;
    final inset = rect.deflate(stroke / 2);

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;

    final activePaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(inset, -math.pi / 2, math.pi * 2, false, trackPaint);
    canvas.drawArc(
      inset,
      -math.pi / 2,
      math.pi * 2 * progress.clamp(0.0, 1.0),
      false,
      activePaint,
    );
  }

  @override
  bool shouldRepaint(_BatteryArcPainter old) =>
      old.progress != progress || old.activeColor != activeColor;
}

class _AmbientSoundCard extends StatelessWidget {
  const _AmbientSoundCard({
    required this.device,
    required this.controller,
  });

  final DeviceStateSnapshot device;
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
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

    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.spatial_audio_off_rounded, size: 20, color: p.primary),
              const SizedBox(width: 8),
              Text(
                'Ambient Sound',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: p.onSurface,
                ),
              ),
            ],
          ),
          if (ambient is SelectSetting) ...[
            const SizedBox(height: 14),
            AppSegmentedSwitch<String>(
              value: ambient.value,
              segments: [
                for (var i = 0; i < ambient.select.options.length; i++)
                  (
                    value: ambient.select.options[i],
                    label: _shortAmbientLabel(
                      ambient.select.options[i],
                      ambient.select.localizedOptions[i],
                    ),
                    icon: _ambientIcon(ambient.select.options[i]),
                  ),
              ],
              onChanged: (v) => controller.updateSetting(
                'ambientSoundMode',
                encodeSettingValue('string', v),
              ),
            ),
          ],
          if (ancMode is SelectSetting) ...[
            const SizedBox(height: 14),
            Text(
              device.titleForSetting('noiseCancelingMode'),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: p.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < ancMode.select.options.length; i++)
                  AppChip(
                    label: ancMode.select.localizedOptions[i],
                    selected: ancMode.value == ancMode.select.options[i],
                    onPressed: () => controller.updateSetting(
                      'noiseCancelingMode',
                      encodeSettingValue('string', ancMode.select.options[i]),
                    ),
                  ),
              ],
            ),
          ],
          if (manualAnc is RangeSetting) ...[
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  device.titleForSetting(manualAncId),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.onSurface,
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: p.primaryContainer,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    'Level ${manualAnc.value} / ${manualAnc.max}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: p.onPrimaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            AppSlider(
              value: manualAnc.value.toDouble(),
              min: manualAnc.min.toDouble(),
              max: manualAnc.max.toDouble(),
              divisions:
                  ((manualAnc.max - manualAnc.min) ~/ manualAnc.step).clamp(1, 50),
              label: '${manualAnc.value}',
              onChanged: (v) => controller.updateSetting(
                manualAncId,
                encodeSettingValue('i32', v.round()),
              ),
            ),
          ],
          if (transparencyMode is SelectSetting) ...[
            const SizedBox(height: 14),
            Text(
              device.titleForSetting('transparencyMode'),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: p.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < transparencyMode.select.options.length; i++)
                  AppChip(
                    label: transparencyMode.select.localizedOptions[i],
                    selected:
                        transparencyMode.value == transparencyMode.select.options[i],
                    onPressed: () => controller.updateSetting(
                      'transparencyMode',
                      encodeSettingValue(
                          'string', transparencyMode.select.options[i]),
                    ),
                  ),
              ],
            ),
          ],
          if (wind is ToggleSetting) ...[
            const SizedBox(height: 14),
            AppRow(
              title: device.titleForSetting('windNoiseSuppression'),
              subtitle: 'Reduces wind buffeting outdoors',
              leading: Icon(Icons.air_rounded, size: 20, color: p.primary),
              trailing: AppSwitch(
                value: wind.value,
                onChanged: (v) => controller.updateSetting(
                  'windNoiseSuppression',
                  encodeSettingValue('bool', v),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _shortAmbientLabel(String id, String localized) {
    final low = id.toLowerCase();
    if (low.contains('noisecanceling')) return 'ANC';
    if (low.contains('transparency')) return 'Aware';
    if (low.contains('normal')) return 'Normal';
    return localized;
  }

  IconData _ambientIcon(String id) {
    final low = id.toLowerCase();
    if (low.contains('noisecanceling')) return Icons.noise_control_off_rounded;
    if (low.contains('transparency')) return Icons.hearing_rounded;
    return Icons.blur_off_rounded;
  }
}

class _QuickPresetsCard extends StatelessWidget {
  const _QuickPresetsCard({
    required this.device,
    required this.controller,
  });

  final DeviceStateSnapshot device;
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.bolt_rounded, size: 20, color: p.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Quick Presets',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: p.onSurface,
                  ),
                ),
              ),
              AppButton(
                label: 'Save',
                icon: Icons.add_rounded,
                primary: false,
                onPressed: () => _showSavePresetSheet(context),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (device.quickPresets.isEmpty)
            Text(
              'Save your current ANC + EQ setup as a one-tap scene.',
              style: TextStyle(fontSize: 13, color: p.onSurfaceVariant),
            )
          else
            Column(
              children: [
                for (var i = 0; i < device.quickPresets.length; i++) ...[
                  _QuickPresetTile(
                    preset: device.quickPresets[i],
                    onActivate: () => controller
                        .activateQuickPreset(device.quickPresets[i].name),
                    onEdit: () => _showEditPresetSheet(
                      context,
                      device.quickPresets[i].name,
                    ),
                    onDelete: () =>
                        controller.deleteQuickPreset(device.quickPresets[i].name),
                  ),
                  if (i < device.quickPresets.length - 1)
                    const SizedBox(height: 8),
                ],
              ],
            ),
        ],
      ),
    );
  }

  void _showEditPresetSheet(BuildContext context, String presetName) {
    showAppSheet<void>(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final p = AppPalette.of(context);
          final d = controller.activeDevice;
          final preset = d?.quickPresets
              .where((q) => q.name == presetName)
              .firstOrNull;
          if (d == null || preset == null) {
            return const SizedBox.shrink();
          }
          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Edit "$presetName"',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: p.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Choose which settings apply when this preset is activated.',
                  style: TextStyle(fontSize: 13, color: p.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
                AppGroupedColumn(
                  children: [
                    for (final field in preset.fields)
                      AppRow(
                        title: d.titleForSetting(field.settingId),
                        subtitle: '${field.value['value']}',
                        trailing: AppSwitch(
                          value: field.isEnabled,
                          onChanged: (next) => controller.toggleQuickPresetField(
                            name: presetName,
                            settingId: field.settingId,
                            isEnabled: next,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    AppButton(
                      label: 'Done',
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showSavePresetSheet(BuildContext context) {
    final textController = TextEditingController();
    showAppSheet<void>(
      context: context,
      builder: (ctx) {
        final p = AppPalette.of(ctx);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Save Quick Preset',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: p.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Captures your current sound mode and equalizer settings.',
              style: TextStyle(fontSize: 13, color: p.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: p.surfaceContainer,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.outlineVariant),
              ),
              child: EditableText(
                controller: textController,
                focusNode: FocusNode(),
                autofocus: true,
                style: TextStyle(fontSize: 15, color: p.onSurface),
                cursorColor: p.primary,
                backgroundCursorColor: p.primaryContainer,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                AppButton(
                  label: 'Cancel',
                  primary: false,
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
                const SizedBox(width: 10),
                AppButton(
                  label: 'Save Preset',
                  onPressed: () {
                    final name = textController.text.trim();
                    if (name.isNotEmpty) {
                      controller.saveQuickPreset(name);
                    }
                    Navigator.of(ctx).pop();
                  },
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _QuickPresetTile extends StatelessWidget {
  const _QuickPresetTile({
    required this.preset,
    required this.onActivate,
    required this.onEdit,
    required this.onDelete,
  });

  final QuickPresetModel preset;
  final VoidCallback onActivate;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final activeCount = preset.fields.where((f) => f.isEnabled).length;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: p.surfaceHigh,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onActivate,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    preset.name,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: p.onSurface,
                    ),
                  ),
                  Text(
                    '$activeCount of ${preset.fields.length} settings active • Tap to apply',
                    style: TextStyle(fontSize: 11, color: p.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          GestureDetector(
            onTap: onEdit,
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Icon(Icons.tune_rounded, size: 19, color: p.primary),
            ),
          ),
          GestureDetector(
            onTap: onDelete,
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Icon(Icons.delete_outline_rounded,
                  size: 19, color: p.error),
            ),
          ),
        ],
      ),
    );
  }
}

class _EqSummaryCard extends StatelessWidget {
  const _EqSummaryCard._({
    required this.presetName,
    required this.bands,
    required this.onOpenEqualizer,
  });

  final String presetName;
  final List<int> bands;
  final VoidCallback onOpenEqualizer;

  static Widget? maybe({
    required DeviceStateSnapshot device,
    required VoidCallback onOpenEqualizer,
  }) {
    final eq = device.setting('volumeAdjustments');
    if (eq is! EqualizerSetting) return null;
    final preset = device.setting('presetEqualizerProfile');
    final label = preset is PresetEqSelectSetting && preset.value != null
        ? preset.select.labelFor(preset.value!)
        : 'Custom Curve';
    return _EqSummaryCard._(
      presetName: label,
      bands: eq.values,
      onOpenEqualizer: onOpenEqualizer,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return AppCard(
      onTap: onOpenEqualizer,
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: p.secondaryContainer,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              Icons.equalizer_rounded,
              color: p.onSecondaryContainer,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Equalizer',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: p.onSurface,
                  ),
                ),
                Text(
                  '$presetName • ${bands.length}-band curve',
                  style: TextStyle(fontSize: 12, color: p.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: p.onSurfaceVariant),
        ],
      ),
    );
  }
}
