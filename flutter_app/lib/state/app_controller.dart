import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../data/android_rfcomm_channel.dart';
import '../data/openscq30_repository.dart';
import '../models/openscq30_models.dart';
import 'app_logger.dart';

class AppController extends ChangeNotifier {
  AppController({OpenSCQ30Repository? repository})
      : _repo = repository ?? createOpenSCQ30Repository();

  final OpenSCQ30Repository _repo;

  bool _isLoading = true;
  bool _isBusy = false;
  String? _errorMessage;
  List<DeviceModelInfo> _models = const [];
  List<PairedDevice> _pairedDevices = const [];
  DeviceStateSnapshot? _activeDevice;
  Timer? _pollTimer;
  int _lastRevision = 0;

  bool get isLoading => _isLoading;
  bool get isBusy => _isBusy;
  String? get errorMessage => _errorMessage;
  bool get isNativeBackend => _repo.isNativeBackend;
  String? get backendStatusMessage => _repo.backendStatusMessage;
  List<DeviceModelInfo> get models => _models;
  List<PairedDevice> get pairedDevices => _pairedDevices;
  DeviceStateSnapshot? get activeDevice => _activeDevice;

  List<String> get combinedLogs => [
        ...AppLogger.dartLines,
        '--- Native Rust FFI Logs ---',
        ..._repo.getNativeLogs(),
      ];

