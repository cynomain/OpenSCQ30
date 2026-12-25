import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Icons;

import '../models/openscq30_models.dart';
import '../state/app_controller.dart';
import '../theme/ui_kit.dart';

class EqualizerScreen extends StatefulWidget {
  const EqualizerScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<EqualizerScreen> createState() => _EqualizerScreenState();
}

class _EqualizerScreenState extends State<EqualizerScreen> {
  List<int>? _draftBands;

  @override
  void didUpdateWidget(covariant EqualizerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _draftBands = null;
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final device = widget.controller.activeDevice;
    if (device == null) {
      return Center(
        child: Text(
          'Connect a device to tune its Equalizer.',
          style: TextStyle(color: p.onSurfaceVariant),
        ),
      );
    }

    final eq = device.setting('volumeAdjustments');
    final presetSetting = device.setting('presetEqualizerProfile');
    final customSetting = device.setting('customEqualizerProfile');

    if (eq is! EqualizerSetting) {
      return Center(
        child: Text(
          '${device.modelName} does not expose an equalizer.',
          style: TextStyle(color: p.onSurfaceVariant),
        ),
      );
    }

    final bands = _draftBands != null && _draftBands!.length == eq.values.length
        ? _draftBands!
        : eq.values;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        AppCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.graphic_eq_rounded, size: 20, color: p.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Frequency Response',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: p.onSurface,
                          ),
                        ),
                        Text(
                          presetSetting is PresetEqSelectSetting &&
                                  presetSetting.value != null
                              ? presetSetting.select
                                  .labelFor(presetSetting.value!)
                              : 'Custom Curve',
                          style: TextStyle(
                            fontSize: 12,
                            color: p.onSurfaceVariant,
                          ),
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
                        setState(() => _draftBands = flat);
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
                height: 150,
                width: double.infinity,
                child: CustomPaint(
                  painter: _EqCurvePainter(
                    values: bands,
                    min: eq.spec.min,
                    max: eq.spec.max,
                    lineColor: p.primary,
                    fillColor: p.primary.withValues(alpha: 0.16),
                    gridColor: p.outlineVariant.withValues(alpha: 0.35),
                    nodeFill: p.surface,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 184,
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
                            setState(() => _draftBands = updated);
                          },
                          onChangeEnd: (nextVal) {
                            final updated = List<int>.from(bands);
                            updated[i] = nextVal;
                            setState(() => _draftBands = updated);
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
            ],
          ),
        ),
        if (presetSetting is PresetEqSelectSetting) ...[
          const AppSectionHeader(
            title: 'Soundcore Presets',
            subtitle: 'Tap a signature to apply its frequency curve',
          ),
          SizedBox(
            height: 108,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: presetSetting.select.options.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final id = presetSetting.select.options[index];
                final label = presetSetting.select.localizedOptions[index];
                final curve = index < presetSetting.presets.length
                    ? presetSetting.presets[index]
                    : const <int>[];
                final isSelected = presetSetting.value == id;
                return SizedBox(
                  width: 132,
                  child: AppCard(
                    accent: isSelected,
                    padding: const EdgeInsets.all(12),
                    onTap: () {
                      setState(() => _draftBands = null);
                      widget.controller.updateSetting(
                        'presetEqualizerProfile',
                        encodeSettingValue('optionalString', id),
                      );
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: CustomPaint(
                            size: Size.infinite,
                            painter: _EqCurvePainter(
                              values: curve.isEmpty
                                  ? const [0, 0, 0, 0]
                                  : curve,
                              min: presetSetting.spec.min,
                              max: presetSetting.spec.max,
                              lineColor: isSelected
                                  ? p.onPrimaryContainer
                                  : p.primary,
                              fillColor: (isSelected
                                      ? p.onPrimaryContainer
                                      : p.primary)
                                  .withValues(alpha: 0.14),
                              gridColor: p.outlineVariant.withValues(alpha: 0.2),
                              nodeFill: p.surface,
                              showNodes: false,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight:
                                isSelected ? FontWeight.w800 : FontWeight.w600,
                            color: isSelected
                                ? p.onPrimaryContainer
                                : p.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
        if (customSetting is ModifiableSelectSetting) ...[
          AppSectionHeader(
            title: 'Custom Profiles',
            subtitle: 'Save your tuned curve or share via JSON/CSV',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (device.setting('exportCustomEqualizerProfilesOutput') !=
                        null ||
                    device.setting('importCustomEqualizerProfiles') != null) ...[
                  AppButton(
                    label: 'Import/Export',
                    icon: Icons.import_export_rounded,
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
          if (customSetting.select.options.isEmpty)
            AppCard(
              padding: const EdgeInsets.all(16),
              child: Text(
                'No custom profiles saved yet. Adjust the bands above and tap Save.',
                style: TextStyle(fontSize: 13, color: p.onSurfaceVariant),
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < customSetting.select.options.length; i++)
                  AppChip(
                    label: customSetting.select.localizedOptions[i],
                    selected:
                        customSetting.value == customSetting.select.options[i],
                    onPressed: () {
                      setState(() => _draftBands = null);
                      widget.controller.updateSetting(
                        'customEqualizerProfile',
                        encodeSettingValue(
                            'optionalString', customSetting.select.options[i]),
                      );
                    },
                    onDeleted: () {
                      setState(() => _draftBands = null);
                      widget.controller.updateSetting(
                        'customEqualizerProfile',
                        encodeSettingValue('modifiableSelectCommand', {
                          'type': 'remove',
                          'name': customSetting.select.options[i],
                        }),
                      );
                    },
                  ),
              ],
            ),
        ],
      ],
    );
  }

  void _showSaveCustomProfileSheet(BuildContext context) {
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
              'Save Custom EQ Profile',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: p.onSurface,
              ),
            ),
            const SizedBox(height: 12),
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
    );
  }

  void _showImportExportSheet(
      BuildContext context, DeviceStateSnapshot device) {
    final exportSetting = device.setting('exportCustomEqualizerProfilesOutput');
    final exportText = exportSetting is InformationSetting
        ? exportSetting.value
        : '';
    final importController = TextEditingController();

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
                'Import / Export EQ Profiles',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: p.onSurface,
                ),
              ),
              if (exportText.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'Exported Profiles',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: p.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: p.surfaceContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    exportText,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontFamily: 'monospace',
                      color: p.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: AppButton(
                    label: 'Copy Export',
                    icon: Icons.copy_rounded,
                    primary: false,
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: exportText));
                    },
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Text(
                'Paste Profiles to Import',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: p.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: p.surfaceContainer,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.outlineVariant),
                ),
                child: EditableText(
                  controller: importController,
                  focusNode: FocusNode(),
                  maxLines: 3,
                  style: TextStyle(
                    fontSize: 12,
                    fontFamily: 'monospace',
                    color: p.onSurface,
                  ),
                  cursorColor: p.primary,
                  backgroundCursorColor: p.primaryContainer,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  AppButton(
                    label: 'Close',
                    primary: false,
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                  const SizedBox(width: 10),
                  AppButton(
                    label: 'Import',
                    icon: Icons.download_rounded,
                    onPressed: () {
                      final text = importController.text.trim();
                      if (text.isNotEmpty) {
                        widget.controller.updateSetting(
                          'importCustomEqualizerProfiles',
                          encodeSettingValue('string', text),
                        );
                      }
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
    final p = AppPalette.of(context);
    final db = value / scale;
    final dbText = '${db > 0 ? '+' : ''}${db.toStringAsFixed(1)}';
    final freqText = freqHz >= 1000
        ? '${(freqHz / 1000).toStringAsFixed(freqHz % 1000 == 0 ? 0 : 1)}k'
        : '$freqHz';
    final norm = max == min ? 0.5 : (value - min) / (max - min);

    return Column(
      children: [
        Text(
          dbText,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: value == 0 ? p.onSurfaceVariant : p.primary,
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final h = constraints.maxHeight;
              int valueFromDy(double dy) {
                final t = (1.0 - (dy / h)).clamp(0.0, 1.0);
                return (min + t * (max - min)).round();
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragUpdate: readOnly
                    ? null
                    : (d) => onChanged(valueFromDy(d.localPosition.dy)),
                onVerticalDragEnd: readOnly
                    ? null
                    : (_) => onChangeEnd(value),
                onTapDown: readOnly
                    ? null
                    : (d) => onChangeEnd(valueFromDy(d.localPosition.dy)),
                child: Center(
                  child: SizedBox(
                    width: 24,
                    height: h,
                    child: CustomPaint(
                      painter: _VerticalTrackPainter(
                        norm: norm,
                        activeColor: p.primary,
                        trackColor: p.surfaceHigh,
                        thumbColor: p.onPrimary,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        Text(
          freqText,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: p.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _VerticalTrackPainter extends CustomPainter {
  const _VerticalTrackPainter({
    required this.norm,
    required this.activeColor,
    required this.trackColor,
    required this.thumbColor,
  });

  final double norm;
  final Color activeColor;
  final Color trackColor;
  final Color thumbColor;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    const trackW = 6.0;
    const pad = 8.0;
    final top = pad;
    final bottom = size.height - pad;
    final midY = (top + bottom) / 2;
    final thumbY = bottom - (bottom - top) * norm.clamp(0.0, 1.0);

    final trackPaint = Paint()..color = trackColor;
    canvas.drawRRect(
      RRect.fromLTRBR(cx - trackW / 2, top, cx + trackW / 2, bottom,
          const Radius.circular(99)),
      trackPaint,
    );

    final activePaint = Paint()..color = activeColor;
    final fillTop = thumbY < midY ? thumbY : midY;
    final fillBottom = thumbY > midY ? thumbY : midY;
    canvas.drawRRect(
      RRect.fromLTRBR(cx - trackW / 2, fillTop, cx + trackW / 2, fillBottom,
          const Radius.circular(99)),
      activePaint,
    );

    canvas.drawCircle(Offset(cx, thumbY), 7.5, activePaint);
    canvas.drawCircle(Offset(cx, thumbY), 3.0, Paint()..color = thumbColor);
  }

  @override
  bool shouldRepaint(_VerticalTrackPainter old) =>
      old.norm != norm || old.activeColor != activeColor;
}

class _EqCurvePainter extends CustomPainter {
  const _EqCurvePainter({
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

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final frac in [0.25, 0.5, 0.75]) {
      final y = size.height * frac;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    const padX = 10.0;
    const padY = 12.0;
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
  bool shouldRepaint(_EqCurvePainter old) =>
      old.values != values || old.lineColor != lineColor;
}
