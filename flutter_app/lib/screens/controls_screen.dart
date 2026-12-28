import 'package:m3e_core/m3e_core.dart';
import 'package:material_ui/material_ui.dart';

import '../models/openscq30_models.dart';
import '../state/app_controller.dart';
import '../theme/ui_kit.dart';

/// Touch & button gesture configuration view (Left/Right M3E toggle group +
/// dot-coded gesture dropdown cards).
class ButtonControlsView extends StatefulWidget {
  const ButtonControlsView({super.key, required this.controller});

  final AppController controller;

  @override
  State<ButtonControlsView> createState() => _ButtonControlsViewState();
}

class _ButtonControlsViewState extends State<ButtonControlsView> {
  bool _rightSelected = false;

  @override
  Widget build(BuildContext context) {
    final device = widget.controller.activeDevice;
    if (device == null) return const SizedBox.shrink();

    final buttonSettings = device.categories['buttonConfiguration'] ?? const {};
    if (buttonSettings.isEmpty) return const SizedBox.shrink();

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

    final hasBoth = leftGestures.isNotEmpty && rightGestures.isNotEmpty;
    final activeEntries = hasBoth
        ? (_rightSelected ? rightGestures : leftGestures)
        : (leftGestures.isNotEmpty ? leftGestures : rightGestures);

    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: SizedBox(
            width: 140,
            height: 140,
            child: Stack(
              alignment: Alignment.center,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 240),
                  switchInCurve: Curves.easeOutBack,
                  child: M3EShape(
                    _rightSelected
                        ? Shapes.l4LeafClover
                        : Shapes.square,
                    key: ValueKey(_rightSelected),
                    width: 140,
                    height: 140,
                    color: cs.primaryContainer.withValues(alpha: 0.45),
                  ),
                ),
                DeviceImage(modelCode: device.model, size: 112),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (hasBoth) ...[
          Center(
            child: AppSegmentedSwitch<bool>(
              value: _rightSelected,
              segments: const [
                (value: false, label: 'Left', icon: null),
                (value: true, label: 'Right', icon: null),
              ],
              onChanged: (v) => setState(() => _rightSelected = v),
            ),
          ),
          const SizedBox(height: 14),
        ],
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          layoutBuilder: (currentChild, previousChildren) => Stack(
            alignment: Alignment.topCenter,
            children: [
              ...previousChildren,
              ?currentChild,
            ],
          ),
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: Offset(_rightSelected ? 0.05 : -0.05, 0),
                end: Offset.zero,
              ).animate(anim),
              child: child,
            ),
          ),
          child: AppDisabledOverlay(
            key: ValueKey(_rightSelected),
            enabled: device.isConnected,
            child: AppGroupedColumn(
              children: [
                for (final e in activeEntries)
                  _GestureRow(
                    settingId: e.key,
                    setting: e.value,
                    device: device,
                    controller: widget.controller,
                  ),
              ],
            ),
          ),
        ),
        if (sharedGestures.isNotEmpty) ...[
          const SizedBox(height: 14),
          _CategorySettingsList(
            device: device,
            controller: widget.controller,
            settings: Map.fromEntries(sharedGestures),
          ),
        ],
      ],
    );
  }
}

/// Remaining device categories & settings in M3E segmented groups.
class MoreSettingsView extends StatelessWidget {
  const MoreSettingsView({super.key, required this.controller});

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
    'spatialAudio',
    'spatialAudioMode',
    'spatialAudioMusicMode',
  };

  static List<MapEntry<String, Map<String, SettingModel>>> remainingCategoriesOf(
    DeviceStateSnapshot device,
  ) {
    final result = <MapEntry<String, Map<String, SettingModel>>>[];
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
        result.add(MapEntry(cat.key, filtered));
      }
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final device = controller.activeDevice;
    if (device == null) return const SizedBox.shrink();
    final categories = remainingCategoriesOf(device);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final cat in categories) ...[
          AppSectionHeader(
            title: device.titleForCategory(cat.key).toUpperCase(),
          ),
          _CategorySettingsList(
            device: device,
            controller: controller,
            settings: cat.value,
          ),
        ],
      ],
    );
  }
}

class _CategorySettingsList extends StatelessWidget {
  const _CategorySettingsList({
    required this.device,
    required this.controller,
    required this.settings,
  });

  final DeviceStateSnapshot device;
  final AppController controller;
  final Map<String, SettingModel> settings;

