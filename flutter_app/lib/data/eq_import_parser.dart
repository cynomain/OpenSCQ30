import 'dart:convert';
import 'dart:math' as math;

import '../models/openscq30_models.dart';
import 'local_backup.dart';

class ParsedEqProfile {
  const ParsedEqProfile({
    required this.name,
    required this.dbValues,
    required this.formatLabel,
  });

  final String name;
  final List<double> dbValues;
  final String formatLabel;

  /// Converts dB values into scaled integer units for `volumeAdjustments`.
  List<int> toScaledInts(EqualizerSpec spec) => [
        for (final db in dbValues)
          (db.clamp(spec.minDb, spec.maxDb) * spec.scale)
              .round()
              .clamp(spec.min, spec.max),
      ];

  /// Serializes to the JSON array shape expected by `openscq30-lib`'s
  /// `importCustomEqualizerProfiles` setting.
  static String encodeOpenScq30Json(
    List<ParsedEqProfile> profiles,
    EqualizerSpec spec,
  ) =>
      jsonEncode([
        for (final p in profiles)
          {
            'name': p.name,
            'volumeAdjustments': [
              for (final db in p.dbValues)
                double.parse(
                  db.clamp(spec.minDb, spec.maxDb).toStringAsFixed(
                        spec.fractionDigits.clamp(0, 2),
                      ),
                ),
            ],
          },
      ]);

  /// Serializes bands as AutoEQ / Wavelet `GraphicEQ: hz db; ...` format.
  static String encodeGraphicEq(List<int> bands, EqualizerSpec spec) {
    final digits = spec.fractionDigits.clamp(0, 2);
    final pairs = [
      for (var i = 0; i < bands.length && i < spec.bandHz.length; i++)
        '${spec.bandHz[i]} ${(bands[i] / spec.scale).toStringAsFixed(digits)}',
    ];
    return 'GraphicEQ: ${pairs.join('; ')}';
  }

  /// Serializes bands as comma-separated dB values.
  static String encodeCsv(List<int> bands, EqualizerSpec spec) {
    final digits = spec.fractionDigits.clamp(0, 2);
    return [
      for (final b in bands) (b / spec.scale).toStringAsFixed(digits),
    ].join(', ');
  }
}

/// Parses EQ data from common formats and resamples onto [spec.bandHz]:
/// - OpenSC share URI (`opensc://v1/...`)
/// - OpenSCQ30 JSON (`[{"name": "...", "volumeAdjustments": [...]}]`)
/// - Poweramp EQ JSON (`[{"name": "...", "bands": [{"frequency": ..., "gain": ...}]}]`)
/// - Wavelet / AutoEQ GraphicEQ (`GraphicEQ: 25 -1.2; 40 0.5; ...`)
/// - EqualizerAPO Parametric EQ (`Preamp:` + `Filter N: ON PK/LSC/HSC Fc ... Gain ... Q ...`)
/// - Freq:Gain pairs or plain comma/space-separated dB lists
List<ParsedEqProfile> parseEqualizerImport(
  String raw,
  EqualizerSpec spec, {
  String defaultName = 'Imported EQ',
}) {
  final text = raw.trim();
  if (text.isEmpty || spec.bandHz.isEmpty) return const [];

  // 0. OpenSC compact share URI (opensc://v1/...)
  if (text.toLowerCase().startsWith(kOpenScUriPrefix)) {
    final transfer = decodeOpenScPayload(text);
    if (transfer is EqTransferPayload) {
      return [transfer.eq.toParsedProfile(spec)];
    }
    return const [];
  }

  // 1. JSON formats (OpenSCQ30 array/object/map or Poweramp EQ JSON)
  if (text.startsWith('[') || text.startsWith('{')) {
    final jsonProfiles = _tryParseJson(text, spec, defaultName);
    if (jsonProfiles.isNotEmpty) return jsonProfiles;
  }

  // 2. Wavelet / AutoEQ GraphicEQ
  if (RegExp(r'GraphicEQ\s*:', caseSensitive: false).hasMatch(text)) {
    final p = _tryParseGraphicEq(text, spec, defaultName);
    if (p != null) return [p];
  }

  // 3. EqualizerAPO Parametric EQ (Filter ... Fc ... Gain ...)
  if (RegExp(r'\bFilter\b.*\bFc\b.*\bGain\b', caseSensitive: false)
      .hasMatch(text)) {
    final p = _tryParseParametricEq(text, spec, defaultName);
    if (p != null) return [p];
  }

  // 4. Frequency/Gain pairs (e.g. "100Hz: +2.0dB, 200Hz: -1.5dB" or "100 2.0\n200 -1.5")
  final pairProfile = _tryParseFreqGainPairs(text, spec, defaultName);
  if (pairProfile != null) return [pairProfile];

  // 5. Plain CSV / whitespace dB list
  final csvProfile = _tryParsePlainNumbers(text, spec, defaultName);
  if (csvProfile != null) return [csvProfile];

  return const [];
}