  Future<void> initialize({
    bool autoConnectFirstDemo = true,
    bool enablePolling = true,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final dbPath = _repo.isNativeBackend ? await _resolveDbPath() : ':memory:';
      AppLogger.info('app', 'Initializing repository (native=${_repo.isNativeBackend}, db=$dbPath)');
      await _repo.init(dbPath);
      _models = await _repo.deviceModels();
      _pairedDevices = await _repo.pairedDevices();
      AppLogger.info('app', 'Loaded ${_models.length} models, ${_pairedDevices.length} paired devices');

      if (_pairedDevices.isEmpty && autoConnectFirstDemo) {
        final demos = await _repo.listDevices('SoundcoreA3947', isDemo: true);
        if (demos.isNotEmpty) {
          final demoDevice = PairedDevice(
            macAddress: demos.first.macAddress,
            model: 'SoundcoreA3947',
            isDemo: true,
          );
          await _repo.pair(demoDevice);
          _pairedDevices = await _repo.pairedDevices();
        }
      }

      if (_pairedDevices.isNotEmpty && autoConnectFirstDemo) {
        await connect(_pairedDevices.first.macAddress);
      }

      if (enablePolling) {
        _startRevisionPolling();
      }
    } catch (e, st) {
      AppLogger.error('app', 'Initialize failed', e, st);
      _errorMessage = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<String> _resolveDbPath() async {
    try {
      final dir = await getApplicationSupportDirectory();
      return '${dir.path}${Platform.pathSeparator}openscq30.sqlite';
    } catch (e) {
      AppLogger.warn('app', 'getApplicationSupportDirectory failed: $e');
      return '${Directory.systemTemp.path}${Platform.pathSeparator}openscq30.sqlite';
    }
  }

  void _startRevisionPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 500), (_) async {
      if (_activeDevice == null || _isBusy) return;
      final rev = _repo.pollRevision();
      if (rev != _lastRevision) {
        _lastRevision = rev;
        try {
          _activeDevice = await _repo.deviceState();
          _syncAndroidNotification();
          notifyListeners();
        } catch (e, st) {
          AppLogger.error('app', 'Revision poll refresh failed', e, st);
        }
      }
    });
  }

  Future<void> connect(String macAddress) async {
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();
    AppLogger.info('app', 'Connecting to $macAddress');
    try {
      _activeDevice = await _repo.connect(macAddress);
      _lastRevision = _activeDevice?.revision ?? _repo.pollRevision();
      AppLogger.info('app', 'Connected to ${_activeDevice?.modelName} ($macAddress)');
      _syncAndroidNotification();
    } catch (e, st) {
      AppLogger.error('app', 'Connect to $macAddress failed', e, st);
      _errorMessage = 'Failed to connect: $e';
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<void> disconnect() async {
    _isBusy = true;
    notifyListeners();
    try {
      await _repo.disconnect();
      _activeDevice = null;
      await AndroidRfcommChannel.clearStatusNotification();
    } catch (e) {
      _errorMessage = e.toString();
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<List<ConnectionDescriptor>> discoverDevices(
    String model, {
    required bool isDemo,
  }) async {
    if (!isDemo && AndroidRfcommChannel.isSupported) {
      final granted = await AndroidRfcommChannel.ensurePermissions();
      if (!granted) {
        _errorMessage =
            'Bluetooth permission is required to list paired devices.';
        notifyListeners();
        return const [];
      }
      return AndroidRfcommChannel.listBondedDevices();
    }
    return _repo.listDevices(model, isDemo: isDemo);
  }

  Future<void> pairAndConnect({
    required String macAddress,
    required String model,
    required bool isDemo,
  }) async {
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _repo.pair(
        PairedDevice(macAddress: macAddress, model: model, isDemo: isDemo),
      );
      _pairedDevices = await _repo.pairedDevices();
      _activeDevice = await _repo.connect(macAddress);
      _lastRevision = _activeDevice?.revision ?? _repo.pollRevision();
      _syncAndroidNotification();
    } catch (e) {
      _errorMessage = 'Pairing failed: $e';
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<void> unpair(String macAddress) async {
    try {
      if (_activeDevice?.macAddress == macAddress) {
        await _repo.disconnect();
        _activeDevice = null;
        await AndroidRfcommChannel.clearStatusNotification();
      }
      await _repo.unpair(macAddress);
      _pairedDevices = await _repo.pairedDevices();
      notifyListeners();
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
    }
  }

  Future<void> updateSetting(String settingId, Map<String, dynamic> value) =>
      updateSettings([(settingId: settingId, value: value)]);

  Future<void> updateSettings(
    List<({String settingId, Map<String, dynamic> value})> entries,
  ) async {
    if (_activeDevice == null) return;
    try {
      _activeDevice = await _repo.setSettings(entries);
      _lastRevision = _activeDevice?.revision ?? _repo.pollRevision();
      _errorMessage = null;
      _syncAndroidNotification();
      notifyListeners();
    } catch (e) {
      _errorMessage = 'Failed to apply setting: $e';
      notifyListeners();
    }
  }

  Future<void> saveQuickPreset(String name) async {
    if (_activeDevice == null || name.trim().isEmpty) return;
    await _runQuickPreset({'action': 'save', 'name': name.trim()});
  }

  Future<void> activateQuickPreset(String name) async {
    if (_activeDevice == null) return;
    await _runQuickPreset({'action': 'activate', 'name': name});
  }

  Future<void> toggleQuickPresetField({
    required String name,
    required String settingId,
    required bool isEnabled,
  }) async {
    if (_activeDevice == null) return;
    await _runQuickPreset({
      'action': 'toggleField',
      'name': name,
      'settingId': settingId,
      'isEnabled': isEnabled,
    });
  }

  Future<void> deleteQuickPreset(String name) async {
    if (_activeDevice == null) return;
    await _runQuickPreset({'action': 'delete', 'name': name});
  }

  Future<void> _runQuickPreset(Map<String, dynamic> payload) async {
    try {
      _activeDevice = await _repo.quickPresetAction(payload);
      _lastRevision = _activeDevice?.revision ?? _repo.pollRevision();
      _syncAndroidNotification();
      notifyListeners();
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
    }
  }

  void _syncAndroidNotification() {
    if (!AndroidRfcommChannel.isSupported) return;
    final d = _activeDevice;
    if (d == null || !d.isConnected) {
      AndroidRfcommChannel.clearStatusNotification();
      return;
    }
    final parts = <String>[];
    final left = d.setting('batteryLevelLeft');
    final right = d.setting('batteryLevelRight');
    final single = d.setting('batteryLevel');
    if (left is InformationSetting && right is InformationSetting) {
      parts.add('L ${left.translatedValue} • R ${right.translatedValue}');
    } else if (single is InformationSetting) {
      parts.add('Battery ${single.translatedValue}');
    }
    final ambient = d.setting('ambientSoundMode');
    if (ambient is SelectSetting) {
      parts.add(ambient.select.labelFor(ambient.value));
    }
    AndroidRfcommChannel.updateStatusNotification(
      title: d.modelName,
      body: parts.isEmpty ? 'Connected' : parts.join('  |  '),
    );
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }
}