  @override
  Widget build(BuildContext context) {
    final toggles = <MapEntry<String, ToggleSetting>>[];
    final infos = <MapEntry<String, InformationSetting>>[];
    final others = <MapEntry<String, SettingModel>>[];

    for (final e in settings.entries) {
      final v = e.value;
      if (v is ToggleSetting) {
        toggles.add(MapEntry(e.key, v));
      } else if (v is InformationSetting) {
        infos.add(MapEntry(e.key, v));
      } else {
        others.add(e);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (toggles.isNotEmpty)
          AppGroupedColumn(
            children: [
              for (final e in toggles)
                AppDisabledOverlay(
                  enabled: device.isSettingAvailable(e.key),
                  child: AppRow(
                    leading: AppIconBadge(icon: iconForSettingId(e.key)),
                    title: device.titleForSetting(e.key),
                    onTap: () => controller.updateSetting(
                      e.key,
                      encodeSettingValue('bool', !e.value.value),
                    ),
                    trailing: AppSwitch(
                      value: e.value.value,
                      onChanged: (v) => controller.updateSetting(
                        e.key,
                        encodeSettingValue('bool', v),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        if (others.isNotEmpty) ...[
          if (toggles.isNotEmpty) const SizedBox(height: 10),
          AppGroupedColumn(
            children: [
              for (final e in others)
                AppDisabledOverlay(
                  enabled: device.isSettingAvailable(e.key),
                  child: _buildSettingRow(context, device, e.key, e.value),
                ),
            ],
          ),
        ],
        if (infos.isNotEmpty) ...[
          if (toggles.isNotEmpty || others.isNotEmpty)
            const SizedBox(height: 10),
          _InfoSpecsGrid(device: device, entries: infos),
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
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final title = device.titleForSetting(settingId);

    return switch (setting) {
      RangeSetting(:final min, :final max, :final step, :final value) =>
        AppDraftValue(
          value: value.toDouble(),
          onCommit: (v) => controller.updateSetting(
            settingId,
            encodeSettingValue('i32', v.round()),
          ),
          builder: (context, currentVal, onChanged, onChangeEnd) => Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(title,
                        style: tt.titleSmall?.copyWith(color: cs.onSurface)),
                    Text(
                      '${currentVal.round()}',
                      style: tt.labelLarge?.copyWith(
                        color: cs.primary,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                AppSlider(
                  value: currentVal,
                  min: min.toDouble(),
                  max: max.toDouble(),
                  divisions:
                      ((max - min) ~/ (step == 0 ? 1 : step)).clamp(1, 100),
                  onChanged: onChanged,
                  onChangeEnd: onChangeEnd,
                ),
              ],
            ),
          ),
        ),
      SelectSetting(:final select, :final value)
          when select.options.length >= 2 && select.options.length <= 3 =>
        Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: tt.titleSmall?.copyWith(color: cs.onSurface),
              ),
              const SizedBox(height: 10),
              AppSegmentedSwitch<String>(
                value: value,
                segments: [
                  for (var i = 0; i < select.options.length; i++)
                    (
                      value: select.options[i],
                      label: select.labelAt(i),
                      icon: null,
                    ),
                ],
                onChanged: (next) => controller.updateSetting(
                  settingId,
                  encodeSettingValue('string', next),
                ),
              ),
            ],
          ),
        ),
      SelectSetting(:final select, :final value) => AppDropdownTrigger<String>(
          selected: value,
          onSelected: (next) => controller.updateSetting(
            settingId,
            encodeSettingValue('string', next),
          ),
          items: [
            for (var i = 0; i < select.options.length; i++)
              (value: select.options[i], label: select.labelAt(i)),
          ],
          child: AppRow(
            title: title,
            leading: AppIconBadge(icon: iconForSettingId(settingId)),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  select.labelFor(value),
                  style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(width: 4),
                Icon(Icons.unfold_more_rounded,
                    size: 18, color: cs.onSurfaceVariant),
              ],
            ),
          ),
        ),
      OptionalSelectSetting(:final select, :final value) =>
        AppDropdownTrigger<String>(
          selected: value ?? '',
          onSelected: (next) => controller.updateSetting(
            settingId,
            encodeSettingValue('optionalString', next.isEmpty ? null : next),
          ),
          items: [
            const (value: '', label: 'None'),
            for (var i = 0; i < select.options.length; i++)
              (value: select.options[i], label: select.labelAt(i)),
          ],
          child: AppRow(
            title: title,
            leading: AppIconBadge(icon: iconForSettingId(settingId)),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  value != null ? select.labelFor(value) : 'None',
                  style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(width: 4),
                Icon(Icons.unfold_more_rounded,
                    size: 18, color: cs.onSurfaceVariant),
              ],
            ),
          ),
        ),
      HueColorSetting(:final hue) => AppDraftValue(
          value: hue.clamp(0, 360),
          onCommit: (v) => controller.updateSetting(
            settingId,
            encodeSettingValue('f32', v),
          ),
          builder: (context, currentHue, onChanged, onChangeEnd) => Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(title,
                        style: tt.titleSmall?.copyWith(color: cs.onSurface)),
                    Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: HSVColor.fromAHSV(
                                1, currentHue % 360, 0.85, 0.95)
                            .toColor(),
                        border: Border.all(color: cs.outlineVariant),
                      ),
                    ),
                  ],
                ),
                AppSlider(
                  value: currentHue.clamp(0, 360),
                  min: 0,
                  max: 360,
                  onChanged: onChanged,
                  onChangeEnd: onChangeEnd,
                ),
              ],
            ),
          ),
        ),
      TimeOfDaySetting(:final minutesAfterMidnight) => AppRow(
          title: title,
          leading: const AppIconBadge(icon: Icons.schedule_rounded),
          trailing: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '${(minutesAfterMidnight ~/ 60).toString().padLeft(2, '0')}:${(minutesAfterMidnight % 60).toString().padLeft(2, '0')}',
              style: tt.labelLarge?.copyWith(
                color: cs.primary,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          onTap: () async {
            final picked = await showTimePicker(
              context: context,
              initialTime: TimeOfDay(
                hour: (minutesAfterMidnight ~/ 60).clamp(0, 23),
                minute: (minutesAfterMidnight % 60).clamp(0, 59),
              ),
            );
            if (picked != null) {
              controller.updateSetting(
                settingId,
                encodeSettingValue('i32', picked.hour * 60 + picked.minute),
              );
            }
          },
        ),
      ImportStringSetting(:final confirmationMessage) => AppRow(
          title: title,
          subtitle: confirmationMessage ?? 'Paste string value',
          leading: const AppIconBadge(icon: Icons.upload_file_rounded),
          trailing: Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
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
      MultiSelectSetting(:final select, :final values, :final allowRemove) =>
        Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: tt.titleSmall?.copyWith(color: cs.onSurface),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < select.options.length; i++)
                    AppChip(
                      label: select.labelAt(i),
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
                      onDeleted: allowRemove
                          ? () => controller.updateSetting(
                                settingId,
                                encodeSettingValue(
                                  'multiSelectWithRemoveCommand',
                                  {
                                    'type': 'remove',
                                    'name': select.options[i],
                                  },
                                ),
                              )
                          : null,
                    ),
                ],
              ),
            ],
          ),
        ),
      _ => AppRow(title: title, subtitle: 'Managed in dedicated view'),
    };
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
        final cs = Theme.of(ctx).colorScheme;
        final tt = Theme.of(ctx).textTheme;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title,
                style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            if (hint != null) ...[
              const SizedBox(height: 4),
              Text(hint,
                  style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            ],
            const SizedBox(height: 12),
            AppTextField(
              controller: textController,
              hintText: 'Paste value...',
              maxLines: 3,
              autofocus: true,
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
    ).whenComplete(textController.dispose);
  }
}

