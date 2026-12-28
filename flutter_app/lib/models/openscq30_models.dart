import 'dart:convert';

class DeviceModelInfo {
  const DeviceModelInfo({required this.model, required this.name});

  final String model;
  final String name;

  factory DeviceModelInfo.fromJson(Map<String, dynamic> json) =>
      DeviceModelInfo(
        model: json['model'] as String,
        name: json['name'] as String,
      );
}

class PairedDevice {
  const PairedDevice({
    required this.macAddress,
    required this.model,
    required this.isDemo,
  });

  final String macAddress;
  final String model;
  final bool isDemo;

  factory PairedDevice.fromJson(Map<String, dynamic> json) => PairedDevice(
        macAddress: json['macAddress'] as String,
        model: json['model'] as String,
        isDemo: json['isDemo'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
        'macAddress': macAddress,
        'model': model,
        'isDemo': isDemo,
      };
}

class ConnectionDescriptor {
  const ConnectionDescriptor({
    required this.name,
    required this.macAddress,
  });

  final String name;
  final String macAddress;

  factory ConnectionDescriptor.fromJson(Map<String, dynamic> json) =>
      ConnectionDescriptor(
        name: json['name'] as String,
        macAddress: json['macAddress'] as String,
      );
}

class SelectOptions {
  const SelectOptions({
    required this.options,
    required this.localizedOptions,
  });

  final List<String> options;
  final List<String> localizedOptions;

  factory SelectOptions.fromJson(Map<String, dynamic> json) => SelectOptions(
        options: (json['options'] as List<dynamic>).cast<String>(),
        localizedOptions:
            (json['localizedOptions'] as List<dynamic>).cast<String>(),
      );

  String labelFor(String option) {
    final idx = options.indexOf(option);
    if (idx >= 0 && idx < localizedOptions.length) {
      return localizedOptions[idx];
    }
    return option;
  }

  String labelAt(int index) =>
      index < localizedOptions.length ? localizedOptions[index] : options[index];
}

class EqualizerSpec {
  const EqualizerSpec({
    required this.bandHz,
    required this.fractionDigits,
    required this.min,
    required this.max,
  });

  final List<int> bandHz;
  final int fractionDigits;
  final int min;
  final int max;

  double get scale => fractionDigits <= 0 ? 1.0 : _pow10(fractionDigits);
  double get minDb => min / scale;
  double get maxDb => max / scale;

  static double _pow10(int n) {
    var result = 1.0;
    for (var i = 0; i < n; i++) {
      result *= 10.0;
    }
    return result;
  }

  factory EqualizerSpec.fromJson(Map<String, dynamic> json) => EqualizerSpec(
        bandHz: (json['bandHz'] as List<dynamic>)
            .map((e) => (e as num).toInt())
            .toList(),
        fractionDigits: (json['fractionDigits'] as num).toInt(),
        min: (json['min'] as num).toInt(),
        max: (json['max'] as num).toInt(),
      );
}

sealed class SettingModel {
  const SettingModel();

