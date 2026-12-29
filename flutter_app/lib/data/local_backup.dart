import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/openscq30_models.dart';
import '../state/app_controller.dart';
import '../state/theme_controller.dart';
import 'eq_import_parser.dart';

const kOpenScUriPrefix = 'opensc://v1/';
const _kBackupVersion = 1;
const _kPreampOffsetPrefix = 'eq_preamp_offset_';
const _kPreampBasePrefix = 'eq_preamp_base_';

class SharedEqPayload {
  const SharedEqPayload({
    required this.name,
    required this.bandHz,
    required this.dbValues,
    this.preampDb = 0.0,
  });

  final String name;
  final List<int> bandHz;
  final List<double> dbValues;
  final double preampDb;

  Map<String, dynamic> toJson() => {
        'v': _kBackupVersion,
        't': 'eq',
        'n': name,
        'hz': bandHz,
        'db': [for (final v in dbValues) double.parse(v.toStringAsFixed(2))],
        if (preampDb.abs() > 1e-4) 'p': double.parse(preampDb.toStringAsFixed(2)),
      };

  String encodeUri() => _encodeCompressedUri(toJson());

  /// Converts this shared EQ into a [ParsedEqProfile] resampled to [spec].
  ParsedEqProfile toParsedProfile(EqualizerSpec spec) {
    if (bandHz.length == dbValues.length && bandHz.length >= 2) {
      // Reuse GraphicEQ log-frequency interpolation via parseEqualizerImport.
      final pairs = [
        for (var i = 0; i < bandHz.length; i++)
          '${bandHz[i]} ${(dbValues[i] + preampDb).toStringAsFixed(2)}',
      ].join('; ');
      final parsed = parseEqualizerImport(
        'GraphicEQ: $pairs',
        spec,
        defaultName: name,
      );
      if (parsed.isNotEmpty) {
        return ParsedEqProfile(
          name: name,
          dbValues: parsed.first.dbValues,
          formatLabel: 'OpenSC Share (${bandHz.length} bands)',
        );
      }
    }
    final fallback = parseEqualizerImport(
      jsonEncode([
        {
          'name': name,
          'volumeAdjustments': [for (final v in dbValues) v + preampDb],
        },
      ]),
      spec,
      defaultName: name,
    );
    if (fallback.isNotEmpty) {
      return ParsedEqProfile(
        name: name,
        dbValues: fallback.first.dbValues,
        formatLabel: 'OpenSC Share',
      );
    }
    return ParsedEqProfile(
      name: name,
      dbValues: List<double>.filled(spec.bandHz.length, 0.0),
      formatLabel: 'OpenSC Share',
    );
  }

  static SharedEqPayload? fromJson(Map<String, dynamic> map) {
    final rawDb = map['db'];
    if (rawDb is! List || rawDb.isEmpty || !rawDb.every((e) => e is num)) {
      return null;
    }
    final rawHz = map['hz'];
    final bandHz = rawHz is List && rawHz.every((e) => e is num)
        ? [for (final h in rawHz) (h as num).round()]
        : const <int>[];
    final rawName = map['n'];
    final name =
        rawName is String && rawName.trim().isNotEmpty ? rawName.trim() : 'Shared EQ';
    final preamp = map['p'] is num ? (map['p'] as num).toDouble() : 0.0;
    return SharedEqPayload(
      name: name,
      bandHz: bandHz,
      dbValues: [for (final d in rawDb) (d as num).toDouble()],
      preampDb: preamp,
    );
  }
}

class PreampBackupEntry {
  const PreampBackupEntry({required this.offset, required this.base});

  final int offset;
  final List<int> base;

  Map<String, dynamic> toJson() => {'o': offset, 'b': base};

  static PreampBackupEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final offset = raw['o'];
    final base = raw['b'];
    if (offset is! num || base is! List || !base.every((e) => e is num)) {
      return null;
    }
    return PreampBackupEntry(
      offset: offset.round(),
      base: [for (final v in base) (v as num).round()],
    );
  }
}

class LocalSettingsBackup {
  const LocalSettingsBackup({
    this.appearance,
    this.notifications,
    this.eqPreamps,
    this.deviceNicknames,
    this.customEqProfiles,
    this.quickPresets,
  });

  final Map<String, dynamic>? appearance;
  final Map<String, dynamic>? notifications;
  final Map<String, PreampBackupEntry>? eqPreamps;
  final Map<String, String>? deviceNicknames;
  final List<Map<String, dynamic>>? customEqProfiles;
  final List<Map<String, dynamic>>? quickPresets;

