import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:shared_preferences/shared_preferences.dart';

enum AppDesignSystem { m3e, prism }

enum AppThemeMode { system, light, dark }

class ThemeController extends ChangeNotifier {
  static const _kDesignSystem = 'design_system';
  static const _kThemeMode = 'theme_mode';
  static const _kDynamicColor = 'use_dynamic_color';
  static const _kSeedColor = 'seed_color';
  static const _kPrismStyle = 'prism_style';

  AppDesignSystem _designSystem = AppDesignSystem.m3e;
  AppThemeMode _themeMode = AppThemeMode.system;
  bool _useDynamicColor = true;
  Color _seedColor = const Color(0xFF0077FF);
  prism.ColorStyle _prismStyle = prism.ColorStyle.vivid;

  AppDesignSystem get designSystem => _designSystem;
  AppThemeMode get themeMode => _themeMode;
  bool get useDynamicColor => _useDynamicColor;
  Color get seedColor => _seedColor;
  prism.ColorStyle get prismStyle => _prismStyle;

  static const List<({String name, Color color})> seedSwatches = [
    (name: 'Soundcore Blue', color: Color(0xFF0077FF)),
    (name: 'Teal Wave', color: Color(0xFF00897B)),
    (name: 'Indigo Studio', color: Color(0xFF5C6BC0)),
    (name: 'Violet Pulse', color: Color(0xFF7E57C2)),
    (name: 'Coral Warmth', color: Color(0xFFE65100)),
    (name: 'Rose Velvet', color: Color(0xFFD81B60)),
    (name: 'Forest Mint', color: Color(0xFF2E7D32)),
  ];

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ds = prefs.getString(_kDesignSystem);
      if (ds != null) {
        _designSystem = AppDesignSystem.values.firstWhere(
          (e) => e.name == ds,
          orElse: () => AppDesignSystem.m3e,
        );
      }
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
      final ps = prefs.getString(_kPrismStyle);
      if (ps != null) {
        _prismStyle = prism.ColorStyle.values.firstWhere(
          (e) => e.name == ps,
          orElse: () => prism.ColorStyle.vivid,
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

  void setDesignSystem(AppDesignSystem value) {
    if (_designSystem == value) return;
    _designSystem = value;
    notifyListeners();
    _save((p) => p.setString(_kDesignSystem, value.name));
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
    if (_seedColor == value) return;
    _seedColor = value;
    notifyListeners();
    _save((p) => p.setInt(_kSeedColor, value.toARGB32()));
  }

  void setPrismStyle(prism.ColorStyle value) {
    if (_prismStyle == value) return;
    _prismStyle = value;
    notifyListeners();
    _save((p) => p.setString(_kPrismStyle, value.name));
  }
}
