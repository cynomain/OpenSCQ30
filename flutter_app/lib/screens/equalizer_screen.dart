import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3e_core/m3e_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/android_rfcomm_channel.dart';
import '../data/eq_import_parser.dart';
import '../data/local_backup.dart';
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

/// Shifts bands down so the highest band sits at 0 dB (prevents clipping).
List<int> normalizeEqBands(
  List<int> bands, {
  required int min,
  required int max,
}) {
  if (bands.isEmpty) return bands;
  var peak = bands.first;
  for (final v in bands) {
    if (v > peak) peak = v;
  }
  if (peak <= 0) return List<int>.of(bands);
  return applyArtificialPreamp(bands, -peak, min: min, max: max);
}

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
  final List<List<int>> _undoStack = [];
  List<int>? _bypassSavedBands;
  List<int>? _bypassSavedPreampBase;
  int _bypassSavedPreampOffset = 0;
  List<int>? _dragStartBands;
  String? _editingProfileName;

  static String _preampOffsetKey(String mac) => 'eq_preamp_offset_$mac';
  static String _preampBaseKey(String mac) => 'eq_preamp_base_$mac';

  bool get _isBypassed => _bypassSavedBands != null;

  void _pushUndo(List<int> snapshot) {
    if (snapshot.isEmpty) return;
    if (_undoStack.isNotEmpty && listEquals(_undoStack.last, snapshot)) return;
    _undoStack.add(List<int>.of(snapshot));
    if (_undoStack.length > 20) {
      _undoStack.removeAt(0);
    }
  }

  void _clearBypass() {
    _bypassSavedBands = null;
    _bypassSavedPreampBase = null;
    _bypassSavedPreampOffset = 0;
  }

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
        _undoStack.clear();
        _clearBypass();
        _editingProfileName = null;
        unawaited(_loadPreampFor(device.macAddress, eq));
      } else if (!listEquals(_lastBackendBands, eq.values)) {
        final echoedDraft = listEquals(_draftBands, eq.values);
        _lastBackendBands = List<int>.of(eq.values);
        _draftBands = null;
        if (!echoedDraft) {
          _clearBypass();
          _resetPreamp(mac: device.macAddress);
        }
      }
    } else {
      _lastBackendBands = null;
      _draftBands = null;
      _preampBaseBands = null;
      _preampOffset = 0;
      _undoStack.clear();
      _clearBypass();
      _editingProfileName = null;
    }

    if (customSetting is ModifiableSelectSetting) {
      if (customSetting.value != null) {
        _editingProfileName = customSetting.value;
      } else if (_editingProfileName != null &&
          !customSetting.select.options.contains(_editingProfileName)) {
        _editingProfileName = null;
      }
    } else {
      _editingProfileName = null;
    }
    if (presetSetting is PresetEqSelectSetting && presetSetting.value != null) {
      _editingProfileName = null;
    }

    final bands = eq is EqualizerSetting
        ? (_draftBands != null && _draftBands!.length == eq.values.length
            ? _draftBands!
            : eq.values)
        : const <int>[];

    final isModifiedCustom = customSetting is ModifiableSelectSetting &&
        customSetting.value == null &&
        _editingProfileName != null &&
        !_isBypassed;
    final isUnsavedCustom = customSetting is ModifiableSelectSetting &&
        customSetting.value == null &&
        (presetSetting is! PresetEqSelectSetting ||
            presetSetting.value == null) &&
        !_isBypassed;

    final activeProfileName = presetSetting is PresetEqSelectSetting &&
            presetSetting.value != null
        ? presetSetting.select.labelFor(presetSetting.value!)
        : customSetting is ModifiableSelectSetting &&
                customSetting.value != null
            ? customSetting.select.labelFor(customSetting.value!)
            : isModifiedCustom
                ? customSetting.select.labelFor(_editingProfileName!)
                : 'Custom Curve';

    void commitBands(List<int> nextBands, {bool recordUndo = true}) {
      if (recordUndo) _pushUndo(bands);
      setState(() {
        _clearBypass();
        _draftBands = nextBands;
        _resetPreamp(mac: device.macAddress);
      });
      widget.controller.updateSetting(
        'volumeAdjustments',
        encodeSettingValue('i16Vec', nextBands),
      );
    }

    void updateBandFromCurve(Offset localPos, Size size, EqualizerSetting eqs) {
      if (bands.isEmpty || size.width <= 0 || size.height <= 0) return;
      const padX = 10.0;
      const padY = 12.0;
      final usableW = (size.width - padX * 2).clamp(1.0, double.infinity);
      final usableH = (size.height - padY * 2).clamp(1.0, double.infinity);
      final normX = ((localPos.dx - padX) / usableW).clamp(0.0, 1.0);
      final idx = bands.length == 1
          ? 0
          : (normX * (bands.length - 1)).round().clamp(0, bands.length - 1);
      final normY = 1.0 - ((localPos.dy - padY) / usableH).clamp(0.0, 1.0);
      final val = (eqs.spec.min + normY * (eqs.spec.max - eqs.spec.min))
          .round()
          .clamp(eqs.spec.min, eqs.spec.max);
      if (bands[idx] == val) return;
      final updated = List<int>.of(bands);
      updated[idx] = val;
      setState(() {
        _clearBypass();
        _draftBands = updated;
        _resetPreamp(mac: device.macAddress);
      });
    }

    final hasPositiveBand = bands.any((v) => v > 0);
    final isFlat = bands.every((v) => v == 0);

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
                          _isBypassed
                              ? '$activeProfileName • Bypassed (Flat)'
                              : isModifiedCustom
                                  ? '$activeProfileName • Modified'
                                  : activeProfileName,
                          style: tt.bodySmall?.copyWith(
                            color: (_isBypassed || isModifiedCustom)
                                ? cs.primary
                                : cs.onSurfaceVariant,
                            fontWeight: (_isBypassed || isModifiedCustom)
                                ? FontWeight.w600
                                : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton.filledTonal(
                    tooltip: 'Share EQ',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.share_rounded, size: 18),
                    onPressed: () => _showShareEqSheet(
                      context,
                      eq: eq,
                      bands: _bypassSavedBands ?? bands,
                      name: activeProfileName,
                      preampDb: (_isBypassed
                              ? _bypassSavedPreampOffset
                              : _preampOffset) /
                          eq.spec.scale,
                    ),
                  ),
                ],
              ),
              if (!eq.readOnly) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (isModifiedCustom)
                      ActionChip(
                        avatar: Icon(
                          Icons.save_rounded,
                          size: 16,
                          color: cs.onPrimaryContainer,
                        ),
                        backgroundColor: cs.primaryContainer,
                        label: Text(
                          'Save',
                          style: TextStyle(
                            color: cs.onPrimaryContainer,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          final target = _editingProfileName!;
                          widget.controller.updateSetting(
                            'customEqualizerProfile',
                            encodeSettingValue('modifiableSelectCommand', {
                              'type': 'add',
                              'name': target,
                            }),
                          );
                          showAppSnackBar(context, 'Updated "$target"');
                        },
                      ),
                    if (isModifiedCustom)
                      ActionChip(
                        avatar: const Icon(Icons.save_as_rounded, size: 16),
                        label: const Text('Save As'),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _showSaveCustomProfileSheet(
                          context,
                          initialName: '$activeProfileName Copy',
                        ),
                      )
                    else if (isUnsavedCustom)
                      ActionChip(
                        avatar: Icon(
                          Icons.save_rounded,
                          size: 16,
                          color: cs.onPrimaryContainer,
                        ),
                        backgroundColor: cs.primaryContainer,
                        label: Text(
                          'Save',
                          style: TextStyle(
                            color: cs.onPrimaryContainer,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _showSaveCustomProfileSheet(context),
                      ),
                    ActionChip(
                      avatar: const Icon(Icons.undo_rounded, size: 16),
                      label: const Text('Undo'),
                      visualDensity: VisualDensity.compact,
                      onPressed: _undoStack.isEmpty
                          ? null
                          : () {
                              final prev = _undoStack.removeLast();
                              commitBands(prev, recordUndo: false);
                            },
                    ),
                    FilterChip(
                      avatar: Icon(
                        _isBypassed
                            ? Icons.hearing_disabled_rounded
                            : Icons.compare_arrows_rounded,
                        size: 16,
                      ),
                      label: Text(_isBypassed ? 'Bypassed' : 'A/B Flat'),
                      selected: _isBypassed,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      onSelected: (bypass) {
                        if (bypass) {
                          if (isFlat) return;
                          final flat = List<int>.filled(bands.length, 0);
                          setState(() {
                            _bypassSavedBands = List<int>.of(bands);
                            _bypassSavedPreampBase = _preampBaseBands != null
                                ? List<int>.of(_preampBaseBands!)
                                : null;
                            _bypassSavedPreampOffset = _preampOffset;
                            _draftBands = flat;
                          });
                          widget.controller.updateSetting(
                            'volumeAdjustments',
                            encodeSettingValue('i16Vec', flat),
                          );
                        } else {
                          final saved = _bypassSavedBands;
                          if (saved == null) return;
                          final savedBase = _bypassSavedPreampBase;
                          final savedOffset = _bypassSavedPreampOffset;
                          setState(() {
                            _clearBypass();
                            _draftBands = saved;
                            _preampBaseBands = savedBase;
                            _preampOffset = savedOffset;
                          });
                          widget.controller.updateSetting(
                            'volumeAdjustments',
                            encodeSettingValue('i16Vec', saved),
                          );
                        }
                      },
                    ),
                    if (hasPositiveBand)
                      ActionChip(
                        avatar: const Icon(
                          Icons.vertical_align_top_rounded,
                          size: 16,
                        ),
                        label: const Text('Normalize'),
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          final norm = normalizeEqBands(
                            bands,
                            min: eq.spec.min,
                            max: eq.spec.max,
                          );
                          commitBands(norm);
                        },
                      ),
                    ActionChip(
                      avatar: const Icon(
                        Icons.horizontal_rule_rounded,
                        size: 16,
                      ),
                      label: const Text('Flatten'),
                      visualDensity: VisualDensity.compact,
                      onPressed: isFlat
                          ? null
                          : () => commitBands(
                                List<int>.filled(bands.length, 0),
                              ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              SizedBox(
                height: 140,
                width: double.infinity,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final size = constraints.biggest;
                    final curve = CustomPaint(
                      painter: EqCurvePainter(
                        values: bands,
                        min: eq.spec.min,
                        max: eq.spec.max,
                        lineColor: _isBypassed
                            ? cs.onSurfaceVariant.withValues(alpha: 0.5)
                            : cs.primary,
                        fillColor: (_isBypassed
                                ? cs.onSurfaceVariant
                                : cs.primary)
                            .withValues(alpha: 0.16),
                        gridColor: cs.outlineVariant.withValues(alpha: 0.35),
                        nodeFill: cs.surface,
                      ),
                    );
                    if (eq.readOnly) return curve;
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanDown: (d) {
                        _dragStartBands = List<int>.of(bands);
                        updateBandFromCurve(d.localPosition, size, eq);
                      },
                      onPanUpdate: (d) =>
                          updateBandFromCurve(d.localPosition, size, eq),
                      onPanEnd: (_) {
                        final start = _dragStartBands;
                        _dragStartBands = null;
                        if (start != null && !listEquals(start, bands)) {
                          _pushUndo(start);
                        }
                        widget.controller.updateSetting(
                          'volumeAdjustments',
                          encodeSettingValue('i16Vec', bands),
                        );
                      },
                      child: curve,
                    );
                  },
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
                          onReset: eq.readOnly || bands[i] == 0
                              ? null
                              : () {
                                  HapticFeedback.selectionClick();
                                  final updated = List<int>.from(bands);
                                  updated[i] = 0;
                                  commitBands(updated);
                                },
                          onExactEdit: eq.readOnly
                              ? null
                              : () => _showExactDbSheet(
                                    context,
                                    freqHz: i < eq.spec.bandHz.length
                                        ? eq.spec.bandHz[i]
                                        : (i + 1) * 100,
                                    currentValue: bands[i],
                                    spec: eq.spec,
                                    onApply: (nextVal) {
                                      final updated = List<int>.from(bands);
                                      updated[i] = nextVal;
                                      commitBands(updated);
                                    },
                                  ),
                          onChanged: (nextVal) {
                            _dragStartBands ??= List<int>.of(bands);
                            final prevVal = bands[i];
                            if (_crossedZero(prevVal, nextVal)) {
                              HapticFeedback.selectionClick();
                            }
                            final updated = List<int>.from(bands);
                            updated[i] = nextVal;
                            setState(() {
                              _clearBypass();
                              _draftBands = updated;
                              _resetPreamp();
                            });
                          },
                          onChangeEnd: (nextVal) {
                            final start = _dragStartBands;
                            _dragStartBands = null;
                            if (start != null) _pushUndo(start);
                            final updated = List<int>.from(bands);
                            updated[i] = nextVal;
                            setState(() {
                              _clearBypass();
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
                          if (_crossedZero(_preampOffset, offset)) {
                            HapticFeedback.selectionClick();
                          }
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
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (eq is EqualizerSetting)
                                  IconButton(
                                    tooltip: 'Share profile',
                                    icon: Icon(
                                      Icons.share_rounded,
                                      size: 19,
                                      color: cs.onSurfaceVariant,
                                    ),
                                    onPressed: () async {
                                      if (!isSelected) {
                                        setState(() {
                                          _draftBands = null;
                                          _resetPreamp(mac: device.macAddress);
                                        });
                                        await widget.controller.updateSetting(
                                          'customEqualizerProfile',
                                          encodeSettingValue(
                                              'string', optionId),
                                        );
                                      }
                                      if (!context.mounted) return;
                                      final latestEq = widget
                                          .controller.activeDevice
                                          ?.setting('volumeAdjustments');
                                      if (latestEq is EqualizerSetting) {
                                        _showShareEqSheet(
                                          context,
                                          eq: latestEq,
                                          bands: latestEq.values,
                                          name: label,
                                        );
                                      }
                                    },
                                  ),
                                IconButton(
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
                              ],
                            ),
                          );
                        },
                      ),
                  ],
                ),
        ),
      ],
    ];

    void toggleBypassShortcut() {
      if (eq is! EqualizerSetting || eq.readOnly || isTextInputFocused()) return;
      if (_isBypassed) {
        final saved = _bypassSavedBands;
        if (saved == null) return;
        final savedBase = _bypassSavedPreampBase;
        final savedOffset = _bypassSavedPreampOffset;
        setState(() {
          _clearBypass();
          _draftBands = saved;
          _preampBaseBands = savedBase;
          _preampOffset = savedOffset;
        });
        widget.controller.updateSetting(
          'volumeAdjustments',
          encodeSettingValue('i16Vec', saved),
        );
      } else if (!isFlat) {
        final flat = List<int>.filled(bands.length, 0);
        setState(() {
          _bypassSavedBands = List<int>.of(bands);
          _bypassSavedPreampBase = _preampBaseBands != null
              ? List<int>.of(_preampBaseBands!)
              : null;
          _bypassSavedPreampOffset = _preampOffset;
          _draftBands = flat;
        });
        widget.controller.updateSetting(
          'volumeAdjustments',
          encodeSettingValue('i16Vec', flat),
        );
      }
    }

    void undoShortcut() {
      if (eq is! EqualizerSetting ||
          eq.readOnly ||
          _undoStack.isEmpty ||
          isTextInputFocused()) {
        return;
      }
      final prev = _undoStack.removeLast();
      commitBands(prev, recordUndo: false);
    }

    final body = widget.embedded
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: sections,
          )
        : Scaffold(
            appBar: AppBar(title: const Text('Sound Effects')),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: sections,
            ),
          );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true):
            undoShortcut,
        const SingleActivator(LogicalKeyboardKey.keyZ, meta: true):
            undoShortcut,
        const SingleActivator(LogicalKeyboardKey.space): toggleBypassShortcut,
      },
      child: body,
    );
  }

  static bool _crossedZero(int prev, int next) =>
      prev != next &&
      ((prev < 0 && next >= 0) ||
          (prev > 0 && next <= 0) ||
          (prev != 0 && next == 0));

  void _showExactDbSheet(
    BuildContext context, {
    required int freqHz,
    required int currentValue,
    required EqualizerSpec spec,
    required ValueChanged<int> onApply,
  }) {
    showAppSheet<void>(
      context: context,
      builder: (ctx) => _ExactDbSheetBody(
        freqHz: freqHz,
        currentValue: currentValue,
        spec: spec,
        onApply: onApply,
      ),
    );
  }

  void _showSaveCustomProfileSheet(
    BuildContext context, {
    String? initialName,
  }) {
    showAppSheet<void>(
      context: context,
      builder: (ctx) => _SaveCustomProfileSheetBody(
        initialName: initialName,
        onSave: (name) {
          setState(() => _editingProfileName = name);
          widget.controller.updateSetting(
            'customEqualizerProfile',
            encodeSettingValue('modifiableSelectCommand', {
              'type': 'add',
              'name': name,
            }),
          );
          showAppSnackBar(context, 'Saved profile "$name"');
        },
      ),
    );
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

  void _showShareEqSheet(
    BuildContext context, {
    required EqualizerSetting eq,
    required List<int> bands,
    required String name,
    double preampDb = 0.0,
  }) {
    final payload = SharedEqPayload(
      name: name,
      bandHz: eq.spec.bandHz,
      dbValues: [for (final v in bands) v / eq.spec.scale],
      preampDb: preampDb,
    );
    final shareUri = payload.encodeUri();
    final jsonExport = ParsedEqProfile.encodeOpenScq30Json(
      [
        ParsedEqProfile(
          name: name,
          dbValues: payload.dbValues,
          formatLabel: 'OpenSCQ30 JSON',
        ),
      ],
      eq.spec,
    );
    final graphicEqExport = ParsedEqProfile.encodeGraphicEq(bands, eq.spec);
    final csvExport = ParsedEqProfile.encodeCsv(bands, eq.spec);

    showAppSheet<void>(
      context: context,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        final tt = Theme.of(ctx).textTheme;
        var status = '';
        return StatefulBuilder(
          builder: (context, setModalState) => SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Share EQ • $name',
                  style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  'Scan with another device camera to open in OpenSC, or copy/share in your preferred format.',
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 14),
                QrCodeCard(data: shareUri, size: 204),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    shareUri,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontFamily: 'monospace',
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
                if (status.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    status,
                    textAlign: TextAlign.center,
                    style: tt.labelMedium?.copyWith(
                      color: cs.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  children: [
                    if (AndroidRfcommChannel.isSupported)
                      AppButton(
                        label: 'Share',
                        icon: Icons.share_rounded,
                        onPressed: () async {
                          await AndroidRfcommChannel.shareText(
                            shareUri,
                            subject: 'OpenSC EQ: $name',
                          );
                        },
                      ),
                    AppButton(
                      label: 'Copy Code',
                      icon: Icons.copy_rounded,
                      primary: !AndroidRfcommChannel.isSupported,
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: shareUri));
                        setModalState(() => status = 'Share code copied');
                      },
                    ),
                    AppButton(
                      label: 'GraphicEQ',
                      icon: Icons.graphic_eq_rounded,
                      primary: false,
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: graphicEqExport));
                        setModalState(
                          () => status = 'Wavelet / AutoEQ GraphicEQ copied',
                        );
                      },
                    ),
                    AppButton(
                      label: 'CSV',
                      icon: Icons.table_rows_rounded,
                      primary: false,
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: csvExport));
                        setModalState(() => status = 'CSV dB values copied');
                      },
                    ),
                    AppButton(
                      label: 'Copy JSON',
                      icon: Icons.data_object_rounded,
                      primary: false,
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: jsonExport));
                        setModalState(() => status = 'OpenSCQ30 JSON copied');
                      },
                    ),
                    AppButton(
                      label: 'Save File',
                      icon: Icons.save_alt_rounded,
                      primary: false,
                      onPressed: () async {
                        final safeName = name
                            .replaceAll(RegExp(r'[^a-zA-Z0-9_\-]+'), '_')
                            .toLowerCase();
                        final saved = await saveTextFile(
                          fileName: '${safeName.isEmpty ? 'eq' : safeName}.json',
                          content: jsonExport,
                          dialogTitle: 'Save EQ Profile',
                        );
                        if (saved) {
                          setModalState(() => status = 'Saved to file');
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showImportExportSheet(
      BuildContext context, DeviceStateSnapshot device) {
    final initialEq = device.setting('volumeAdjustments');
    if (initialEq is! EqualizerSetting) return;
    final initialExportSelect =
        device.setting('exportCustomEqualizerProfiles');
    if (initialExportSelect is MultiSelectSetting &&
        initialExportSelect.values.isEmpty &&
        initialExportSelect.select.options.isNotEmpty) {
      unawaited(widget.controller.updateSetting(
        'exportCustomEqualizerProfiles',
        encodeSettingValue('stringVec', initialExportSelect.select.options),
      ));
    }

    final importController = TextEditingController();
    final nameController = TextEditingController(text: 'Imported EQ');
    var feedback = '';

    showAppSheet<void>(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final liveDevice = widget.controller.activeDevice ?? device;
          final eq = liveDevice.setting('volumeAdjustments');
          if (eq is! EqualizerSetting) return const SizedBox.shrink();
          final exportSelect =
              liveDevice.setting('exportCustomEqualizerProfiles');
          final exportSetting =
              liveDevice.setting('exportCustomEqualizerProfilesOutput');
          final exportText =
              exportSetting is InformationSetting ? exportSetting.value : '';
          final hasExportableProfiles =
              exportText.isNotEmpty && exportText.trim() != '[]';
          final hasNativeImport =
              liveDevice.setting('importCustomEqualizerProfiles') != null;

          return StatefulBuilder(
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
                      style:
                          tt.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    if (exportSelect is MultiSelectSetting &&
                        exportSelect.select.options.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Export Custom Profiles',
                        style:
                            tt.labelLarge?.copyWith(color: cs.onSurfaceVariant),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (var i = 0;
                              i < exportSelect.select.options.length;
                              i++)
                            Builder(
                              builder: (context) {
                                final opt = exportSelect.select.options[i];
                                final selected =
                                    exportSelect.values.contains(opt);
                                return FilterChip(
                                  label: Text(exportSelect.select.labelAt(i)),
                                  selected: selected,
                                  visualDensity: VisualDensity.compact,
                                  onSelected: (on) {
                                    final next =
                                        List<String>.of(exportSelect.values);
                                    if (on) {
                                      if (!next.contains(opt)) next.add(opt);
                                    } else {
                                      next.remove(opt);
                                    }
                                    widget.controller.updateSetting(
                                      'exportCustomEqualizerProfiles',
                                      encodeSettingValue('stringVec', next),
                                    );
                                  },
                                );
                              },
                            ),
                        ],
                      ),
                    ],
                    if (hasExportableProfiles) ...[
                      const SizedBox(height: 8),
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
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          AppButton(
                            label: 'Copy',
                            icon: Icons.copy_rounded,
                            primary: false,
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(text: exportText),
                              );
                              setModalState(
                                () => feedback = 'Exported JSON copied',
                              );
                            },
                          ),
                          AppButton(
                            label: 'Save File',
                            icon: Icons.save_alt_rounded,
                            primary: false,
                            onPressed: () async {
                              final saved = await saveTextFile(
                                fileName: 'opensc-eq-profiles.json',
                                content: exportText,
                                dialogTitle: 'Export EQ Profiles',
                              );
                              if (saved) {
                                setModalState(
                                  () => feedback = 'Exported profiles saved',
                                );
                              }
                            },
                          ),
                          if (AndroidRfcommChannel.isSupported)
                            AppButton(
                              label: 'Share',
                              icon: Icons.share_rounded,
                              primary: false,
                              onPressed: () => AndroidRfcommChannel.shareText(
                                exportText,
                                subject: 'OpenSC EQ Profiles',
                              ),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Import EQ',
                            style: tt.labelLarge
                                ?.copyWith(color: cs.onSurfaceVariant),
                          ),
                        ),
                        AppButton(
                          label: 'From File',
                          icon: Icons.folder_open_rounded,
                          primary: false,
                          onPressed: () async {
                            final picked = await pickTextFile(
                              dialogTitle: 'Import EQ File',
                              allowedExtensions: const [
                                'txt',
                                'json',
                                'csv',
                                'eq',
                              ],
                            );
                            if (picked == null) return;
                            final stem = picked.name
                                .replaceFirst(RegExp(r'\.[^.]+$'), '')
                                .trim();
                            setModalState(() {
                              importController.text = picked.content;
                              if (stem.isNotEmpty) {
                                nameController.text = stem;
                              }
                              feedback = 'Loaded ${picked.name}';
                            });
                          },
                        ),
                        const SizedBox(width: 6),
                        AppButton(
                          label: 'Paste',
                          icon: Icons.content_paste_rounded,
                          primary: false,
                          onPressed: () async {
                            final clip =
                                await Clipboard.getData(Clipboard.kTextPlain);
                            final text = clip?.text;
                            if (text != null && text.trim().isNotEmpty) {
                              setModalState(() {
                                importController.text = text;
                                feedback = 'Pasted from clipboard';
                              });
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Supports AutoEQ / Wavelet GraphicEQ, EqualizerAPO Parametric, Poweramp JSON, OpenSCQ30 JSON, OpenSC share links, or CSV',
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                    const SizedBox(height: 8),
                    AppTextField(
                      controller: importController,
                      maxLines: 4,
                      monospace: true,
                      hintText:
                          'GraphicEQ: 25 -1.2; 100 2.0; ...  or  opensc://v1/...',
                      onChanged: (_) => setModalState(() {}),
                    ),
                    if (feedback.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        feedback,
                        style: tt.labelSmall?.copyWith(
                          color: cs.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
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
                                  gridColor: cs.outlineVariant
                                      .withValues(alpha: 0.25),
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
                              _pushUndo(eq.values);
                              setState(() {
                                _clearBypass();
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
                              final encoded =
                                  ParsedEqProfile.encodeOpenScq30Json(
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
          );
        },
      ),
    ).whenComplete(() {
      importController.dispose();
      nameController.dispose();
    });
  }
}

class _SaveCustomProfileSheetBody extends StatefulWidget {
  const _SaveCustomProfileSheetBody({
    this.initialName,
    required this.onSave,
  });

  final String? initialName;
  final ValueChanged<String> onSave;

  @override
  State<_SaveCustomProfileSheetBody> createState() =>
      _SaveCustomProfileSheetBodyState();
}

class _SaveCustomProfileSheetBodyState
    extends State<_SaveCustomProfileSheetBody> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initialName ?? '');

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.initialName != null
              ? 'Save Profile As'
              : 'Save Custom EQ Profile',
          style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 12),
        AppTextField(
          controller: _ctrl,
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
              onPressed: () => Navigator.of(context).pop(),
            ),
            const SizedBox(width: 10),
            AppButton(
              label: 'Save Profile',
              onPressed: () {
                final name = _ctrl.text.trim();
                if (name.isNotEmpty) {
                  widget.onSave(name);
                }
                Navigator.of(context).pop();
              },
            ),
          ],
        ),
      ],
    );
  }
}

