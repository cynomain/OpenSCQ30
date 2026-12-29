import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3e_core/m3e_core.dart';

import '../models/openscq30_models.dart';
import '../state/app_controller.dart';
import '../theme/ui_kit.dart';
import 'controls_screen.dart';
import 'devices_screen.dart' show PairedDevicesList, showAddDeviceSheet;
import 'ambient_sound_card.dart';
import 'equalizer_screen.dart' show EqualizerScreen;
import 'quick_presets_section.dart';

enum _DeviceSection { soundEffects, controls, quickPresets, moreSettings }

class OverviewScreen extends StatefulWidget {
  const OverviewScreen({
    super.key,
    required this.controller,
  });

  final AppController controller;

  @override
  State<OverviewScreen> createState() => _OverviewScreenState();
}

class _OverviewScreenState extends State<OverviewScreen> {
  _DeviceSection _selectedSection = _DeviceSection.soundEffects;

  void _pushSubPage(
    BuildContext context,
    String title,
    WidgetBuilder bodyBuilder,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _SubPageScaffold(
          title: title,
          controller: widget.controller,
          bodyBuilder: bodyBuilder,
        ),
      ),
    );
  }

  void _openSection(
    BuildContext context,
    _DeviceSection section,
    bool isWide,
  ) {
    if (isWide) {
      setState(() => _selectedSection = section);
      return;
    }
    switch (section) {
      case _DeviceSection.soundEffects:
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => EqualizerScreen(controller: widget.controller),
          ),
        );
      case _DeviceSection.controls:
        _pushSubPage(
          context,
          'Controls',
          (_) => ButtonControlsView(controller: widget.controller),
        );
      case _DeviceSection.quickPresets:
        _pushSubPage(
          context,
          'Quick Presets',
          (_) => QuickPresetsSection(controller: widget.controller),
        );
      case _DeviceSection.moreSettings:
        _pushSubPage(
          context,
          'More Settings',
          (_) => MoreSettingsView(controller: widget.controller),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final device = widget.controller.activeDevice;
    if (device == null) {
      return _EmptyDeviceState(controller: widget.controller);
    }

    final hasEq = device.setting('volumeAdjustments') is EqualizerSetting ||
        device.setting('spatialAudio') != null ||
        device.setting('spatialAudioMode') != null ||
        device.setting('spatialAudioMusicMode') != null;
    final hasControls =
        (device.categories['buttonConfiguration'] ?? const {}).isNotEmpty;
    final hasMoreSettings =
        MoreSettingsView.remainingCategoriesOf(device).isNotEmpty;

    final available = <_DeviceSection>[
      if (hasEq) _DeviceSection.soundEffects,
      if (hasControls) _DeviceSection.controls,
      _DeviceSection.quickPresets,
      if (hasMoreSettings) _DeviceSection.moreSettings,
    ];
    final activeSection = available.contains(_selectedSection)
        ? _selectedSection
        : available.first;

    final spatialToggle = device.setting('spatialAudio');
    final spatialMode = device.setting('spatialAudioMode');
    final eqPreset = device.setting('presetEqualizerProfile');
    final customEq = device.setting('customEqualizerProfile');
    final String eqSubtitle;
    if (spatialToggle is ToggleSetting && spatialToggle.value) {
      final modeLabel = spatialMode is SelectSetting
          ? spatialMode.select.labelFor(spatialMode.value)
          : null;
      eqSubtitle =
          modeLabel != null ? 'Spatial Audio • $modeLabel' : 'Spatial Audio';
    } else if (eqPreset is PresetEqSelectSetting && eqPreset.value != null) {
      eqSubtitle = eqPreset.select.labelFor(eqPreset.value!);
    } else if (customEq is ModifiableSelectSetting && customEq.value != null) {
      eqSubtitle = customEq.select.labelFor(customEq.value!);
    } else {
      eqSubtitle = 'Custom EQ';
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 860;
        final cs = Theme.of(context).colorScheme;
        final tt = Theme.of(context).textTheme;

        final navRows = <Widget>[
          if (hasEq)
            _MenuActionRow(
              icon: Icons.equalizer_rounded,
              title: 'Sound Effects',
              subtitle: eqSubtitle,
              selected: isWide && activeSection == _DeviceSection.soundEffects,
              onTap: () =>
                  _openSection(context, _DeviceSection.soundEffects, isWide),
            ),
          if (hasControls)
            _MenuActionRow(
              icon: Icons.touch_app_rounded,
              title: 'Controls',
              subtitle: 'Touch & button gestures',
              selected: isWide && activeSection == _DeviceSection.controls,
              onTap: () =>
                  _openSection(context, _DeviceSection.controls, isWide),
            ),
          _MenuActionRow(
            icon: Icons.bolt_rounded,
            title: 'Quick Presets',
            subtitle: device.quickPresets.isEmpty
                ? 'Save ANC + EQ scenes'
                : '${device.quickPresets.length} saved',
            selected: isWide && activeSection == _DeviceSection.quickPresets,
            onTap: () =>
                _openSection(context, _DeviceSection.quickPresets, isWide),
          ),
          if (hasMoreSettings)
            _MenuActionRow(
              icon: Icons.tune_rounded,
              title: 'More Settings',
              subtitle: 'Device features & info',
              selected: isWide && activeSection == _DeviceSection.moreSettings,
              onTap: () =>
                  _openSection(context, _DeviceSection.moreSettings, isWide),
            ),
        ];

        final mainHubItems = <Widget>[
          _DeviceHeroHeader(
            device: device,
            displayName: widget.controller
                .displayNameFor(device.macAddress, device.modelName),
            isReconnecting: widget.controller.isReconnecting,
            onReconnect: () => widget.controller.connect(device.macAddress),
            onDisconnect: widget.controller.disconnect,
          ),
          const SizedBox(height: 18),
          AmbientSoundCard(
            device: device,
            controller: widget.controller,
          ),
          if (device.quickPresets.isNotEmpty) ...[
            const SizedBox(height: 12),
            AppDisabledOverlay(
              enabled: device.isConnected,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final preset in device.quickPresets.take(3)) ...[
                      ActionChip(
                        avatar: Icon(
                          Icons.bolt_rounded,
                          size: 16,
                          color: cs.primary,
                        ),
                        label: Text(preset.name),
                        onPressed: () {
                          widget.controller.activateQuickPreset(preset.name);
                          showAppSnackBar(
                            context,
                            'Activated "${preset.name}"',
                          );
                        },
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          AppGroupedColumn(children: navRows),
        ];

        if (isWide) {
          final (detailTitle, detailBody) = switch (activeSection) {
            _DeviceSection.soundEffects => (
                'Sound Effects',
                EqualizerScreen(controller: widget.controller, embedded: true),
              ),
            _DeviceSection.controls => (
                'Controls',
                ButtonControlsView(controller: widget.controller),
              ),
            _DeviceSection.quickPresets => (
                'Quick Presets',
                QuickPresetsSection(controller: widget.controller),
              ),
            _DeviceSection.moreSettings => (
                'More Settings',
                MoreSettingsView(controller: widget.controller),
              ),
          };

          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1280),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: (constraints.maxWidth * 0.4).clamp(360.0, 440.0),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(0, 8, 12, 32),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: mainHubItems,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(12, 8, 0, 32),
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          layoutBuilder: (currentChild, previousChildren) =>
                              Stack(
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
                                begin: const Offset(0, 0.025),
                                end: Offset.zero,
                              ).animate(anim),
                              child: child,
                            ),
                          ),
                          child: Column(
                            key: ValueKey(activeSection),
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(bottom: 14),
                                child: Text(
                                  detailTitle,
                                  style: tt.headlineSmall?.copyWith(
                                    color: cs.onSurface,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              detailBody,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
              children: mainHubItems,
            ),
          ),
        );
      },
    );
  }
}