  factory SettingModel.fromJson(Map<String, dynamic> json) {
    final type = json['type'] as String;
    return switch (type) {
      'toggle' => ToggleSetting(value: json['value'] as bool),
      'i32Range' => RangeSetting(
          min: (json['setting']['start'] as num).toInt(),
          max: (json['setting']['end'] as num).toInt(),
          step: (json['setting']['step'] as num).toInt(),
          value: (json['value'] as num).toInt(),
        ),
      'select' => SelectSetting(
          select: SelectOptions.fromJson(
              json['setting'] as Map<String, dynamic>),
          value: json['value'] as String,
        ),
      'optionalSelect' => OptionalSelectSetting(
          select: SelectOptions.fromJson(
              json['setting'] as Map<String, dynamic>),
          value: json['value'] as String?,
        ),
      'modifiableSelect' => ModifiableSelectSetting(
          select: SelectOptions.fromJson(
              json['setting'] as Map<String, dynamic>),
          value: json['value'] as String?,
        ),
      'multiSelect' => MultiSelectSetting(
          select: SelectOptions.fromJson(
              json['setting'] as Map<String, dynamic>),
          values: (json['values'] as List<dynamic>).cast<String>(),
          allowRemove: false,
        ),
      'multiSelectWithRemove' => MultiSelectSetting(
          select: SelectOptions.fromJson(
              json['setting'] as Map<String, dynamic>),
          values: (json['values'] as List<dynamic>).cast<String>(),
          allowRemove: true,
        ),
      'equalizer' => EqualizerSetting(
          spec: EqualizerSpec.fromJson(json['setting'] as Map<String, dynamic>),
          readOnly: json['readOnly'] as bool? ?? false,
          values: (json['value'] as List<dynamic>)
              .map((e) => (e as num).toInt())
              .toList(),
        ),
      'presetEqualizerProfileSelect' => PresetEqSelectSetting(
          spec:
              EqualizerSpec.fromJson(json['equalizer'] as Map<String, dynamic>),
          select:
              SelectOptions.fromJson(json['select'] as Map<String, dynamic>),
          presets: (json['presets'] as List<dynamic>)
              .map((row) => (row as List<dynamic>)
                  .map((e) => (e as num).toInt())
                  .toList())
              .toList(),
          value: json['value'] as String?,
        ),
      'information' => InformationSetting(
          value: json['value'] as String,
          translatedValue: json['translatedValue'] as String,
        ),
      'importString' => ImportStringSetting(
          confirmationMessage: json['confirmationMessage'] as String?,
        ),
      'hueColorPicker' => HueColorSetting(
          hue: (json['hue'] as num).toDouble(),
        ),
      'action' => const ActionSetting(),
      'timeOfDay' => TimeOfDaySetting(
          minutesAfterMidnight: (json['minutesAfterMidnight'] as num).toInt(),
        ),
      _ => InformationSetting(
          value: jsonEncode(json),
          translatedValue: type,
        ),
    };
  }
}

class ToggleSetting extends SettingModel {
  const ToggleSetting({required this.value});
  final bool value;
}

class RangeSetting extends SettingModel {
  const RangeSetting({
    required this.min,
    required this.max,
    required this.step,
    required this.value,
  });
  final int min;
  final int max;
  final int step;
  final int value;
}

class SelectSetting extends SettingModel {
  const SelectSetting({required this.select, required this.value});
  final SelectOptions select;
  final String value;
}

class OptionalSelectSetting extends SettingModel {
  const OptionalSelectSetting({required this.select, required this.value});
  final SelectOptions select;
  final String? value;
}

class ModifiableSelectSetting extends SettingModel {
  const ModifiableSelectSetting({required this.select, required this.value});
  final SelectOptions select;
  final String? value;
}

class MultiSelectSetting extends SettingModel {
  const MultiSelectSetting({
    required this.select,
    required this.values,
    required this.allowRemove,
  });
  final SelectOptions select;
  final List<String> values;
  final bool allowRemove;
}

class EqualizerSetting extends SettingModel {
  const EqualizerSetting({
    required this.spec,
    required this.readOnly,
    required this.values,
  });
  final EqualizerSpec spec;
  final bool readOnly;
  final List<int> values;
}

class PresetEqSelectSetting extends SettingModel {
  const PresetEqSelectSetting({
    required this.spec,
    required this.select,
    required this.presets,
    required this.value,
  });
  final EqualizerSpec spec;
  final SelectOptions select;
  final List<List<int>> presets;
  final String? value;
}

class InformationSetting extends SettingModel {
  const InformationSetting({
    required this.value,
    required this.translatedValue,
  });
  final String value;
  final String translatedValue;
}

class ImportStringSetting extends SettingModel {
  const ImportStringSetting({this.confirmationMessage});
  final String? confirmationMessage;
}

class HueColorSetting extends SettingModel {
  const HueColorSetting({required this.hue});
  final double hue;
}

class ActionSetting extends SettingModel {
  const ActionSetting();
}

class TimeOfDaySetting extends SettingModel {
  const TimeOfDaySetting({required this.minutesAfterMidnight});
  final int minutesAfterMidnight;
}

class QuickPresetFieldModel {
  const QuickPresetFieldModel({
    required this.settingId,
    required this.value,
    required this.isEnabled,
  });

  final String settingId;
  final Map<String, dynamic> value;
  final bool isEnabled;