class _ExactDbSheetBody extends StatefulWidget {
  const _ExactDbSheetBody({
    required this.freqHz,
    required this.currentValue,
    required this.spec,
    required this.onApply,
  });

  final int freqHz;
  final int currentValue;
  final EqualizerSpec spec;
  final ValueChanged<int> onApply;

  @override
  State<_ExactDbSheetBody> createState() => _ExactDbSheetBodyState();
}

class _ExactDbSheetBodyState extends State<_ExactDbSheetBody> {
  late final TextEditingController _ctrl = TextEditingController(
    text: (widget.currentValue / widget.spec.scale)
        .toStringAsFixed(widget.spec.fractionDigits.clamp(0, 2)),
  );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final freqLabel = widget.freqHz >= 1000
        ? '${(widget.freqHz / 1000).toStringAsFixed(widget.freqHz % 1000 == 0 ? 0 : 1)} kHz'
        : '${widget.freqHz} Hz';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Set $freqLabel Gain',
          style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          'Range: ${widget.spec.minDb.toStringAsFixed(1)} to +${widget.spec.maxDb.toStringAsFixed(1)} dB',
          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        AppTextField(
          controller: _ctrl,
          hintText: '0.0',
          autofocus: true,
          monospace: true,
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            AppButton(
              label: 'Cancel',
              primary: false,
              onPressed: () => Navigator.of(context).pop(),
            ),
            const SizedBox(width: 8),
            AppButton(
              label: 'Apply',
              onPressed: () {
                final parsed = double.tryParse(_ctrl.text.trim());
                if (parsed != null && parsed.isFinite) {
                  final scaled = (parsed.clamp(
                            widget.spec.minDb,
                            widget.spec.maxDb,
                          ) *
                          widget.spec.scale)
                      .round()
                      .clamp(widget.spec.min, widget.spec.max);
                  widget.onApply(scaled);
                }
                Navigator.of(context).pop();
              },
            ),
          ],
        ),
      ],
    );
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
    this.onReset,
    this.onExactEdit,
  });

  final int freqHz;
  final int value;
  final int min;
  final int max;
  final double scale;
  final bool readOnly;
  final ValueChanged<int> onChanged;
  final ValueChanged<int> onChangeEnd;
  final VoidCallback? onReset;
  final VoidCallback? onExactEdit;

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
        GestureDetector(
          onTap: onReset,
          onLongPress: onExactEdit,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            decoration: BoxDecoration(
              color: onReset == null
                  ? Colors.transparent
                  : cs.primaryContainer.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              dbText,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: value == 0 ? cs.onSurfaceVariant : cs.primary,
              ),
            ),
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