class _InfoSpecsGrid extends StatelessWidget {
  const _InfoSpecsGrid({required this.device, required this.entries});

  final DeviceStateSnapshot device;
  final List<MapEntry<String, InformationSetting>> entries;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Wrap(
        spacing: 16,
        runSpacing: 12,
        children: [
          for (final e in entries)
            SizedBox(
              width: 148,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    device.titleForSetting(e.key),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    e.value.translatedValue,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tt.titleSmall?.copyWith(
                      color: cs.onSurface,
                      fontWeight: FontWeight.w600,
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

class _GestureRow extends StatelessWidget {
  const _GestureRow({
    required this.settingId,
    required this.setting,
    required this.device,
    required this.controller,
  });

  final String settingId;
  final SettingModel setting;
  final DeviceStateSnapshot device;
  final AppController controller;

  Widget _gestureDots(Color color) {
    final k = settingId.toLowerCase();
    if (k.contains('long') || k.contains('hold')) {
      return Container(
        width: 22,
        height: 6,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(99),
        ),
      );
    }
    final count = k.contains('triple')
        ? 3
        : k.contains('double')
            ? 2
            : 1;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < count; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
        ],
      ],
    );
  }

  String _cleanGestureTitle(String raw) => raw
      .replaceFirst(RegExp(r'^(Left|Right)\s+', caseSensitive: false), '')
      .trim();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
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

    return AppDropdownTrigger<String>(
      selected: current ?? '',
      onSelected: (next) => controller.updateSetting(
        settingId,
        encodeSettingValue(
          setting is OptionalSelectSetting ? 'optionalString' : 'string',
          next.isEmpty ? null : next,
        ),
      ),
      items: [
        if (setting is OptionalSelectSetting) const (value: '', label: 'None'),
        for (var i = 0; i < select.options.length; i++)
          (value: select.options[i], label: select.labelAt(i)),
      ],
      child: AppRow(
        leading: M3EContainer(
          Shapes.square,
          width: 38,
          height: 38,
          color: cs.secondaryContainer,
          child: _gestureDots(cs.onSecondaryContainer),
        ),
        title: _cleanGestureTitle(label),
        subtitle: current != null ? select.labelFor(current) : 'Disabled',
        trailing:
            Icon(Icons.unfold_more_rounded, size: 18, color: cs.onSurfaceVariant),
      ),
    );
  }
}