class _SubPageScaffold extends StatelessWidget {
  const _SubPageScaffold({
    required this.title,
    required this.controller,
    required this.bodyBuilder,
  });

  final String title;
  final AppController controller;
  final WidgetBuilder bodyBuilder;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        centerTitle: false,
      ),
      body: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          child: bodyBuilder(context),
        ),
      ),
    );
  }
}

class _MenuActionRow extends StatelessWidget {
  const _MenuActionRow({
    required this.icon,
    required this.title,
    this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AppRow(
      leading: AppIconBadge(
        icon: icon,
        shape: selected ? Shapes.l4LeafClover : Shapes.square,
        color: selected ? cs.onPrimary : cs.onPrimaryContainer,
        backgroundColor: selected ? cs.primary : cs.primaryContainer,
      ),
      title: title,
      subtitle: subtitle,
      trailing: Icon(
        Icons.chevron_right_rounded,
        color: selected ? cs.primary : cs.onSurfaceVariant,
      ),
      onTap: onTap,
    );
  }
}

class _EmptyDeviceState extends StatelessWidget {
  const _EmptyDeviceState({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppCard(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    M3EContainer(
                      Shapes.l4LeafClover,
                      width: 84,
                      height: 84,
                      color: cs.primaryContainer,
                      child: Icon(
                        Icons.headphones_rounded,
                        size: 38,
                        color: cs.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'No Soundcore Connected',
                      style: tt.titleLarge?.copyWith(
                        color: cs.onSurface,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Connect a paired Soundcore headset or launch a Demo device to control ANC, EQ, and touch gestures.',
                      textAlign: TextAlign.center,
                      style: tt.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 20),
                    AppButton(
                      label: 'Add Device',
                      icon: Icons.add_rounded,
                      onPressed: () => showAddDeviceSheet(context, controller),
                    ),
                  ],
                ),
              ),
              if (controller.pairedDevices.isNotEmpty) ...[
                const AppSectionHeader(title: 'PAIRED DEVICES'),
                PairedDevicesList(appController: controller),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DeviceHeroHeader extends StatefulWidget {
  const _DeviceHeroHeader({
    required this.device,
    required this.displayName,
    required this.isReconnecting,
    required this.onReconnect,
    required this.onDisconnect,
  });

  final DeviceStateSnapshot device;
  final String displayName;
  final bool isReconnecting;
  final VoidCallback onReconnect;
  final VoidCallback onDisconnect;

  @override
  State<_DeviceHeroHeader> createState() => _DeviceHeroHeaderState();
}

class _DeviceHeroHeaderState extends State<_DeviceHeroHeader>
    with TickerProviderStateMixin {
  late final AnimationController _dragX =
      AnimationController.unbounded(vsync: this, value: 0);
  late final AnimationController _dragY =
      AnimationController.unbounded(vsync: this, value: 0);
  late final AnimationController _pulse =
      AnimationController.unbounded(vsync: this, value: 1.0);

  String? _lastAmbient;

  @override
  void initState() {
    super.initState();
    _lastAmbient = _ambientValue(widget.device);
  }

  @override
  void didUpdateWidget(covariant _DeviceHeroHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextAmbient = _ambientValue(widget.device);
    if (nextAmbient != _lastAmbient) {
      _lastAmbient = nextAmbient;
      // Expressive spring impulse when sound mode switches.
      _pulse.animateWith(
        SpringSimulation(Springs.expressiveDefaultSpatial, 0.88, 1.0, 2.4),
      );
    }
  }

  @override
  void dispose() {
    _dragX.dispose();
    _dragY.dispose();
    _pulse.dispose();
    super.dispose();
  }

  String _ambientValue(DeviceStateSnapshot d) {
    final s = d.setting('ambientSoundMode');
    return s is SelectSetting ? s.value.toLowerCase() : '';
  }

  void _onPanUpdate(DragUpdateDetails details) {
    _dragX.stop();
    _dragY.stop();
    // Rubber-band resistance so the device feels tethered by a spring.
    _dragX.value = (_dragX.value + details.delta.dx * 0.45).clamp(-26.0, 26.0);
    _dragY.value = (_dragY.value + details.delta.dy * 0.45).clamp(-18.0, 18.0);
  }

  void _onPanEnd(DragEndDetails details) {
    final vx = (details.velocity.pixelsPerSecond.dx * 0.12).clamp(-600.0, 600.0);
    final vy = (details.velocity.pixelsPerSecond.dy * 0.12).clamp(-600.0, 600.0);
    _dragX.animateWith(
      SpringSimulation(Springs.expressiveFastSpatial, _dragX.value, 0, vx),
    );
    _dragY.animateWith(
      SpringSimulation(Springs.expressiveFastSpatial, _dragY.value, 0, vy),
    );
  }

  void _onTap() {
    _pulse.animateWith(
      SpringSimulation(Springs.expressiveFastSpatial, 0.9, 1.0, 3.2),
    );
  }

  (Shapes, Color) _heroHalo(ColorScheme cs) {
    if (!widget.device.isConnected) {
      return (Shapes.circle, cs.surfaceContainerHigh);
    }
    final mode = _ambientValue(widget.device);
    if (mode.contains('noisecanceling')) {
      return (Shapes.c7SidedCookie, cs.primaryContainer.withValues(alpha: 0.45));
    }
    if (mode.contains('transparency')) {
      return (Shapes.l4LeafClover, cs.primaryContainer.withValues(alpha: 0.45));
    }
    return (Shapes.square, cs.secondaryContainer.withValues(alpha: 0.45));
  }

  @override
  Widget build(BuildContext context) {
    final device = widget.device;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final batteries = _extractBatteries(device);
    final (haloShape, haloColor) = _heroHalo(cs);

    return Column(
      children: [
        GestureDetector(
          onTap: _onTap,
          onPanUpdate: _onPanUpdate,
          onPanEnd: _onPanEnd,
          child: AnimatedBuilder(
            animation: Listenable.merge([_dragX, _dragY, _pulse]),
            builder: (context, child) {
              final dx = _dragX.value;
              final dy = _dragY.value;
              final scale = _pulse.value.clamp(0.8, 1.2);
              return SizedBox(
                width: 176,
                height: 176,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Transform.translate(
                      offset: Offset(dx * 0.45, dy * 0.45),
                      child: Transform.scale(
                        scale: scale,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 260),
                          switchInCurve: Curves.easeOutBack,
                          switchOutCurve: Curves.easeIn,
                          transitionBuilder: (c, anim) => FadeTransition(
                            opacity: anim,
                            child: ScaleTransition(
                              scale: Tween<double>(begin: 0.9, end: 1.0)
                                  .animate(anim),
                              child: c,
                            ),
                          ),
                          child: M3EShape(
                            haloShape,
                            key: ValueKey(haloShape),
                            width: 176,
                            height: 176,
                            color: haloColor,
                          ),
                        ),
                      ),
                    ),
                    Transform.translate(
                      offset: Offset(dx, dy),
                      child: Transform.rotate(
                        angle: dx * 0.008,
                        child: Transform.scale(
                          scale: 1.0 + (scale - 1.0) * 0.7,
                          child: child,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
            child: DeviceImage(modelCode: device.model, size: 144),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                widget.displayName,
                textAlign: TextAlign.center,
                style: tt.headlineSmall?.copyWith(
                  color: cs.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (_isLdacEnabled(device)) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  border: Border.all(color: cs.outline, width: 1.2),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  'LDAC',
                  style: tt.labelSmall?.copyWith(
                    color: cs.onSurface,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: widget.isReconnecting
                    ? Colors.amber
                    : device.isConnected
                        ? Colors.green
                        : cs.error,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              widget.isReconnecting
                  ? 'Reconnecting...'
                  : device.isConnected
                      ? 'Connected'
                      : 'Disconnected',
              style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
            ),
            if (!widget.isReconnecting) ...[
              const SizedBox(width: 8),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed:
                    device.isConnected ? widget.onDisconnect : widget.onReconnect,
                child: Text(device.isConnected ? 'Disconnect' : 'Reconnect'),
              ),
            ],
          ],
        ),
        if (batteries.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 20,
            runSpacing: 10,
            children: [
              for (final b in batteries) _BatteryBarItem(item: b),
            ],
          ),
          if (batteries.any((b) => !b.charging && b.percent <= 0.20)) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: cs.errorContainer,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.battery_alert_rounded,
                    size: 14,
                    color: cs.onErrorContainer,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    'Low battery',
                    style: tt.labelSmall?.copyWith(
                      color: cs.onErrorContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ],
    );
  }

  List<_BatteryItem> _extractBatteries(DeviceStateSnapshot d) {
    final items = <_BatteryItem>[];
    final single = parseBatteryPercent(d.setting('batteryLevel'));
    final left = parseBatteryPercent(d.setting('batteryLevelLeft'));
    final right = parseBatteryPercent(d.setting('batteryLevelRight'));
    final caseBat = parseBatteryPercent(d.setting('caseBatteryLevel'));

    if (left != null) {
      items.add(_BatteryItem(
        label: 'L',
        percent: left,
        charging: _isCharging(d.setting('isChargingLeft')),
      ));
    }
    if (right != null) {
      items.add(_BatteryItem(
        label: 'R',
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

  bool _isLdacEnabled(DeviceStateSnapshot d) {
    final s = d.setting('ldac');
    return s is ToggleSetting && s.value;
  }

  bool _isCharging(SettingModel? s) {
    if (s is InformationSetting) {
      final v = s.value.trim().toLowerCase();
      return v == 'yes' || v == 'true' || v == '1' || v == 'charging';
    }
    return false;
  }
}

/// Parses `openscq30-lib` battery values (`"9/10"`, `"4/5"`, `"85%"`, etc.)
/// into a normalized `0.0..1.0` fraction.
double? parseBatteryPercent(SettingModel? s) {
  if (s is! InformationSetting) return null;

  final frac = RegExp(r'(\d+)\s*/\s*(\d+)').firstMatch(s.value);
  if (frac != null) {
    final num = int.tryParse(frac.group(1)!);
    final den = int.tryParse(frac.group(2)!);
    if (num != null && den != null && den > 0) {
      return (num / den).clamp(0.0, 1.0);
    }
  }

  final pctMatch = RegExp(r'(\d+)\s*%').firstMatch(s.translatedValue) ??
      RegExp(r'(\d+)\s*%').firstMatch(s.value);
  if (pctMatch != null) {
    final pct = int.tryParse(pctMatch.group(1)!);
    if (pct != null) return pct.clamp(0, 100) / 100.0;
  }

  final rawMatch = RegExp(r'(\d+)').firstMatch(s.translatedValue) ??
      RegExp(r'(\d+)').firstMatch(s.value);
  final raw = rawMatch != null ? int.tryParse(rawMatch.group(1)!) : null;
  if (raw == null) return null;
  return raw.clamp(0, 100) / 100.0;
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

class _BatteryBarItem extends StatelessWidget {
  const _BatteryBarItem({required this.item});

  final _BatteryItem item;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final pct = (item.percent * 100).round();
    final barColor = pct <= 20
        ? cs.error
        : pct <= 45
            ? Colors.orange
            : Colors.green;

    return IntrinsicWidth(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 84),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: cs.outlineVariant,
                    ),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    item.label,
                    style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
                const SizedBox(width: 5),
                if (item.charging)
                  Icon(Icons.bolt_rounded, size: 13, color: barColor),
                Text(
                  '$pct%',
                  style: tt.labelMedium?.copyWith(
                    color: cs.onSurface,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          const SizedBox(height: 6),
          M3ELinearProgressIndicator(
            value: item.percent.clamp(0.0, 1.0),
            color: barColor,
            backgroundColor: cs.surfaceContainerHighest,
            minHeight: 5,
          ),
          ],
        ),
      ),
    );
  }
}

