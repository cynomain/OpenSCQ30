import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/android_rfcomm_channel.dart';
import '../data/openscq30_repository.dart';
import '../models/openscq30_models.dart';
import 'app_logger.dart';

class AppController extends ChangeNotifier {
  AppController({OpenSCQ30Repository? repository})
      : _repo = repository ?? createOpenSCQ30Repository();

  final OpenSCQ30Repository _repo;

  static const _kLiveNotification = 'live_notification_enabled';

  bool _isLoading = true;
  bool _isBusy = false;
  bool _isReconnecting = false;
  bool _userDisconnected = false;
  bool _disposed = false;
  bool _liveNotificationEnabled = false;
  int _reconnectGen = 0;
  String? _pendingAmbientMode;
  String? _errorMessage;
  List<DeviceModelInfo> _models = const [];
  List<PairedDevice> _pairedDevices = const [];
  DeviceStateSnapshot? _activeDevice;
  Timer? _pollTimer;
  StreamSubscription<Map<Object?, Object?>>? _androidEventsSub;
  int _lastRevision = 0;

  bool get isLoading => _isLoading;
  bool get isBusy => _isBusy;
  bool get isReconnecting => _isReconnecting;
  bool get liveNotificationEnabled => _liveNotificationEnabled;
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
    bool autoConnect = true,
    bool enablePolling = true,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      unawaited(_loadPreferences());
      _listenAndroidSystemActions();
      final dbPath = _repo.isNativeBackend ? await _resolveDbPath() : ':memory:';
      AppLogger.info('app', 'Initializing repository (native=${_repo.isNativeBackend}, db=$dbPath)');
      await _repo.init(dbPath);
      _models = await _repo.deviceModels();
      _pairedDevices = await _repo.pairedDevices();
      AppLogger.info('app', 'Loaded ${_models.length} models, ${_pairedDevices.length} paired devices');