  bool get hasAppearance => appearance != null && appearance!.isNotEmpty;
  bool get hasNotifications =>
      notifications != null && notifications!.isNotEmpty;
  bool get hasEqPreamps => eqPreamps != null && eqPreamps!.isNotEmpty;
  bool get hasDeviceNicknames =>
      deviceNicknames != null && deviceNicknames!.isNotEmpty;
  bool get hasCustomEqProfiles =>
      customEqProfiles != null && customEqProfiles!.isNotEmpty;
  bool get hasQuickPresets =>
      quickPresets != null && quickPresets!.isNotEmpty;
  bool get isEmpty =>
      !hasAppearance &&
      !hasNotifications &&
      !hasEqPreamps &&
      !hasDeviceNicknames &&
      !hasCustomEqProfiles &&
      !hasQuickPresets;

  Map<String, dynamic> toJson() => {
        'v': _kBackupVersion,
        't': 'sync',
        if (hasAppearance) 'appearance': appearance,
        if (hasNotifications) 'notifications': notifications,
        if (hasEqPreamps)
          'eqPreamps': {
            for (final e in eqPreamps!.entries) e.key: e.value.toJson(),
          },
        if (hasDeviceNicknames) 'deviceNicknames': deviceNicknames,
        if (hasCustomEqProfiles) 'customEqProfiles': customEqProfiles,
        if (hasQuickPresets) 'quickPresets': quickPresets,
      };

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());

  String encodeSyncUri() => _encodeCompressedUri(toJson());

  static LocalSettingsBackup? fromJson(Map<String, dynamic> map) {
    final appearance = map['appearance'] is Map
        ? Map<String, dynamic>.from(map['appearance'] as Map)
        : null;
    final notifications = map['notifications'] is Map
        ? Map<String, dynamic>.from(map['notifications'] as Map)
        : null;

    Map<String, PreampBackupEntry>? eqPreamps;
    final rawPreamps = map['eqPreamps'];
    if (rawPreamps is Map) {
      final parsed = <String, PreampBackupEntry>{};
      for (final e in rawPreamps.entries) {
        final entry = PreampBackupEntry.fromJson(e.value);
        if (entry != null && e.key is String) {
          parsed[e.key as String] = entry;
        }
      }
      if (parsed.isNotEmpty) eqPreamps = parsed;
    }

    Map<String, String>? deviceNicknames;
    final rawNicks = map['deviceNicknames'];
    if (rawNicks is Map) {
      final parsed = <String, String>{};
      for (final e in rawNicks.entries) {
        if (e.key is String && e.value is String) {
          final v = (e.value as String).trim();
          if (v.isNotEmpty) parsed[e.key as String] = v;
        }
      }
      if (parsed.isNotEmpty) deviceNicknames = parsed;
    }

    List<Map<String, dynamic>>? customEqProfiles;
    final rawEq = map['customEqProfiles'];
    if (rawEq is List) {
      final parsed = <Map<String, dynamic>>[];
      for (final item in rawEq) {
        if (item is Map &&
            item['name'] is String &&
            item['volumeAdjustments'] is List) {
          parsed.add(Map<String, dynamic>.from(item));
        }
      }
      if (parsed.isNotEmpty) customEqProfiles = parsed;
    }

    List<Map<String, dynamic>>? quickPresets;
    final rawPresets = map['quickPresets'];
    if (rawPresets is List) {
      final parsed = <Map<String, dynamic>>[];
      for (final item in rawPresets) {
        if (item is Map && item['name'] is String && item['fields'] is List) {
          parsed.add(Map<String, dynamic>.from(item));
        }
      }
      if (parsed.isNotEmpty) quickPresets = parsed;
    }

    final backup = LocalSettingsBackup(
      appearance: appearance,
      notifications: notifications,
      eqPreamps: eqPreamps,
      deviceNicknames: deviceNicknames,
      customEqProfiles: customEqProfiles,
      quickPresets: quickPresets,
    );
    return backup.isEmpty ? null : backup;
  }

  /// Captures selected local-only settings (and optionally exported custom EQ
  /// profiles and quick presets from the active device).
  static Future<LocalSettingsBackup> capture({
    required ThemeController themeController,
    required AppController appController,
    bool includeAppearance = true,
    bool includeNotifications = true,
    bool includeEqPreamps = true,
    bool includeNicknames = true,
    bool includeCustomEq = false,
    bool includeQuickPresets = false,
  }) async {
    Map<String, PreampBackupEntry>? preamps;
    if (includeEqPreamps) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final found = <String, PreampBackupEntry>{};
        for (final key in prefs.getKeys()) {
          if (!key.startsWith(_kPreampOffsetPrefix)) continue;
          final mac = key.substring(_kPreampOffsetPrefix.length);
          final offset = prefs.getInt(key) ?? 0;
          final rawBase = prefs.getStringList('$_kPreampBasePrefix$mac');
          if (offset != 0 && rawBase != null && rawBase.isNotEmpty) {
            found[mac] = PreampBackupEntry(
              offset: offset,
              base: [for (final s in rawBase) int.tryParse(s) ?? 0],
            );
          }
        }
        if (found.isNotEmpty) preamps = found;
      } catch (_) {}
    }

    Map<String, String>? nicknames;
    if (includeNicknames && appController.deviceNicknames.isNotEmpty) {
      nicknames = Map<String, String>.from(appController.deviceNicknames);
    }

    List<Map<String, dynamic>>? customEq;
    if (includeCustomEq) {
      final device = appController.activeDevice;
      final exportOut = device?.setting('exportCustomEqualizerProfilesOutput');
      if (exportOut is InformationSetting && exportOut.value.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(exportOut.value);
          if (decoded is List) {
            final items = <Map<String, dynamic>>[];
            for (final item in decoded) {
              if (item is Map &&
                  item['name'] is String &&
                  item['volumeAdjustments'] is List) {
                items.add(Map<String, dynamic>.from(item));
              }
            }
            if (items.isNotEmpty) customEq = items;
          }
        } catch (_) {}
      }
    }

    List<Map<String, dynamic>>? quickPresets;
    if (includeQuickPresets) {
      final presets = appController.activeDevice?.quickPresets;
      if (presets != null && presets.isNotEmpty) {
        quickPresets = [
          for (final p in presets)
            {
              'name': p.name,
              'fields': [
                for (final f in p.fields)
                  {
                    'settingId': f.settingId,
                    'value': f.value,
                    'isEnabled': f.isEnabled,
                  },
              ],
            },
        ];
      }
    }

    return LocalSettingsBackup(
      appearance: includeAppearance ? themeController.exportSettings() : null,
      notifications: includeNotifications
          ? {'liveNotificationEnabled': appController.liveNotificationEnabled}
          : null,
      eqPreamps: preamps,
      deviceNicknames: nicknames,
      customEqProfiles: customEq,
      quickPresets: quickPresets,
    );
  }

  /// Applies selected sections of this backup immediately.
  Future<List<String>> apply({
    required ThemeController themeController,
    required AppController appController,
    bool applyAppearance = true,
    bool applyNotifications = true,
    bool applyEqPreamps = true,
    bool applyNicknames = true,
    bool applyCustomEq = true,
    bool applyQuickPresets = true,
  }) async {
    final applied = <String>[];

    if (applyAppearance && hasAppearance) {
      themeController.importSettings(appearance!);
      applied.add('Appearance');
    }

    if (applyNotifications && hasNotifications) {
      final live = notifications!['liveNotificationEnabled'];
      if (live is bool) {
        appController.setLiveNotificationEnabled(live);
        applied.add('Notifications');
      }
    }

    if (applyEqPreamps && hasEqPreamps) {
      try {
        final prefs = await SharedPreferences.getInstance();
        for (final entry in eqPreamps!.entries) {
          await prefs.setInt(
            '$_kPreampOffsetPrefix${entry.key}',
            entry.value.offset,
          );
          await prefs.setStringList(
            '$_kPreampBasePrefix${entry.key}',
            [for (final v in entry.value.base) '$v'],
          );
        }
        applied.add('EQ Preamp (${eqPreamps!.length})');
      } catch (_) {}
    }

    if (applyNicknames && hasDeviceNicknames) {
      appController.importDeviceNicknames(deviceNicknames!);
      applied.add('Nicknames (${deviceNicknames!.length})');
    }

    if (applyCustomEq && hasCustomEqProfiles) {
      final device = appController.activeDevice;
      if (device != null &&
          device.isConnected &&
          device.setting('importCustomEqualizerProfiles') != null) {
        await appController.updateSetting(
          'importCustomEqualizerProfiles',
          encodeSettingValue('string', jsonEncode(customEqProfiles)),
        );
        applied.add('Custom EQ (${customEqProfiles!.length})');
      }
    }

    if (applyQuickPresets && hasQuickPresets) {
      final device = appController.activeDevice;
      if (device != null && device.isConnected) {
        var count = 0;
        for (final raw in quickPresets!) {
          final name = (raw['name'] as String?)?.trim() ?? '';
          final fields = raw['fields'] as List?;
          if (name.isEmpty || fields == null) continue;
          final updates = <({String settingId, Map<String, dynamic> value})>[];
          final disabled = <String>[];
          for (final f in fields) {
            if (f is! Map) continue;
            final id = f['settingId'];
            final val = f['value'];
            final enabled = f['isEnabled'] as bool? ?? true;
            if (id is! String || val is! Map) continue;
            if (enabled) {
              updates.add(
                (settingId: id, value: Map<String, dynamic>.from(val)),
              );
            } else {
              disabled.add(id);
            }
          }
          if (updates.isNotEmpty) {
            await appController.updateSettings(updates);
          }
          await appController.saveQuickPreset(name);
          for (final id in disabled) {
            await appController.toggleQuickPresetField(
              name: name,
              settingId: id,
              isEnabled: false,
            );
          }
          count++;
        }
        if (count > 0) applied.add('Quick Presets ($count)');
      }
    }

    return applied;
  }
}