List<ParsedEqProfile> _tryParseJson(
  String text,
  EqualizerSpec spec,
  String defaultName,
) {
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } catch (_) {
    return const [];
  }

  final items = decoded is List ? decoded : [decoded];
  final results = <ParsedEqProfile>[];

  for (var i = 0; i < items.length; i++) {
    final item = items[i];
    if (item is! Map) continue;
    final rawName = item['name'];
    final name = rawName is String ? rawName.trim() : null;
    final label =
        (name != null && name.isNotEmpty) ? name : '$defaultName ${i + 1}';

    // OpenSCQ30 format: {"name": "...", "volumeAdjustments": [1.0, -2.0, ...]}
    final vols = item['volumeAdjustments'];
    if (vols is List && vols.isNotEmpty && vols.every((e) => e is num)) {
      final rawVals = vols.map((e) => (e as num).toDouble()).toList();
      final dbVals = _resampleLinear(rawVals, spec.bandHz.length);
      results.add(ParsedEqProfile(
        name: items.length == 1 && name == null ? defaultName : label,
        dbValues: _clampAll(dbVals, spec),
        formatLabel: 'OpenSCQ30 JSON',
      ));
      continue;
    }

    // Poweramp EQ JSON: {"name": "...", "preamp": 0.0, "bands": [{"frequency": 100, "gain": 2.0}]}
    final bands = item['bands'];
    if (bands is List && bands.isNotEmpty) {
      final rawPreamp = item['preamp'];
      final preamp = rawPreamp is num ? rawPreamp.toDouble() : 0.0;
      final points = <(double, double)>[];
      for (final b in bands) {
        if (b is Map && b['frequency'] is num && b['gain'] is num) {
          final freq = (b['frequency'] as num).toDouble();
          final gain = (b['gain'] as num).toDouble() + preamp;
          if (freq > 0) points.add((freq, gain));
        }
      }
      if (points.isNotEmpty) {
        results.add(ParsedEqProfile(
          name: items.length == 1 && name == null ? defaultName : label,
          dbValues: _clampAll(_interpolateLogFreq(points, spec.bandHz), spec),
          formatLabel: 'Poweramp JSON',
        ));
        continue;
      }
    }

    // Map of {"ProfileName": [1.0, 2.0, ...]}
    if (decoded is Map && item == decoded) {
      for (final entry in decoded.entries) {
        final v = entry.value;
        if (v is List && v.isNotEmpty && v.every((e) => e is num)) {
          final rawVals = v.map((e) => (e as num).toDouble()).toList();
          // Handle scaled ints (e.g. -60..60) vs dB (-6..6).
          final looksScaled = rawVals.any((x) => x.abs() > spec.maxDb * 1.5);
          final normalized = looksScaled
              ? rawVals.map((x) => x / spec.scale).toList()
              : rawVals;
          results.add(ParsedEqProfile(
            name: entry.key.toString(),
            dbValues:
                _clampAll(_resampleLinear(normalized, spec.bandHz.length), spec),
            formatLabel: 'JSON Map',
          ));
        }
      }
    }
  }
  return results;
}

ParsedEqProfile? _tryParseGraphicEq(
  String text,
  EqualizerSpec spec,
  String defaultName,
) {
  final header = RegExp(r'GraphicEQ\s*:', caseSensitive: false).firstMatch(text);
  final body = header != null ? text.substring(header.end) : text;
  final points = <(double, double)>[];
  for (final segment in body.split(';')) {
    final nums = RegExp(r'[-+]?\d+(?:\.\d+)?')
        .allMatches(segment)
        .map((m) => double.tryParse(m.group(0)!))
        .whereType<double>()
        .toList();
    if (nums.length >= 2 && nums[0] > 0) {
      points.add((nums[0], nums[1]));
    }
  }
  if (points.length < 2) return null;
  return ParsedEqProfile(
    name: defaultName,
    dbValues: _clampAll(_interpolateLogFreq(points, spec.bandHz), spec),
    formatLabel: 'GraphicEQ (${points.length} pts)',
  );
}