      if (_pairedDevices.isNotEmpty && autoConnect) {
        await connect(_pairedDevices.first.macAddress, silent: true);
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
      if (_disposed || _activeDevice == null || _isBusy || _isReconnecting) {
        return;
      }
      final rev = _repo.pollRevision();
      if (rev != _lastRevision) {
        _lastRevision = rev;
        try {
          final latest = await _repo.deviceState();
          if (_disposed) return;
          if (latest == null) {
            if (!_userDisconnected && _activeDevice != null) {
              _markDisconnectedAndReconnect(_activeDevice!.macAddress);
            }
            return;
          }
          _activeDevice = latest;
          _syncAndroidNotification();
          notifyListeners();
          if (!latest.isConnected && !_userDisconnected) {
            _scheduleAutoReconnect(latest.macAddress);
          }
        } catch (e, st) {
          AppLogger.error('app', 'Revision poll refresh failed', e, st);
        }
      }
    });
  }

  void _cancelReconnect() {
    _reconnectGen++;
    _isReconnecting = false;
  }

  void _markDisconnectedAndReconnect(String macAddress) {
    final current = _activeDevice;
    if (current != null && current.isConnected) {
      _activeDevice = DeviceStateSnapshot(
        macAddress: current.macAddress,
        model: current.model,
        modelName: current.modelName,
        isConnected: false,
        revision: current.revision,
        categories: current.categories,
        categoryTitles: current.categoryTitles,
        settingTitles: current.settingTitles,
        quickPresets: current.quickPresets,
      );
    }
    _syncAndroidNotification();
    _scheduleAutoReconnect(macAddress);
  }

  Future<void> _scheduleAutoReconnect(String macAddress) async {
    if (_disposed || _userDisconnected || _isReconnecting) return;
    final gen = ++_reconnectGen;
    _isReconnecting = true;
    _errorMessage = null;
    notifyListeners();
    AppLogger.info(
      'app',
      'Connection dropped for $macAddress; starting auto-reconnect (codec switch / RFCOMM drop)',
    );

    const delays = [
      Duration(milliseconds: 1500),
      Duration(milliseconds: 2000),
      Duration(milliseconds: 3000),
      Duration(milliseconds: 4000),
      Duration(milliseconds: 5000),
    ];

    for (var i = 0; i < delays.length; i++) {
      await Future<void>.delayed(delays[i]);
      if (_disposed || _userDisconnected || gen != _reconnectGen) return;
      AppLogger.info(
        'app',
        'Auto-reconnect attempt ${i + 1}/${delays.length} for $macAddress',
      );
      try {
        final snapshot = await _repo.connect(macAddress);
        if (_disposed || _userDisconnected || gen != _reconnectGen) return;
        _activeDevice = snapshot;
        _lastRevision = snapshot.revision;
        _isReconnecting = false;
        _errorMessage = null;
        AppLogger.info('app', 'Auto-reconnected to ${snapshot.modelName}');
        _syncAndroidNotification();
        notifyListeners();
        _flushPendingAmbientMode();
        return;
      } catch (e) {
        AppLogger.warn(
          'app',
          'Auto-reconnect attempt ${i + 1} failed: $e',
        );
      }
    }

    if (!_disposed && gen == _reconnectGen) {
      _isReconnecting = false;
      notifyListeners();
    }
  }

  Future<void> connect(String macAddress, {bool silent = false}) async {
    _cancelReconnect();
    _userDisconnected = false;
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();
    AppLogger.info('app', 'Connecting to $macAddress');
    try {
      _activeDevice = await _repo.connect(macAddress);
      _lastRevision = _activeDevice?.revision ?? _repo.pollRevision();
      AppLogger.info('app', 'Connected to ${_activeDevice?.modelName} ($macAddress)');
      _syncAndroidNotification();
      _flushPendingAmbientMode();
    } catch (e, st) {
      AppLogger.error('app', 'Connect to $macAddress failed', e, st);
      if (!silent) {
        _errorMessage =
            'Device unavailable. Make sure it is powered on and connected via Bluetooth.';
      }
    } finally {
      _isBusy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> disconnect() async {
    _userDisconnected = true;
    _cancelReconnect();
    _isBusy = true;
    notifyListeners();
    try {
      await _repo.disconnect();
      _activeDevice = null;
      _syncAndroidNotification();
    } catch (e) {
      _errorMessage = e.toString();
    } finally {
      _isBusy = false;
      if (!_disposed) notifyListeners();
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
    _cancelReconnect();
    _userDisconnected = false;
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
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> unpair(String macAddress) async {
    try {
      if (_activeDevice?.macAddress == macAddress) {
        _userDisconnected = true;
        _cancelReconnect();
        await _repo.disconnect();
        _activeDevice = null;
        _syncAndroidNotification();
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
    final current = _activeDevice;
    if (current == null) return;
    if (_isReconnecting) return;
    if (!current.isConnected) {
      _scheduleAutoReconnect(current.macAddress);
      return;
    }
    try {
      _activeDevice = await _repo.setSettings(entries);
      _lastRevision = _activeDevice?.revision ?? _repo.pollRevision();
      _errorMessage = null;
      _syncAndroidNotification();
      notifyListeners();
      if (_activeDevice != null && !_activeDevice!.isConnected) {
        _scheduleAutoReconnect(_activeDevice!.macAddress);
      }
    } catch (e) {
      AppLogger.warn('app', 'setSettings error (checking connection): $e');
      final latest = await _safeDeviceState();
      if (latest == null || !latest.isConnected || _looksLikeDisconnect(e)) {
        _markDisconnectedAndReconnect(current.macAddress);
      } else {
        _errorMessage = 'Failed to apply setting: $e';
        notifyListeners();
      }
    }
  }

  Future<DeviceStateSnapshot?> _safeDeviceState() async {
    try {
      return await _repo.deviceState();
    } catch (_) {
      return null;
    }
  }

  bool _looksLikeDisconnect(Object error) {
    final s = error.toString().toLowerCase();
    return s.contains('disconnect') ||
        s.contains('timed out') ||
        s.contains('closed') ||
        s.contains('broken pipe') ||
        s.contains('socket');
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

  Future<void> _loadPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getBool(_kLiveNotification);
      if (saved != null && saved != _liveNotificationEnabled && !_disposed) {
        _liveNotificationEnabled = saved;
        notifyListeners();
        _syncAndroidNotification();
      }
    } catch (_) {}
  }

  void setLiveNotificationEnabled(bool enabled) {
    if (_liveNotificationEnabled == enabled) return;
    _liveNotificationEnabled = enabled;
    if (enabled) {
      unawaited(AndroidRfcommChannel.ensureLiveNotificationReady());
    }
    notifyListeners();
    _syncAndroidNotification();
    unawaited(_saveLiveNotification(enabled));
  }

  Future<void> _saveLiveNotification(bool enabled) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kLiveNotification, enabled);
    } catch (_) {}
  }

  void _listenAndroidSystemActions() {
    if (!AndroidRfcommChannel.isSupported || _androidEventsSub != null) return;
    _androidEventsSub = AndroidRfcommChannel.inboundEvents.listen((event) {
      if (event['type'] == 'setAmbientMode' && event['mode'] is String) {
        setAmbientModeByKind(event['mode'] as String);
      }
    });
  }

  void _flushPendingAmbientMode() {
    final pending = _pendingAmbientMode;
    if (pending == null) return;
    _pendingAmbientMode = null;
    unawaited(setAmbientModeByKind(pending));
  }

  /// Switches the active device's ambient sound mode by normalized kind
  /// (`'anc'`, `'normal'`, `'transparency'`, or `'cycle'`).
  Future<void> setAmbientModeByKind(String kind) async {
    final device = _activeDevice;
    if (device == null || !device.isConnected) {
      _pendingAmbientMode = kind;
      return;
    }
    final ambient = device.setting('ambientSoundMode');
    if (ambient is! SelectSetting || ambient.select.options.isEmpty) return;

    String targetKind = kind.toLowerCase();
    if (targetKind == 'cycle') {
      final cur = _ambientKindOf(ambient.value);
      targetKind = switch (cur) {
        'anc' => 'normal',
        'normal' => 'transparency',
        _ => 'anc',
      };
    }

    final match = ambient.select.options.where((opt) {
      return _ambientKindOf(opt) == targetKind;
    }).firstOrNull;
    if (match == null) return;
    await updateSetting('ambientSoundMode', encodeSettingValue('string', match));
  }

  String _ambientKindOf(String value) {
    final low = value.toLowerCase();
    if (low.contains('noisecanceling')) return 'anc';
    if (low.contains('transparency')) return 'transparency';
    if (low.contains('normal')) return 'normal';
    return '';
  }

  void _syncAndroidNotification() {
    if (!AndroidRfcommChannel.isSupported) return;
    final d = _activeDevice;
    if (d == null || !d.isConnected) {
      AndroidRfcommChannel.syncSystemSurfaces(
        connected: false,
        deviceName: 'OpenSC',
        batteryText: '',
        ambientMode: '',
        liveNotification: false,
      );
      return;
    }
    final batteryParts = <String>[];
    final left = d.setting('batteryLevelLeft');
    final right = d.setting('batteryLevelRight');
    final caseBat = d.setting('caseBatteryLevel');
    final single = d.setting('batteryLevel');
    if (left is InformationSetting && right is InformationSetting) {
      batteryParts.add('L ${left.translatedValue} • R ${right.translatedValue}');
      if (caseBat is InformationSetting) {
        batteryParts.add('Case ${caseBat.translatedValue}');
      }
    } else if (single is InformationSetting) {
      batteryParts.add('Battery ${single.translatedValue}');
    }
    final ambient = d.setting('ambientSoundMode');
    final ambientKind =
        ambient is SelectSetting ? _ambientKindOf(ambient.value) : '';
    AndroidRfcommChannel.syncSystemSurfaces(
      connected: true,
      deviceName: d.modelName,
      batteryText: batteryParts.join(' • '),
      ambientMode: ambientKind,
      liveNotification: _liveNotificationEnabled,
    );
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelReconnect();
    _pollTimer?.cancel();
    _androidEventsSub?.cancel();
    super.dispose();
  }
}