sealed class OpenScTransferPayload {
  const OpenScTransferPayload();
}

class SyncTransferPayload extends OpenScTransferPayload {
  const SyncTransferPayload(this.backup);
  final LocalSettingsBackup backup;
}

class EqTransferPayload extends OpenScTransferPayload {
  const EqTransferPayload(this.eq);
  final SharedEqPayload eq;
}

/// Decodes either an `opensc://v1/...` URI or a raw OpenSC JSON backup string.
OpenScTransferPayload? decodeOpenScPayload(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;

  Object? decoded;
  if (text.toLowerCase().startsWith(kOpenScUriPrefix)) {
    final encoded = text.substring(kOpenScUriPrefix.length).replaceAll(
          RegExp(r'\s+'),
          '',
        );
    try {
      final normalized = base64Url.normalize(encoded);
      final compressed = base64Url.decode(normalized);
      final jsonBytes = gzip.decode(compressed);
      decoded = jsonDecode(utf8.decode(jsonBytes));
    } catch (_) {
      return null;
    }
  } else if (text.startsWith('{')) {
    try {
      decoded = jsonDecode(text);
    } catch (_) {
      return null;
    }
  } else {
    return null;
  }

  if (decoded is! Map) return null;
  final map = Map<String, dynamic>.from(decoded);
  final type = map['t'];
  if (type == 'eq') {
    final eq = SharedEqPayload.fromJson(map);
    return eq != null ? EqTransferPayload(eq) : null;
  }
  final backup = LocalSettingsBackup.fromJson(map);
  return backup != null ? SyncTransferPayload(backup) : null;
}

