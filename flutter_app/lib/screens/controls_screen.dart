import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Icons;

import '../models/openscq30_models.dart';
import '../state/app_controller.dart';
import '../theme/ui_kit.dart';

/// Displays visual Left/Right touch gesture mapping, grouped smart features,
/// device info, and a clean fallback for any device-specific setting so all
/// 40+ Soundcore models work seamlessly.
class ControlsScreen extends StatelessWidget {
  const ControlsScreen({super.key, required this.controller});

  final AppController controller;

  static const _handledElsewhere = <String>{
    'batteryLevel',
    'batteryLevelLeft',
    'batteryLevelRight',
    'caseBatteryLevel',
    'isCharging',
    'isChargingLeft',
    'isChargingRight',
    'ambientSoundMode',
    'noiseCancelingMode',
    'manualNoiseCanceling',
    'customNoiseCanceling',
    'transparencyMode',
    'windNoiseSuppression',
    'presetEqualizerProfile',
    'customEqualizerProfile',
    'volumeAdjustments',
  };

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final device = controller.activeDevice;
    if (device == null) {
      return Center(
        child: Text(
          'Connect a device to customize controls and features.',
          style: TextStyle(color: p.onSurfaceVariant),
        ),
      );
    }

    final buttonSettings = device.categories['buttonConfiguration'] ?? const {};
    final leftGestures = <MapEntry<String, SettingModel>>[];
    final rightGestures = <MapEntry<String, SettingModel>>[];
    final sharedGestures = <MapEntry<String, SettingModel>>[];
    for (final e in buttonSettings.entries) {
      if (e.key.startsWith('left')) {
        leftGestures.add(e);
      } else if (e.key.startsWith('right')) {
        rightGestures.add(e);
      } else {
        sharedGestures.add(e);
      }
    }

