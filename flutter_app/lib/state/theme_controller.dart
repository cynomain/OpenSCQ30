import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppThemeMode { system, light, dark }

class ThemeController extends ChangeNotifier {
  static const _kThemeMode = 'theme_mode';
  static const _kDynamicColor = 'use_dynamic_color';
  static const _kSeedColor = 'seed_color';
  static const _kSchemeVariant = 'scheme_variant';

  AppThemeMode _themeMode = AppThemeMode.system;
  bool _useDynamicColor = true;
  Color _seedColor = const Color(0xFF007AFF);
  DynamicSchemeVariant _schemeVariant = DynamicSchemeVariant.tonalSpot;

  AppThemeMode get themeMode => _themeMode;
  bool get useDynamicColor => _useDynamicColor;
  Color get seedColor => _seedColor;
  DynamicSchemeVariant get schemeVariant => _schemeVariant;

  ThemeMode get materialThemeMode => switch (_themeMode) {
        AppThemeMode.system => ThemeMode.system,
        AppThemeMode.light => ThemeMode.light,
        AppThemeMode.dark => ThemeMode.dark,
      };

  static const List<({String name, Color color})> seedSwatches = [
    (name: 'Blue', color: Color(0xFF007AFF)),
    (name: 'Teal', color: Color(0xFF00A39A)),
    (name: 'Indigo', color: Color(0xFF5856D6)),
    (name: 'Purple', color: Color(0xFFAF52DE)),
    (name: 'Orange', color: Color(0xFFFF9500)),
    (name: 'Pink', color: Color(0xFFFF2D55)),
    (name: 'Green', color: Color(0xFF34C759)),
  ];

  static const List<DynamicSchemeVariant> schemeVariants = [
    DynamicSchemeVariant.tonalSpot,
    DynamicSchemeVariant.vibrant,
    DynamicSchemeVariant.fidelity,
    DynamicSchemeVariant.expressive,
    DynamicSchemeVariant.neutral,
    DynamicSchemeVariant.monochrome,
  ];

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final tm = prefs.getString(_kThemeMode);
      if (tm != null) {
        _themeMode = AppThemeMode.values.firstWhere(
          (e) => e.name == tm,
          orElse: () => AppThemeMode.system,
        );
      }
      _useDynamicColor = prefs.getBool(_kDynamicColor) ?? true;
      final colorValue = prefs.getInt(_kSeedColor);
      if (colorValue != null) {
        _seedColor = Color(colorValue);
      }
      final sv = prefs.getString(_kSchemeVariant);
      if (sv != null) {
        _schemeVariant = DynamicSchemeVariant.values.firstWhere(
          (e) => e.name == sv,
          orElse: () => DynamicSchemeVariant.tonalSpot,
        );
      }
      notifyListeners();
    } catch (_) {
      // SharedPreferences unavailable in headless test contexts; keep defaults.
    }
  }

  Future<void> _save(Future<void> Function(SharedPreferences prefs) fn) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await fn(prefs);
    } catch (_) {}
  }

  void setThemeMode(AppThemeMode value) {
    if (_themeMode == value) return;
    _themeMode = value;
    notifyListeners();
    _save((p) => p.setString(_kThemeMode, value.name));
  }

  void setUseDynamicColor(bool value) {
    if (_useDynamicColor == value) return;
    _useDynamicColor = value;
    notifyListeners();
    _save((p) => p.setBool(_kDynamicColor, value));
  }

  void setSeedColor(Color value) {
    final changed = _seedColor != value || _useDynamicColor;
    if (!changed) return;
    _seedColor = value;
    _useDynamicColor = false;
    notifyListeners();
    _save((p) async {
      await p.setInt(_kSeedColor, value.toARGB32());
      await p.setBool(_kDynamicColor, false);
    });
  }

  void setSchemeVariant(DynamicSchemeVariant value) {
    if (_schemeVariant == value) return;
    _schemeVariant = value;
    notifyListeners();
    _save((p) => p.setString(_kSchemeVariant, value.name));
  }

  Map<String, dynamic> exportSettings() => {
        'themeMode': _themeMode.name,
        'useDynamicColor': _useDynamicColor,
        'seedColor': _seedColor.toARGB32(),
        'schemeVariant': _schemeVariant.name,
      };

  void importSettings(Map<String, dynamic> map) {
    var changed = false;
    final tm = map['themeMode'];
    if (tm is String) {
      final parsed = AppThemeMode.values.where((e) => e.name == tm).firstOrNull;
      if (parsed != null && parsed != _themeMode) {
        _themeMode = parsed;
        changed = true;
      }
    }
    final dyn = map['useDynamicColor'];
    if (dyn is bool && dyn != _useDynamicColor) {
      _useDynamicColor = dyn;
      changed = true;
    }
    final seed = map['seedColor'];
    if (seed is num) {
      final color = Color(seed.toInt());
      if (color != _seedColor) {
        _seedColor = color;
        changed = true;
      }
    }
    final sv = map['schemeVariant'];
    if (sv is String) {
      final parsed =
          DynamicSchemeVariant.values.where((e) => e.name == sv).firstOrNull;
      if (parsed != null && parsed != _schemeVariant) {
        _schemeVariant = parsed;
        changed = true;
      }
    }
    if (!changed) return;
    notifyListeners();
    _save((p) async {
      await p.setString(_kThemeMode, _themeMode.name);
      await p.setBool(_kDynamicColor, _useDynamicColor);
      await p.setInt(_kSeedColor, _seedColor.toARGB32());
      await p.setString(_kSchemeVariant, _schemeVariant.name);
    });
  }
}