String _encodeCompressedUri(Map<String, dynamic> payload) {
  final jsonBytes = utf8.encode(jsonEncode(payload));
  final compressed = gzip.encode(jsonBytes);
  final b64 = base64UrlEncode(compressed).replaceAll('=', '');
  return '$kOpenScUriPrefix$b64';
}

/// Picks a single text file (EQ preset or settings backup) across platforms.
Future<({String name, String content})?> pickTextFile({
  String? dialogTitle,
  List<String>? allowedExtensions,
}) async {
  try {
    final file = await FilePicker.pickFile(
      dialogTitle: dialogTitle,
      type: allowedExtensions != null ? FileType.custom : FileType.any,
      allowedExtensions: allowedExtensions,
    );
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    return (name: file.name, content: utf8.decode(bytes, allowMalformed: true));
  } catch (_) {
    return null;
  }
}

/// Saves UTF-8 text to a user-chosen file across Android, Windows, and Linux.
Future<bool> saveTextFile({
  required String fileName,
  required String content,
  String? dialogTitle,
  String mimeType = 'application/json',
}) async {
  try {
    final uri = await FilePicker.saveFile(
      fileName: fileName,
      bytes: Uint8List.fromList(utf8.encode(content)),
      mimeType: mimeType,
      dialogTitle: dialogTitle,
    );
    return uri != null;
  } catch (_) {
    return false;
  }
}

/// Renders a high-contrast QR code using pure Dart `package:qr`.
class QrCodeCard extends StatelessWidget {
  const QrCodeCard({
    super.key,
    required this.data,
    this.size = 216,
  });

  final String data;
  final double size;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    QrImage? qrImage;
    try {
      final code = QrCode(
        payload: QrPayload.fromString(data),
        errorCorrectLevel: QrErrorCorrectLevel.low,
      );
      qrImage = QrImage(code);
    } catch (_) {
      qrImage = null;
    }

    if (qrImage == null) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          'Payload is too large for a QR code. Use Copy Code or Export File instead.',
          textAlign: TextAlign.center,
          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
      );
    }

    return Center(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
        ),
        child: SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _QrPainter(qrImage),
          ),
        ),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  const _QrPainter(this.qrImage);

  final QrImage qrImage;

  @override
  void paint(Canvas canvas, Size size) {
    final count = qrImage.moduleCount;
    if (count <= 0) return;
    final cell = size.width / count;
    final paint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.fill;
    for (var r = 0; r < count; r++) {
      for (var c = 0; c < count; c++) {
        if (qrImage.isDark(r, c)) {
          canvas.drawRect(
            Rect.fromLTWH(c * cell, r * cell, cell + 0.35, cell + 0.35),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.qrImage != qrImage;
}
