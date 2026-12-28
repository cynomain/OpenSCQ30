import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3e_core/m3e_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/eq_import_parser.dart';
import '../models/openscq30_models.dart';
import '../state/app_controller.dart';
import '../theme/ui_kit.dart';

/// Shifts all equalizer bands uniformly by [offset], clamped to [min]..[max].
List<int> applyArtificialPreamp(
  List<int> baseBands,
  int offset, {
  required int min,
  required int max,
}) =>
    [for (final v in baseBands) (v + offset).clamp(min, max)];

class EqualizerScreen extends StatefulWidget {
  const EqualizerScreen({
    super.key,
    required this.controller,
    this.embedded = false,
  });

  final AppController controller;
  final bool embedded;

  @override
  State<EqualizerScreen> createState() => _EqualizerScreenState();
}

class _EqualizerScreenState extends State<EqualizerScreen> {
  List<int>? _draftBands;
  List<int>? _lastBackendBands;
  List<int>? _preampBaseBands;
  int _preampOffset = 0;
  String? _loadedPreampMac;

  static String _preampOffsetKey(String mac) => 'eq_preamp_offset_$mac';
  static String _preampBaseKey(String mac) => 'eq_preamp_base_$mac';

  void _resetPreamp({String? mac}) {
    _preampBaseBands = null;
    _preampOffset = 0;
    final targetMac = mac ?? widget.controller.activeDevice?.macAddress;
    if (targetMac != null) {
      unawaited(_persistPreamp(targetMac, 0, null));
    }
  }