    final remainingCategories = <MapEntry<String, Map<String, SettingModel>>>[];
    for (final cat in device.categories.entries) {
      if (cat.key == 'buttonConfiguration' ||
          cat.key == 'equalizer' ||
          cat.key == 'equalizerImportExport') {
        continue;
      }
      final filtered = <String, SettingModel>{};
      for (final s in cat.value.entries) {
        if (!_handledElsewhere.contains(s.key)) {
          filtered[s.key] = s.value;
        }
      }
      if (filtered.isNotEmpty) {
        remainingCategories.add(MapEntry(cat.key, filtered));
      }
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        if (buttonSettings.isNotEmpty) ...[
          const AppSectionHeader(
            title: 'Touch & Button Gestures',
            subtitle: 'Tap any gesture to reassign its action',
          ),
          if (leftGestures.isNotEmpty || rightGestures.isNotEmpty)
            LayoutBuilder(
              builder: (context, c) {
                final sideBySide = c.maxWidth >= 600;
                final leftCard = _EarbudGestureCard(
                  title: 'Left Earbud',
                  badge: 'L',
                  entries: leftGestures,
                  device: device,
                  controller: controller,
                );
                final rightCard = _EarbudGestureCard(
                  title: 'Right Earbud',
                  badge: 'R',
                  entries: rightGestures,
                  device: device,
                  controller: controller,
                );
                if (sideBySide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (leftGestures.isNotEmpty) Expanded(child: leftCard),
                      if (leftGestures.isNotEmpty && rightGestures.isNotEmpty)
                        const SizedBox(width: 12),
                      if (rightGestures.isNotEmpty) Expanded(child: rightCard),
                    ],
                  );
                }
                return Column(
                  children: [
                    if (leftGestures.isNotEmpty) leftCard,
                    if (leftGestures.isNotEmpty && rightGestures.isNotEmpty)
                      const SizedBox(height: 10),
                    if (rightGestures.isNotEmpty) rightCard,
                  ],
                );
              },
            ),
          if (sharedGestures.isNotEmpty) ...[
            const SizedBox(height: 10),
            AppGroupedColumn(
              children: [
                for (final e in sharedGestures)
                  _buildSettingRow(context, device, e.key, e.value),
              ],
            ),
          ],
        ],
        for (final cat in remainingCategories) ...[
          AppSectionHeader(title: device.titleForCategory(cat.key)),
          AppGroupedColumn(
            children: [
              for (final s in cat.value.entries)
                _buildSettingRow(context, device, s.key, s.value),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildSettingRow(
    BuildContext context,
    DeviceStateSnapshot device,
    String settingId,
    SettingModel setting,
  ) {
    final p = AppPalette.of(context);
    final title = device.titleForSetting(settingId);

    return switch (setting) {
      ToggleSetting(:final value) => AppRow(
          title: title,
          trailing: AppSwitch(
            value: value,
            onChanged: (v) => controller.updateSetting(
              settingId,
              encodeSettingValue('bool', v),
            ),
          ),
        ),
      RangeSetting(:final min, :final max, :final step, :final value) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: p.onSurface,
                  ),
                ),
                Text(
                  '$value',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: p.primary,
                  ),
                ),
              ],
            ),
            AppSlider(
              value: value.toDouble(),
              min: min.toDouble(),
              max: max.toDouble(),
              divisions: ((max - min) ~/ (step == 0 ? 1 : step)).clamp(1, 100),
              onChanged: (v) => controller.updateSetting(
                settingId,
                encodeSettingValue('i32', v.round()),
              ),
            ),
          ],
        ),
      SelectSetting(:final select, :final value) => AppRow(
          title: title,
          subtitle: select.labelFor(value),
          trailing: Icon(Icons.chevron_right_rounded, color: p.onSurfaceVariant),
          onTap: () => _openOptionSheet(
            context: context,
            title: title,
            select: select,
            selected: value,
            optional: false,
            onSelected: (next) => controller.updateSetting(
              settingId,
              encodeSettingValue('string', next),
            ),
          ),
        ),
      OptionalSelectSetting(:final select, :final value) => AppRow(
          title: title,
          subtitle: value != null ? select.labelFor(value) : 'None',
          trailing: Icon(Icons.chevron_right_rounded, color: p.onSurfaceVariant),
          onTap: () => _openOptionSheet(
            context: context,
            title: title,
            select: select,
            selected: value,
            optional: true,
            onSelected: (next) => controller.updateSetting(
              settingId,
              encodeSettingValue('optionalString', next),
            ),
          ),
        ),
      HueColorSetting(:final hue) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: p.onSurface,
                  ),
                ),
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: HSVColor.fromAHSV(1, hue % 360, 0.85, 0.95).toColor(),
                    border: Border.all(color: p.outlineVariant),
                  ),
                ),
              ],
            ),
            AppSlider(
              value: hue.clamp(0, 360),
              min: 0,
              max: 360,
              onChanged: (v) => controller.updateSetting(
                settingId,
                encodeSettingValue('f32', v),
              ),
            ),
          ],
        ),
      TimeOfDaySetting(:final minutesAfterMidnight) => AppRow(
          title: title,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${(minutesAfterMidnight ~/ 60).toString().padLeft(2, '0')}:${(minutesAfterMidnight % 60).toString().padLeft(2, '0')}',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: p.primary,
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.schedule_rounded, size: 17, color: p.onSurfaceVariant),
            ],
          ),
          onTap: () => _openTimePickerSheet(
            context: context,
            title: title,
            initialMinutes: minutesAfterMidnight,
            onPicked: (mins) => controller.updateSetting(
              settingId,
              encodeSettingValue('i32', mins),
            ),
          ),
        ),
      ImportStringSetting(:final confirmationMessage) => AppRow(
          title: title,
          subtitle: confirmationMessage ?? 'Paste string value',
          trailing: Icon(Icons.upload_rounded, size: 18, color: p.primary),
          onTap: () => _openImportStringSheet(
            context: context,
            title: title,
            hint: confirmationMessage,
            onSubmit: (val) => controller.updateSetting(
              settingId,
              encodeSettingValue('string', val),
            ),
          ),
        ),
      ActionSetting() => AppRow(
          title: title,
          trailing: AppButton(
            label: 'Run',
            primary: false,
            onPressed: () => controller.updateSetting(
              settingId,
              encodeSettingValue('bool', true),
            ),
          ),
        ),
      InformationSetting(:final translatedValue) => AppRow(
          title: title,
          trailing: Text(
            translatedValue,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: p.onSurfaceVariant,
            ),
          ),
        ),
      MultiSelectSetting(:final select, :final values) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: p.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < select.options.length; i++)
                  AppChip(
                    label: select.localizedOptions[i],
                    selected: values.contains(select.options[i]),
                    onPressed: () {
                      final next = List<String>.from(values);
                      final opt = select.options[i];
                      if (next.contains(opt)) {
                        next.remove(opt);
                      } else {
                        next.add(opt);
                      }
                      controller.updateSetting(
                        settingId,
                        encodeSettingValue('stringVec', next),
                      );
                    },
                  ),
              ],
            ),
          ],
        ),
      _ => AppRow(
          title: title,
          subtitle: 'Managed in dedicated view',
        ),
    };
  }

  void _openOptionSheet({
    required BuildContext context,
    required String title,
    required SelectOptions select,
    required String? selected,
    required bool optional,
    required ValueChanged<String?> onSelected,
  }) {
    showAppSheet<void>(
      context: context,
      builder: (ctx) {
        final p = AppPalette.of(ctx);
        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: p.onSurface,
                ),
              ),
              const SizedBox(height: 12),
              AppGroupedColumn(
                children: [
                  if (optional)
                    AppRow(
                      title: 'None',
                      trailing: selected == null
                          ? Icon(Icons.check_rounded, color: p.primary)
                          : null,
                      onTap: () {
                        onSelected(null);
                        Navigator.of(ctx).pop();
                      },
                    ),
                  for (var i = 0; i < select.options.length; i++)
                    AppRow(
                      title: select.localizedOptions[i],
                      trailing: selected == select.options[i]
                          ? Icon(Icons.check_rounded, color: p.primary)
                          : null,
                      onTap: () {
                        onSelected(select.options[i]);
                        Navigator.of(ctx).pop();
                      },
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  void _openTimePickerSheet({
    required BuildContext context,
    required String title,
    required int initialMinutes,
    required ValueChanged<int> onPicked,
  }) {
    var hour = (initialMinutes ~/ 60).clamp(0, 23);
    var minute = (initialMinutes % 60).clamp(0, 59);
    showAppSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          final p = AppPalette.of(context);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: p.onSurface,
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: Text(
                  '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}',
                  style: TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    color: p.primary,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Hour ($hour)',
                style: TextStyle(fontSize: 12, color: p.onSurfaceVariant),
              ),
              AppSlider(
                value: hour.toDouble(),
                min: 0,
                max: 23,
                divisions: 23,
                onChanged: (v) => setModalState(() => hour = v.round()),
              ),
              Text(
                'Minute ($minute)',
                style: TextStyle(fontSize: 12, color: p.onSurfaceVariant),
              ),
              AppSlider(
                value: minute.toDouble(),
                min: 0,
                max: 59,
                divisions: 59,
                onChanged: (v) => setModalState(() => minute = v.round()),
              ),
              const SizedBox(height: 12),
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
                    label: 'Set Time',
                    onPressed: () {
                      onPicked(hour * 60 + minute);
                      Navigator.of(ctx).pop();
                    },
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  void _openImportStringSheet({
    required BuildContext context,
    required String title,
    required String? hint,
    required ValueChanged<String> onSubmit,
  }) {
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
              title,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: p.onSurface,
              ),
            ),
            if (hint != null) ...[
              const SizedBox(height: 4),
              Text(hint,
                  style: TextStyle(fontSize: 13, color: p.onSurfaceVariant)),
            ],
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: p.surfaceContainer,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.outlineVariant),
              ),
              child: EditableText(
                controller: textController,
                focusNode: FocusNode(),
                maxLines: 3,
                autofocus: true,
                style: TextStyle(fontSize: 13, color: p.onSurface),
                cursorColor: p.primary,
                backgroundCursorColor: p.primaryContainer,
              ),
            ),
            const SizedBox(height: 14),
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
                  label: 'Apply',
                  onPressed: () {
                    final v = textController.text.trim();
                    if (v.isNotEmpty) onSubmit(v);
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

class _EarbudGestureCard extends StatelessWidget {
  const _EarbudGestureCard({
    required this.title,
    required this.badge,
    required this.entries,
    required this.device,
    required this.controller,
  });

  final String title;
  final String badge;
  final List<MapEntry<String, SettingModel>> entries;
  final DeviceStateSnapshot device;
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: p.primaryContainer,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  badge,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: p.onPrimaryContainer,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: p.onSurface,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < entries.length; i++) ...[
            _GestureTile(
              settingId: entries[i].key,
              setting: entries[i].value,
              device: device,
              controller: controller,
            ),
            if (i < entries.length - 1) const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}

class _GestureTile extends StatelessWidget {
  const _GestureTile({
    required this.settingId,
    required this.setting,
    required this.device,
    required this.controller,
  });

  final String settingId;
  final SettingModel setting;
  final DeviceStateSnapshot device;
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final label = device.titleForSetting(settingId);
    if (setting is! SelectSetting && setting is! OptionalSelectSetting) {
      return AppRow(title: label);
    }

    final select = setting is SelectSetting
        ? (setting as SelectSetting).select
        : (setting as OptionalSelectSetting).select;
    final current = setting is SelectSetting
        ? (setting as SelectSetting).value
        : (setting as OptionalSelectSetting).value;

    return GestureDetector(
      onTap: () {
        showAppSheet<void>(
          context: context,
          builder: (ctx) => SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: p.onSurface,
                  ),
                ),
                const SizedBox(height: 12),
                AppGroupedColumn(
                  children: [
                    for (var i = 0; i < select.options.length; i++)
                      AppRow(
                        title: select.localizedOptions[i],
                        trailing: current == select.options[i]
                            ? Icon(Icons.check_rounded, color: p.primary)
                            : null,
                        onTap: () {
                          controller.updateSetting(
                            settingId,
                            encodeSettingValue(
                              setting is OptionalSelectSetting
                                  ? 'optionalString'
                                  : 'string',
                              select.options[i],
                            ),
                          );
                          Navigator.of(ctx).pop();
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: p.surfaceHigh,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: p.onSurfaceVariant,
                ),
              ),
            ),
            Text(
              current != null ? select.labelFor(current) : 'Disabled',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: p.primary,
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.unfold_more_rounded, size: 16, color: p.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}