ParsedEqProfile? _tryParseParametricEq(
  String text,
  EqualizerSpec spec,
  String defaultName,
) {
  var preamp = 0.0;
  final preampMatch = RegExp(
    r'Preamp\s*:\s*([-+]?\d+(?:\.\d+)?)\s*dB',
    caseSensitive: false,
  ).firstMatch(text);
  if (preampMatch != null) {
    preamp = double.tryParse(preampMatch.group(1)!) ?? 0.0;
  }

  final filterRe = RegExp(
    r'Filter\s*\d*\s*:\s*ON\s+(PK|PEQ|LSC|LS|HSC|HS)\s+Fc\s+(\d+(?:\.\d+)?)\s*Hz\s+Gain\s+([-+]?\d+(?:\.\d+)?)\s*dB(?:\s+Q\s+(\d+(?:\.\d+)?))?',
    caseSensitive: false,
  );
  final filters = <({String type, double fc, double gain, double q})>[];
  for (final m in filterRe.allMatches(text)) {
    final type = m.group(1)!.toUpperCase();
    final fc = double.tryParse(m.group(2)!);
    final gain = double.tryParse(m.group(3)!);
    final q = double.tryParse(m.group(4) ?? '') ?? 0.707;
    if (fc != null && gain != null && fc > 0 && q > 0) {
      filters.add((type: type, fc: fc, gain: gain, q: q));
    }
  }
  if (filters.isEmpty) return null;

  const fs = 48000.0;
  final dbValues = <double>[];
  for (final fHz in spec.bandHz) {
    var totalDb = preamp;
    final f = fHz.toDouble();
    for (final flt in filters) {
      totalDb += _biquadGainDb(flt.type, flt.fc, flt.gain, flt.q, f, fs);
    }
    dbValues.add(totalDb);
  }

  return ParsedEqProfile(
    name: defaultName,
    dbValues: _clampAll(dbValues, spec),
    formatLabel: 'Parametric EQ (${filters.length} filters)',
  );
}

/// Evaluates RBJ biquad magnitude response in dB at frequency [f] for
/// peaking (PK/PEQ), low-shelf (LSC/LS), and high-shelf (HSC/HS) filters.
double _biquadGainDb(
  String type,
  double fc,
  double gainDb,
  double q,
  double f,
  double fs,
) {
  if (gainDb.abs() < 1e-6 || fc <= 0 || fc >= fs / 2 || q <= 0) return 0.0;
  final a = math.pow(10.0, gainDb / 40.0).toDouble();
  final w0 = 2.0 * math.pi * fc / fs;
  final cosW0 = math.cos(w0);
  final sinW0 = math.sin(w0);
  final alpha = sinW0 / (2.0 * q);

  double b0, b1, b2, a0, a1, a2;
  if (type == 'LSC' || type == 'LS') {
    final s = 2.0 * math.sqrt(a) * alpha;
    b0 = a * ((a + 1) - (a - 1) * cosW0 + s);
    b1 = 2 * a * ((a - 1) - (a + 1) * cosW0);
    b2 = a * ((a + 1) - (a - 1) * cosW0 - s);
    a0 = (a + 1) + (a - 1) * cosW0 + s;
    a1 = -2 * ((a - 1) + (a + 1) * cosW0);
    a2 = (a + 1) + (a - 1) * cosW0 - s;
  } else if (type == 'HSC' || type == 'HS') {
    final s = 2.0 * math.sqrt(a) * alpha;
    b0 = a * ((a + 1) + (a - 1) * cosW0 + s);
    b1 = -2 * a * ((a - 1) + (a + 1) * cosW0);
    b2 = a * ((a + 1) + (a - 1) * cosW0 - s);
    a0 = (a + 1) - (a - 1) * cosW0 + s;
    a1 = 2 * ((a - 1) - (a + 1) * cosW0);
    a2 = (a + 1) - (a - 1) * cosW0 - s;
  } else {
    // Peaking EQ (PK / PEQ)
    b0 = 1 + alpha * a;
    b1 = -2 * cosW0;
    b2 = 1 - alpha * a;
    a0 = 1 + alpha / a;
    a1 = -2 * cosW0;
    a2 = 1 - alpha / a;
  }

  final w = 2.0 * math.pi * f / fs;
  final phi = math.pow(math.sin(w / 2.0), 2).toDouble();
  final numMagSq = math.pow(b0 + b1 + b2, 2) -
      4.0 * (b0 * b1 + 4.0 * b0 * b2 + b1 * b2) * phi +
      16.0 * b0 * b2 * phi * phi;
  final denMagSq = math.pow(a0 + a1 + a2, 2) -
      4.0 * (a0 * a1 + 4.0 * a0 * a2 + a1 * a2) * phi +
      16.0 * a0 * a2 * phi * phi;
  if (numMagSq <= 0 || denMagSq <= 0) return 0.0;
  final result = 10.0 * (math.log(numMagSq / denMagSq) / math.ln10);
  return result.isFinite ? result : 0.0;
}

