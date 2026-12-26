import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3e_core/m3e_core.dart';

import '../models/openscq30_models.dart';
import '../state/app_controller.dart';
import '../theme/ui_kit.dart';
import 'controls_screen.dart';
import 'devices_screen.dart' show PairedDevicesList, showAddDeviceSheet;
import 'equalizer_screen.dart' show EqualizerScreen;

enum _DeviceSection { soundEffects, controls, quickPresets, moreSettings }

class OverviewScreen extends StatefulWidget {
  const OverviewScreen({
    super.key,
    required this.controller,
    required this.onOpenDevices,
  });

  final AppController controller;
  final VoidCallback onOpenDevices;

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
          (_) => _QuickPresetsSection(controller: widget.controller),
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
        device.setting('spatialAudioMode') != null;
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
            isReconnecting: widget.controller.isReconnecting,
            onReconnect: () => widget.controller.connect(device.macAddress),
            onDisconnect: widget.controller.disconnect,
          ),
          const SizedBox(height: 18),
          _AmbientSoundCard(
            device: device,
            controller: widget.controller,
          ),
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
                _QuickPresetsSection(controller: widget.controller),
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
    required this.isReconnecting,
    required this.onReconnect,
    required this.onDisconnect,
  });

  final DeviceStateSnapshot device;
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
                device.modelName,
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

class _AmbientSoundCard extends StatelessWidget {
  const _AmbientSoundCard({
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

    return AppCard(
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
                          '${manualAnc.value} / ${manualAnc.max}',
                          style: tt.labelLarge?.copyWith(
                            color: cs.primary,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    AppSlider(
                      value: manualAnc.value.toDouble(),
                      min: manualAnc.min.toDouble(),
                      max: manualAnc.max.toDouble(),
                      divisions: ((manualAnc.max - manualAnc.min) ~/
                              (manualAnc.step == 0 ? 1 : manualAnc.step))
                          .clamp(1, 50),
                      label: '${manualAnc.value}',
                      onChanged: (v) => controller.updateSetting(
                        manualAncId,
                        encodeSettingValue('i32', v.round()),
                      ),
                    ),
                  ],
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
    );
  }

  /// Orders Ambient Sound options as: ANC | Normal | Transparency
  /// so Normal is always in the middle.
  List<({String value, String label, IconData? icon})> _orderedAmbientOptions(
    SelectSetting ambient,
  ) {
    final items =
        <({String value, String label, IconData icon, int rank})>[];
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
        label: _ambientLabel(id, ambient.select.localizedOptions[i]),
        icon: _ambientIcon(id),
        rank: rank,
      ));
    }
    items.sort((a, b) => a.rank.compareTo(b.rank));
    return [
      for (final e in items) (value: e.value, label: e.label, icon: e.icon),
    ];
  }

  IconData _ambientIcon(String id) {
    final low = id.toLowerCase();
    if (low.contains('noisecanceling')) return Icons.noise_control_off_rounded;
    if (low.contains('transparency')) return Icons.hearing_rounded;
    return Icons.person_rounded;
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
          (value: select.options[i], label: select.localizedOptions[i]),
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

class _QuickPresetsSection extends StatelessWidget {
  const _QuickPresetsSection({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final device = controller.activeDevice;
    if (device == null) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Save your current ANC + EQ setup as a one-tap scene.',
                style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
            const SizedBox(width: 12),
            AppButton(
              label: 'Save',
              icon: Icons.add_rounded,
              onPressed: () => _showSavePresetSheet(context),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (device.quickPresets.isEmpty)
          AppCard(
            padding: const EdgeInsets.all(18),
            child: Text(
              'No quick presets saved yet.',
              style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
            ),
          )
        else
          AppGroupedColumn(
            children: [
              for (final preset in device.quickPresets)
                AppRow(
                  leading: const AppIconBadge(icon: Icons.bolt_rounded),
                  title: preset.name,
                  subtitle:
                      '${preset.fields.where((f) => f.isEnabled).length} settings',
                  onTap: () => controller.activateQuickPreset(preset.name),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: Icon(Icons.tune_rounded,
                            size: 20, color: cs.primary),
                        onPressed: () =>
                            _showEditPresetSheet(context, preset.name),
                      ),
                      IconButton(
                        icon: Icon(Icons.delete_outline_rounded,
                            size: 20, color: cs.error),
                        onPressed: () =>
                            controller.deleteQuickPreset(preset.name),
                      ),
                    ],
                  ),
                ),
            ],
          ),
      ],
    );
  }

  void _showEditPresetSheet(BuildContext context, String presetName) {
    showAppSheet<void>(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final tt = Theme.of(context).textTheme;
          final d = controller.activeDevice;
          final preset =
              d?.quickPresets.where((q) => q.name == presetName).firstOrNull;
          if (d == null || preset == null) return const SizedBox.shrink();
          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Edit "$presetName"',
                  style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final field in preset.fields)
                      AppChip(
                        label: d.titleForSetting(field.settingId),
                        selected: field.isEnabled,
                        onPressed: () => controller.toggleQuickPresetField(
                          name: presetName,
                          settingId: field.settingId,
                          isEnabled: !field.isEnabled,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerRight,
                  child: AppButton(
                    label: 'Done',
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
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
        final cs = Theme.of(ctx).colorScheme;
        final tt = Theme.of(ctx).textTheme;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Save Quick Preset',
              style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              'Captures your current sound mode and equalizer settings.',
              style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            AppTextField(
              controller: textController,
              hintText: 'Scene name (e.g. Commute)',
              autofocus: true,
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