  factory QuickPresetFieldModel.fromJson(Map<String, dynamic> json) =>
      QuickPresetFieldModel(
        settingId: json['settingId'] as String,
        value: (json['value'] as Map<String, dynamic>),
        isEnabled: json['isEnabled'] as bool? ?? false,
      );
}

class QuickPresetModel {
  const QuickPresetModel({required this.name, required this.fields});

  final String name;
  final List<QuickPresetFieldModel> fields;

  factory QuickPresetModel.fromJson(Map<String, dynamic> json) =>
      QuickPresetModel(
        name: json['name'] as String,
        fields: (json['fields'] as List<dynamic>)
            .map((e) =>
                QuickPresetFieldModel.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class DeviceStateSnapshot {
  const DeviceStateSnapshot({
    required this.macAddress,
    required this.model,
    required this.modelName,
    required this.isConnected,
    required this.revision,
    required this.categories,
    required this.categoryTitles,
    required this.settingTitles,
    required this.quickPresets,
  });

  final String macAddress;
  final String model;
  final String modelName;
  final bool isConnected;
  final int revision;
  final Map<String, Map<String, SettingModel>> categories;
  final Map<String, String> categoryTitles;
  final Map<String, String> settingTitles;
  final List<QuickPresetModel> quickPresets;

  SettingModel? setting(String settingId) {
    for (final cat in categories.values) {
      final found = cat[settingId];
      if (found != null) return found;
    }
    return null;
  }

  static const _parentToggleFor = <String, String>{
    'limitHighVolumeDbLimit': 'limitHighVolume',
    'limitHighVolumeRefreshRate': 'limitHighVolume',
    'spatialAudioMode': 'spatialAudio',
    'spatialAudioMusicMode': 'spatialAudio',
    'dualConnectionsDevices': 'dualConnections',
    'autoPlayPause': 'wearingDetection',
    'wearingTone': 'wearingDetection',
  };

  /// Returns false when the device is disconnected or a parent toggle gating
  /// [settingId] is currently turned off.
  bool isSettingAvailable(String settingId) {
    if (!isConnected) return false;
    final parentId = _parentToggleFor[settingId];
    if (parentId != null) {
      final parent = setting(parentId);
      if (parent is ToggleSetting && !parent.value) return false;
    }
    return true;
  }

  String titleForSetting(String settingId) =>
      settingTitles[settingId] ?? _humanizeCamel(settingId);

  String titleForCategory(String categoryId) =>
      categoryTitles[categoryId] ?? _humanizeCamel(categoryId);

  factory DeviceStateSnapshot.fromJson(Map<String, dynamic> json) {
    final rawCats = json['categories'] as Map<String, dynamic>? ?? const {};
    final parsedCats = <String, Map<String, SettingModel>>{};
    for (final entry in rawCats.entries) {
      final settingsMap = <String, SettingModel>{};
      final rawSettings = entry.value as Map<String, dynamic>;
      for (final s in rawSettings.entries) {
        settingsMap[s.key] =
            SettingModel.fromJson(s.value as Map<String, dynamic>);
      }
      parsedCats[entry.key] = settingsMap;
    }

    return DeviceStateSnapshot(
      macAddress: json['macAddress'] as String,
      model: json['model'] as String,
      modelName: json['modelName'] as String,
      isConnected: (json['connectionStatus'] as String?) == 'connected',
      revision: (json['revision'] as num?)?.toInt() ?? 0,
      categories: parsedCats,
      categoryTitles: (json['categoryTitles'] as Map<String, dynamic>? ?? {})
          .map((k, v) => MapEntry(k, v as String)),
      settingTitles: (json['settingTitles'] as Map<String, dynamic>? ?? {})
          .map((k, v) => MapEntry(k, v as String)),
      quickPresets: (json['quickPresets'] as List<dynamic>? ?? const [])
          .map((e) => QuickPresetModel.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  static String _humanizeCamel(String id) {
    if (id.isEmpty) return id;
    final spaced = id.replaceAllMapped(
      RegExp(r'([a-z0-9])([A-Z])'),
      (m) => '${m[1]} ${m[2]}',
    );
    return spaced[0].toUpperCase() + spaced.substring(1);
  }
}

/// Encodes a Dart value into the serde-tagged JSON shape expected by `openscq30_lib::settings::Value`.
Map<String, dynamic> encodeSettingValue(String type, Object? value) => {
      'type': type,
      'value': value,
    };