  Future<void> _persistPreamp(
    String mac,
    int offset,
    List<int>? baseBands,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (offset == 0 || baseBands == null) {
        await prefs.remove(_preampOffsetKey(mac));
        await prefs.remove(_preampBaseKey(mac));
      } else {
        await prefs.setInt(_preampOffsetKey(mac), offset);
        await prefs.setStringList(
          _preampBaseKey(mac),
          [for (final v in baseBands) '$v'],
        );
      }
    } catch (_) {}
  }

  Future<void> _loadPreampFor(String mac, EqualizerSetting eq) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final offset = prefs.getInt(_preampOffsetKey(mac)) ?? 0;
      final rawBase = prefs.getStringList(_preampBaseKey(mac));
      if (!mounted ||
          widget.controller.activeDevice?.macAddress != mac ||
          offset == 0 ||
          rawBase == null ||
          rawBase.length != eq.values.length) {
        return;
      }
      final base = [for (final s in rawBase) int.tryParse(s) ?? 0];
      final expected = applyArtificialPreamp(
        base,
        offset,
        min: eq.spec.min,
        max: eq.spec.max,
      );
      if (listEquals(expected, eq.values)) {
        setState(() {
          _preampBaseBands = base;
          _preampOffset = offset;
        });
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) return _buildContent(context);
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) => _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final device = widget.controller.activeDevice;
    if (device == null) {
      if (widget.embedded) return const SizedBox.shrink();
      return Center(
        child: Text(
          'Connect a device to tune its Equalizer.',
          style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
        ),
      );
    }

    final eq = device.setting('volumeAdjustments');
    final presetSetting = device.setting('presetEqualizerProfile');
    final customSetting = device.setting('customEqualizerProfile');
    final spatialToggle = device.setting('spatialAudio');
    final spatialMode = device.setting('spatialAudioMode');
    final spatialMusicMode = device.setting('spatialAudioMusicMode');
    final hasSpatial = spatialToggle != null ||
        spatialMode != null ||
        spatialMusicMode != null;

    if (eq is! EqualizerSetting && !hasSpatial) {
      if (widget.embedded) return const SizedBox.shrink();
      return Center(
        child: Text(
          '${device.modelName} does not expose sound effects.',
          style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
        ),
      );
    }

    if (eq is EqualizerSetting) {
      if (_loadedPreampMac != device.macAddress) {
        _loadedPreampMac = device.macAddress;
        _lastBackendBands = List<int>.of(eq.values);
        _draftBands = null;
        _preampBaseBands = null;
        _preampOffset = 0;
        unawaited(_loadPreampFor(device.macAddress, eq));
      } else if (!listEquals(_lastBackendBands, eq.values)) {
        final echoedDraft = listEquals(_draftBands, eq.values);
        _lastBackendBands = List<int>.of(eq.values);
        _draftBands = null;
        if (!echoedDraft) _resetPreamp(mac: device.macAddress);
      }
    } else {
      _lastBackendBands = null;
      _draftBands = null;
      _preampBaseBands = null;
      _preampOffset = 0;
    }

    final bands = eq is EqualizerSetting
        ? (_draftBands != null && _draftBands!.length == eq.values.length
            ? _draftBands!
            : eq.values)
        : const <int>[];

    final sections = <Widget>[
      if (hasSpatial) ...[
        _SpatialAudioCard(
          connected: device.isConnected,
          toggle: spatialToggle is ToggleSetting ? spatialToggle : null,
          mode: spatialMode is SelectSetting ? spatialMode : null,
          musicMode:
              spatialMusicMode is SelectSetting ? spatialMusicMode : null,
          controller: widget.controller,
        ),
        if (eq is EqualizerSetting) const SizedBox(height: 14),
      ],
      if (eq is EqualizerSetting)
        AppDisabledOverlay(
          enabled: device.isConnected,
          child: AppCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const AppIconBadge(icon: Icons.graphic_eq_rounded),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Frequency Response',
                          style: tt.titleMedium?.copyWith(
                            color: cs.onSurface,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          presetSetting is PresetEqSelectSetting &&
                                  presetSetting.value != null
                              ? presetSetting.select
                                  .labelFor(presetSetting.value!)
                              : 'Custom Curve',
                          style: tt.bodySmall
                              ?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  if (!eq.readOnly)
                    AppButton(
                      label: 'Flatten',
                      icon: Icons.horizontal_rule_rounded,
                      primary: false,
                      onPressed: () {
                        final flat = List<int>.filled(bands.length, 0);
                        setState(() {
                          _draftBands = flat;
                          _resetPreamp();
                        });
                        widget.controller.updateSetting(
                          'volumeAdjustments',
                          encodeSettingValue('i16Vec', flat),
                        );
                      },
                    ),
                ],
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 140,
                width: double.infinity,
                child: CustomPaint(
                  painter: EqCurvePainter(
                    values: bands,
                    min: eq.spec.min,
                    max: eq.spec.max,
                    lineColor: cs.primary,
                    fillColor: cs.primary.withValues(alpha: 0.16),
                    gridColor: cs.outlineVariant.withValues(alpha: 0.35),
                    nodeFill: cs.surface,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 196,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < bands.length; i++)
                      Expanded(
                        child: _VerticalBandControl(
                          freqHz: i < eq.spec.bandHz.length
                              ? eq.spec.bandHz[i]
                              : (i + 1) * 100,
                          value: bands[i],
                          min: eq.spec.min,
                          max: eq.spec.max,
                          scale: eq.spec.scale,
                          readOnly: eq.readOnly,
                          onChanged: (nextVal) {
                            final updated = List<int>.from(bands);
                            updated[i] = nextVal;
                            setState(() {
                              _draftBands = updated;
                              _resetPreamp();
                            });
                          },
                          onChangeEnd: (nextVal) {
                            final updated = List<int>.from(bands);
                            updated[i] = nextVal;
                            setState(() {
                              _draftBands = updated;
                              _resetPreamp();
                            });
                            widget.controller.updateSetting(
                              'volumeAdjustments',
                              encodeSettingValue('i16Vec', updated),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
              if (!eq.readOnly) ...[
                const SizedBox(height: 12),
                // shortcut: Soundcore firmware has no hardware preamp register; shift all bands uniformly instead.
                Row(
                  children: [
                    Text(
                      'Preamp',
                      style: tt.labelMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: AppSlider(
                        value: _preampOffset.toDouble(),
                        min: eq.spec.min.toDouble(),
                        max: eq.spec.max.toDouble(),
                        onChanged: (v) {
                          final offset = v.round();
                          final base = _preampBaseBands ?? List<int>.of(bands);
                          final shifted = applyArtificialPreamp(
                            base,
                            offset,
                            min: eq.spec.min,
                            max: eq.spec.max,
                          );
                          setState(() {
                            _preampBaseBands = base;
                            _preampOffset = offset;
                            _draftBands = shifted;
                          });
                        },
                        onChangeEnd: (v) {
                          final offset = v.round();
                          final base = _preampBaseBands ?? List<int>.of(bands);
                          final shifted = applyArtificialPreamp(
                            base,
                            offset,
                            min: eq.spec.min,
                            max: eq.spec.max,
                          );
                          setState(() {
                            _preampBaseBands = base;
                            _preampOffset = offset;
                            _draftBands = shifted;
                          });
                          unawaited(
                            _persistPreamp(device.macAddress, offset, base),
                          );
                          widget.controller.updateSetting(
                            'volumeAdjustments',
                            encodeSettingValue('i16Vec', shifted),
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: _preampOffset == 0
                          ? null
                          : () {
                              final base = _preampBaseBands;
                              if (base == null) return;
                              setState(() {
                                _draftBands = List<int>.of(base);
                                _resetPreamp(mac: device.macAddress);
                              });
                              widget.controller.updateSetting(
                                'volumeAdjustments',
                                encodeSettingValue('i16Vec', base),
                              );
                            },
                      child: Container(
                        width: 58,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 4),
                        decoration: BoxDecoration(
                          color: _preampOffset == 0
                              ? Colors.transparent
                              : cs.primaryContainer,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${_preampOffset > 0 ? '+' : ''}${(_preampOffset / eq.spec.scale).toStringAsFixed(1)} dB',
                          textAlign: TextAlign.end,
                          style: tt.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: _preampOffset == 0
                                ? cs.onSurfaceVariant
                                : cs.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        ),
      if (presetSetting is PresetEqSelectSetting) ...[
        const AppSectionHeader(title: 'SOUNDCORE PRESETS'),
        AppDisabledOverlay(
          enabled: device.isConnected,
          child: SizedBox(
            height: 108,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: presetSetting.select.options.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final id = presetSetting.select.options[index];
                final label = presetSetting.select.labelAt(index);
                final curve = index < presetSetting.presets.length
                    ? presetSetting.presets[index]
                    : const <int>[];
                final isSelected = presetSetting.value == id;
                return AppSpringBounce(
                  triggerKey: isSelected,
                  pressScale: 0.94,
                  child: SizedBox(
                    width: 132,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      decoration: BoxDecoration(
                        color: isSelected
                            ? cs.primaryContainer
                            : cs.surfaceContainer,
                        borderRadius:
                            BorderRadius.circular(isSelected ? 28 : 18),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () {
                            setState(() {
                              _draftBands = null;
                              _resetPreamp(mac: device.macAddress);
                            });
                            widget.controller.updateSetting(
                              'presetEqualizerProfile',
                              encodeSettingValue('optionalString', id),
                            );
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: CustomPaint(
                                    size: Size.infinite,
                                    painter: EqCurvePainter(
                                      values: curve.isEmpty
                                          ? const [0, 0, 0, 0]
                                          : curve,
                                      min: presetSetting.spec.min,
                                      max: presetSetting.spec.max,
                                      lineColor: isSelected
                                          ? cs.onPrimaryContainer
                                          : cs.primary,
                                      fillColor: (isSelected
                                              ? cs.onPrimaryContainer
                                              : cs.primary)
                                          .withValues(alpha: 0.16),
                                      gridColor: (isSelected
                                              ? cs.onPrimaryContainer
                                              : cs.outlineVariant)
                                          .withValues(alpha: 0.2),
                                      nodeFill: cs.surface,
                                      showNodes: false,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: tt.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: isSelected
                                        ? cs.onPrimaryContainer
                                        : cs.onSurface,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
      if (customSetting is ModifiableSelectSetting) ...[
        AppSectionHeader(
          title: 'CUSTOM PROFILES',
          trailing: AppDisabledOverlay(
            enabled: device.isConnected,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (eq is EqualizerSetting) ...[
                  AppButton(
                    label: 'Import/Export',
                    icon: Icons.swap_vert_rounded,
                    primary: false,
                    onPressed: () => _showImportExportSheet(context, device),
                  ),
                  const SizedBox(width: 8),
                ],
                AppButton(
                  label: 'Save',
                  icon: Icons.add_rounded,
                  primary: false,
                  onPressed: () => _showSaveCustomProfileSheet(context),
                ),
              ],
            ),
          ),
        ),
        AppDisabledOverlay(
          enabled: device.isConnected,
          child: customSetting.select.options.isEmpty
              ? AppCard(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'No custom profiles saved yet. Adjust the bands above and tap Save.',
                    style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                  ),
                )
              : AppGroupedColumn(
                  children: [
                    for (var i = 0; i < customSetting.select.options.length; i++)
                      Builder(
                        builder: (context) {
                          final optionId = customSetting.select.options[i];
                          final label = customSetting.select.labelAt(i);
                          final isSelected = customSetting.value == optionId;
                          return AppRow(
                            leading: AppIconBadge(
                              icon: isSelected
                                  ? Icons.check_rounded
                                  : Icons.tune_rounded,
                              backgroundColor: isSelected
                                  ? cs.primary
                                  : cs.surfaceContainerHigh,
                              color: isSelected
                                  ? cs.onPrimary
                                  : cs.onSurfaceVariant,
                            ),
                            title: label,
                            subtitle: isSelected ? 'Active profile' : null,
                            onTap: () {
                              setState(() {
                                _draftBands = null;
                                _resetPreamp(mac: device.macAddress);
                              });
                              widget.controller.updateSetting(
                                'customEqualizerProfile',
                                encodeSettingValue('string', optionId),
                              );
                            },
                            trailing: IconButton(
                              tooltip: 'Edit profile',
                              icon: Icon(
                                Icons.edit_outlined,
                                size: 20,
                                color: cs.onSurfaceVariant,
                              ),
                              onPressed: () => _showEditCustomProfileSheet(
                                context,
                                currentName: optionId,
                                isActive: isSelected,
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
        ),
      ],
    ];

    if (widget.embedded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: sections,
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Sound Effects')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: sections,
      ),
    );
  }

  void _showSaveCustomProfileSheet(BuildContext context) {
    final textController = TextEditingController();
    showAppSheet<void>(
      context: context,
      builder: (ctx) {
        final tt = Theme.of(ctx).textTheme;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Save Custom EQ Profile',
              style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            AppTextField(
              controller: textController,
              hintText: 'Profile name',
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
                  label: 'Save Profile',
                  onPressed: () {
                    final name = textController.text.trim();
                    if (name.isNotEmpty) {
                      widget.controller.updateSetting(
                        'customEqualizerProfile',
                        encodeSettingValue('modifiableSelectCommand', {
                          'type': 'add',
                          'name': name,
                        }),
                      );
                    }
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

  void _showEditCustomProfileSheet(
    BuildContext context, {
    required String currentName,
    required bool isActive,
  }) {
    showAppSheet<void>(
      context: context,
      builder: (ctx) => _EditCustomProfileSheet(
        currentName: currentName,
        isActive: isActive,
        onDelete: () {
          setState(() {
            _draftBands = null;
            _resetPreamp();
          });
          widget.controller.updateSetting(
            'customEqualizerProfile',
            encodeSettingValue('modifiableSelectCommand', {
              'type': 'remove',
              'name': currentName,
            }),
          );
        },
        onSave: (newName, updateWithCurrentBands) async {
          if (newName == currentName && !updateWithCurrentBands) return;
          if (!updateWithCurrentBands && !isActive) {
            // Load the profile's existing bands before re-saving under the new name.
            await widget.controller.updateSetting(
              'customEqualizerProfile',
              encodeSettingValue('string', currentName),
            );
          }
          await widget.controller.updateSetting(
            'customEqualizerProfile',
            encodeSettingValue('modifiableSelectCommand', {
              'type': 'add',
              'name': newName,
            }),
          );
          if (newName != currentName) {
            await widget.controller.updateSetting(
              'customEqualizerProfile',
              encodeSettingValue('modifiableSelectCommand', {
                'type': 'remove',
                'name': currentName,
              }),
            );
          }
        },
      ),
    );
  }

  void _showImportExportSheet(
      BuildContext context, DeviceStateSnapshot device) {
    final eq = device.setting('volumeAdjustments');
    if (eq is! EqualizerSetting) return;
    final exportSetting = device.setting('exportCustomEqualizerProfilesOutput');
    final exportText =
        exportSetting is InformationSetting ? exportSetting.value : '';
    final hasNativeImport =
        device.setting('importCustomEqualizerProfiles') != null;
    final importController = TextEditingController();
    final nameController = TextEditingController(text: 'Imported EQ');

    showAppSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          final cs = Theme.of(context).colorScheme;
          final tt = Theme.of(context).textTheme;
          final parsed = parseEqualizerImport(
            importController.text,
            eq.spec,
            defaultName: nameController.text.trim().isEmpty
                ? 'Imported EQ'
                : nameController.text.trim(),
          );
          final preview = parsed.isNotEmpty ? parsed.first : null;
          final previewBands = preview?.toScaledInts(eq.spec);

          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Import / Export EQ',
                  style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
                if (exportText.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Exported Profiles',
                          style: tt.labelLarge
                              ?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ),
                      AppButton(
                        label: 'Copy',
                        icon: Icons.copy_rounded,
                        primary: false,
                        onPressed: () =>
                            Clipboard.setData(ClipboardData(text: exportText)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      exportText,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontFamily: 'monospace',
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Text(
                  'Paste AutoEQ / Wavelet GraphicEQ, EqualizerAPO Parametric, Poweramp JSON, OpenSCQ30 JSON, or CSV',
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                AppTextField(
                  controller: importController,
                  maxLines: 4,
                  monospace: true,
                  hintText:
                      'GraphicEQ: 25 -1.2; 100 2.0; ...  or  Filter 1: ON PK Fc 100 Hz Gain 2.5 dB Q 1.4',
                  onChanged: (_) => setModalState(() {}),
                ),
                if (preview != null && previewBands != null) ...[
                  const SizedBox(height: 12),
                  AppCard(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                parsed.length > 1
                                    ? '${parsed.length} profiles • ${preview.formatLabel}'
                                    : preview.formatLabel,
                                style: tt.labelMedium?.copyWith(
                                  color: cs.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              '${eq.spec.bandHz.length} bands',
                              style: tt.labelSmall
                                  ?.copyWith(color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 64,
                          width: double.infinity,
                          child: CustomPaint(
                            painter: EqCurvePainter(
                              values: previewBands,
                              min: eq.spec.min,
                              max: eq.spec.max,
                              lineColor: cs.primary,
                              fillColor: cs.primary.withValues(alpha: 0.16),
                              gridColor:
                                  cs.outlineVariant.withValues(alpha: 0.25),
                              nodeFill: cs.surface,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (parsed.length == 1) ...[
                    const SizedBox(height: 10),
                    AppTextField(
                      controller: nameController,
                      hintText: 'Profile name',
                    ),
                  ],
                ],
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    AppButton(
                      label: 'Close',
                      primary: false,
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                    if (previewBands != null) ...[
                      const SizedBox(width: 8),
                      AppButton(
                        label: 'Apply',
                        primary: !hasNativeImport,
                        onPressed: () {
                          setState(() {
                            _draftBands = previewBands;
                            _resetPreamp();
                          });
                          widget.controller.updateSetting(
                            'volumeAdjustments',
                            encodeSettingValue('i16Vec', previewBands),
                          );
                          Navigator.of(ctx).pop();
                        },
                      ),
                    ],
                    if (hasNativeImport && parsed.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      AppButton(
                        label: parsed.length > 1
                            ? 'Import (${parsed.length})'
                            : 'Save Profile',
                        icon: Icons.download_rounded,
                        onPressed: () {
                          final profiles = parsed.length == 1
                              ? [
                                  ParsedEqProfile(
                                    name: nameController.text.trim().isEmpty
                                        ? parsed.first.name
                                        : nameController.text.trim(),
                                    dbValues: parsed.first.dbValues,
                                    formatLabel: parsed.first.formatLabel,
                                  ),
                                ]
                              : parsed;
                          final encoded = ParsedEqProfile.encodeOpenScq30Json(
                            profiles,
                            eq.spec,
                          );
                          widget.controller.updateSetting(
                            'importCustomEqualizerProfiles',
                            encodeSettingValue('string', encoded),
                          );
                          Navigator.of(ctx).pop();
                        },
                      ),
                    ],
                  ],
                ),
              ],
            ),
          );
        },
      ),
    ).whenComplete(() {
      importController.dispose();
      nameController.dispose();
    });
  }
}

class _EditCustomProfileSheet extends StatefulWidget {
  const _EditCustomProfileSheet({
    required this.currentName,
    required this.isActive,
    required this.onDelete,
    required this.onSave,
  });

  final String currentName;
  final bool isActive;
  final VoidCallback onDelete;
  final Future<void> Function(String newName, bool updateWithCurrentBands)
      onSave;

  @override
  State<_EditCustomProfileSheet> createState() =>
      _EditCustomProfileSheetState();
}

class _EditCustomProfileSheetState extends State<_EditCustomProfileSheet> {
  late final TextEditingController _nameController =
      TextEditingController(text: widget.currentName);
  late bool _updateWithCurrentBands = widget.isActive;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Edit Profile',
            style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          AppTextField(
            controller: _nameController,
            hintText: 'Profile name',
            autofocus: true,
          ),
          const SizedBox(height: 12),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: AppRow(
              title: 'Save current EQ curve',
              subtitle: 'Overwrite bands with the active sliders above',
              onTap: () => setState(
                () => _updateWithCurrentBands = !_updateWithCurrentBands,
              ),
              trailing: AppSwitch(
                value: _updateWithCurrentBands,
                onChanged: (v) => setState(() => _updateWithCurrentBands = v),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: cs.error),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('Delete'),
                onPressed: () {
                  widget.onDelete();
                  Navigator.of(context).pop();
                },
              ),
              const Spacer(),
              AppButton(
                label: 'Cancel',
                primary: false,
                onPressed: () => Navigator.of(context).pop(),
              ),
              const SizedBox(width: 8),
              AppButton(
                label: 'Save',
                onPressed: () {
                  final newName = _nameController.text.trim();
                  if (newName.isEmpty) return;
                  Navigator.of(context).pop();
                  unawaited(widget.onSave(newName, _updateWithCurrentBands));
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SpatialAudioCard extends StatelessWidget {
  const _SpatialAudioCard({
    required this.connected,
    required this.toggle,
    required this.mode,
    required this.musicMode,
    required this.controller,
  });

  final bool connected;
  final ToggleSetting? toggle;
  final SelectSetting? mode;
  final SelectSetting? musicMode;
  final AppController controller;

  IconData _modeIcon(String id) {
    final k = id.toLowerCase();
    if (k.contains('movie') || k.contains('cinema')) return Icons.movie_rounded;
    if (k.contains('gam')) return Icons.sports_esports_rounded;
    return Icons.music_note_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final enabled = toggle?.value ?? true;

    return AppDisabledOverlay(
      enabled: connected,
      child: AppCard(
        padding: const EdgeInsets.all(18),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppRow(
                leading: const AppIconBadge(icon: Icons.surround_sound_rounded),
                title: 'Spatial Audio',
                onTap: toggle == null
                    ? null
                    : () => controller.updateSetting(
                          'spatialAudio',
                          encodeSettingValue('bool', !toggle!.value),
                        ),
                trailing: toggle == null
                    ? null
                    : AppSwitch(
                        value: toggle!.value,
                        onChanged: (v) => controller.updateSetting(
                          'spatialAudio',
                          encodeSettingValue('bool', v),
                        ),
                      ),
              ),
              if (mode != null && mode!.select.options.isNotEmpty) ...[
                const SizedBox(height: 14),
                AppDisabledOverlay(
                  enabled: enabled,
                  child: M3ESegmentedRow(
                    outerRadius: 18,
                    innerRadius: 6,
                    gap: 3,
                    selectedRadius: 18,
                    pressedScale: 0.96,
                    color: cs.surfaceContainerHigh,
                    selectedColor: cs.primary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 12,
                    ),
                    isSelected: (i) =>
                        enabled && mode!.value == mode!.select.options[i],
                    onTap: (idx) => controller.updateSetting(
                      'spatialAudioMode',
                      encodeSettingValue('string', mode!.select.options[idx]),
                    ),
                    children: [
                      for (var i = 0; i < mode!.select.options.length; i++)
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _modeIcon(mode!.select.options[i]),
                              size: 20,
                              color: enabled &&
                                      mode!.value == mode!.select.options[i]
                                  ? cs.onPrimary
                                  : cs.onSurfaceVariant,
                            ),
                            const SizedBox(height: 5),
                            Text(
                              mode!.select.labelAt(i),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: tt.labelMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: enabled &&
                                        mode!.value == mode!.select.options[i]
                                    ? cs.onPrimary
                                    : cs.onSurface,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ],
              if (musicMode != null &&
                  musicMode!.select.options.isNotEmpty) ...[
                const SizedBox(height: 12),
                AppDisabledOverlay(
                  enabled: enabled,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Head Tracking',
                        style:
                            tt.labelLarge?.copyWith(color: cs.onSurfaceVariant),
                      ),
                      const SizedBox(height: 6),
                      AppSegmentedSwitch<String>(
                        value: musicMode!.value,
                        segments: [
                          for (var i = 0;
                              i < musicMode!.select.options.length;
                              i++)
                            (
                              value: musicMode!.select.options[i],
                              label: musicMode!.select.labelAt(i),
                              icon: null,
                            ),
                        ],
                        onChanged: (v) => controller.updateSetting(
                          'spatialAudioMusicMode',
                          encodeSettingValue('string', v),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _VerticalBandControl extends StatelessWidget {
  const _VerticalBandControl({
    required this.freqHz,
    required this.value,
    required this.min,
    required this.max,
    required this.scale,
    required this.readOnly,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final int freqHz;
  final int value;
  final int min;
  final int max;
  final double scale;
  final bool readOnly;
  final ValueChanged<int> onChanged;
  final ValueChanged<int> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final db = value / scale;
    final dbText = '${db > 0 ? '+' : ''}${db.toStringAsFixed(1)}';
    final freqText = freqHz >= 1000
        ? '${(freqHz / 1000).toStringAsFixed(freqHz % 1000 == 0 ? 0 : 1)}k'
        : '$freqHz';

    return Column(
      children: [
        Text(
          dbText,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: value == 0 ? cs.onSurfaceVariant : cs.primary,
          ),
        ),
        const SizedBox(height: 4),
        Expanded(
          child: M3ESlider(
            orientation: Axis.vertical,
            value: value.toDouble().clamp(min.toDouble(), max.toDouble()),
            min: min.toDouble(),
            max: max.toDouble(),
            enabled: !readOnly,
            decoration: M3ESliderDecoration(
              trackHeight: 5,
              trackCornerRadius: 99,
              thumbWidth: 14,
              thumbHeight: 14,
              colors: appSliderColors(cs),
            ),
            onChanged: readOnly ? null : (v) => onChanged(v.round()),
            onChangeEnd: readOnly ? null : (v) => onChangeEnd(v.round()),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          freqText,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: cs.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class EqCurvePainter extends CustomPainter {
  const EqCurvePainter({
    required this.values,
    required this.min,
    required this.max,
    required this.lineColor,
    required this.fillColor,
    required this.gridColor,
    required this.nodeFill,
    this.showNodes = true,
  });

  final List<int> values;
  final int min;
  final int max;
  final Color lineColor;
  final Color fillColor;
  final Color gridColor;
  final Color nodeFill;
  final bool showNodes;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;

    if (showNodes) {
      final gridPaint = Paint()
        ..color = gridColor
        ..strokeWidth = 1;
      for (final frac in [0.25, 0.5, 0.75]) {
        final y = size.height * frac;
        canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
      }
    }

    final padX = showNodes ? 10.0 : 4.0;
    final padY = showNodes ? 12.0 : 4.0;
    final usableW = (size.width - padX * 2).clamp(1.0, double.infinity);
    final usableH = (size.height - padY * 2).clamp(1.0, double.infinity);
    final span = (max - min).toDouble();

    final pts = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final t = values.length == 1 ? 0.5 : i / (values.length - 1);
      final norm = span == 0 ? 0.5 : (values[i] - min) / span;
      pts.add(Offset(
        padX + t * usableW,
        padY + (1.0 - norm.clamp(0.0, 1.0)) * usableH,
      ));
    }

    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i < pts.length - 1; i++) {
      final midX = (pts[i].dx + pts[i + 1].dx) / 2;
      path.cubicTo(
        midX,
        pts[i].dy,
        midX,
        pts[i + 1].dy,
        pts[i + 1].dx,
        pts[i + 1].dy,
      );
    }

    final area = Path.from(path)
      ..lineTo(pts.last.dx, size.height)
      ..lineTo(pts.first.dx, size.height)
      ..close();
    canvas.drawPath(area, Paint()..color = fillColor);

    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = showNodes ? 2.8 : 2.0
        ..strokeCap = StrokeCap.round,
    );

    if (showNodes) {
      final outer = Paint()..color = lineColor;
      final inner = Paint()..color = nodeFill;
      for (final pt in pts) {
        canvas.drawCircle(pt, 4.5, outer);
        canvas.drawCircle(pt, 2.0, inner);
      }
    }
  }

  @override
  bool shouldRepaint(EqCurvePainter old) =>
      !listEquals(old.values, values) ||
      old.min != min ||
      old.max != max ||
      old.lineColor != lineColor ||
      old.fillColor != fillColor ||
      old.gridColor != gridColor ||
      old.nodeFill != nodeFill ||
      old.showNodes != showNodes;
}