ParsedEqProfile? _tryParseFreqGainPairs(
  String text,
  EqualizerSpec spec,
  String defaultName,
) {
  final pairRe = RegExp(
    r'(\d+(?:\.\d+)?)\s*(k)?hz?\s*[:=\s]+\s*([-+]?\d+(?:\.\d+)?)\s*(?:db)?',
    caseSensitive: false,
  );
  final points = <(double, double)>[];
  for (final m in pairRe.allMatches(text)) {
    final f = double.tryParse(m.group(1)!);
    final isK = m.group(2) != null;
    final g = double.tryParse(m.group(3)!);
    if (f != null && g != null && f > 0) {
      points.add((isK ? f * 1000.0 : f, g));
    }
  }
  if (points.length < 3) {
    // Also support plain two-column lines: "100 2.0\n200 -1.5\n400 1.0"
    final lineRe = RegExp(r'^\s*(\d+(?:\.\d+)?)\s+([-+]?\d+(?:\.\d+)?)\s*$');
    final lines = text
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.length >= 3) {
      final twoCol = <(double, double)>[];
      var allMatch = true;
      for (final line in lines) {
        final m = lineRe.firstMatch(line);
        if (m == null) {
          allMatch = false;
          break;
        }
        final f = double.tryParse(m.group(1)!);
        final g = double.tryParse(m.group(2)!);
        if (f == null || g == null || f < 20 || f > 24000) {
          allMatch = false;
          break;
        }
        twoCol.add((f, g));
      }
      if (allMatch) {
        points
          ..clear()
          ..addAll(twoCol);
      }
    }
  }
  if (points.length < 3) return null;
  return ParsedEqProfile(
    name: defaultName,
    dbValues: _clampAll(_interpolateLogFreq(points, spec.bandHz), spec),
    formatLabel: 'Frequency Pairs (${points.length} pts)',
  );
}

ParsedEqProfile? _tryParsePlainNumbers(
  String text,
  EqualizerSpec spec,
  String defaultName,
) {
  final nums = RegExp(r'[-+]?\d+(?:\.\d+)?')
      .allMatches(text)
      .map((m) => double.tryParse(m.group(0)!))
      .whereType<double>()
      .toList();
  if (nums.length < 3) return null;
  return ParsedEqProfile(
    name: defaultName,
    dbValues: _clampAll(_resampleLinear(nums, spec.bandHz.length), spec),
    formatLabel: 'CSV / List (${nums.length} bands)',
  );
}

List<double> _interpolateLogFreq(
  List<(double, double)> points,
  List<int> targetHz,
) {
  final sorted = List<(double, double)>.from(points)
    ..sort((a, b) => a.$1.compareTo(b.$1));
  final out = <double>[];
  for (final hz in targetHz) {
    final f = hz.toDouble();
    if (f <= sorted.first.$1) {
      out.add(sorted.first.$2);
      continue;
    }
    if (f >= sorted.last.$1) {
      out.add(sorted.last.$2);
      continue;
    }
    final logF = math.log(f);
    var lo = 0;
    while (lo + 1 < sorted.length && sorted[lo + 1].$1 < f) {
      lo++;
    }
    final (f0, g0) = sorted[lo];
    final (f1, g1) = sorted[lo + 1];
    final span = math.log(f1) - math.log(f0);
    final t = span.abs() < 1e-9 ? 0.0 : (logF - math.log(f0)) / span;
    out.add(g0 + (g1 - g0) * t);
  }
  return out;
}

List<double> _resampleLinear(List<double> src, int targetLen) {
  if (targetLen <= 0 || src.isEmpty) return const [];
  if (src.length == targetLen) return List<double>.from(src);
  if (targetLen == 1) return [src[src.length ~/ 2]];
  if (src.length == 1) return List<double>.filled(targetLen, src.first);
  return [
    for (var i = 0; i < targetLen; i++)
      () {
        final pos = i * (src.length - 1) / (targetLen - 1);
        final lo = pos.floor();
        final hi = pos.ceil();
        final t = pos - lo;
        return src[lo] + (src[hi] - src[lo]) * t;
      }(),
  ];
}

List<double> _clampAll(List<double> values, EqualizerSpec spec) =>
    [for (final v in values) v.clamp(spec.minDb, spec.maxDb)];
