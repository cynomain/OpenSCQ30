import 'dart:async';
import 'dart:convert';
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
  static const _kLastConnectedMac = 'last_connected_mac';
  static const _kDeviceNicknames = 'device_nicknames';

  bool _isLoading = true;
  bool _isBusy = false;
  bool _isReconnecting = false;
  bool _userDisconnected = false;
  bool _disposed = false;
  bool _pollInFlight = false;
  bool _liveNotificationEnabled = false;
  bool _liveNotificationModified = false;
  String? _lastConnectedMac;
  final Map<String, String> _deviceNicknames = {};
  int _connGen = 0;
  int _reconnectGen = 0;
  String? _pendingAmbientMode;
  String? _pendingTransferUri;
  String? _errorMessage;
  List<DeviceModelInfo> _models = const [];
  List<PairedDevice> _pairedDevices = const [];
  DeviceStateSnapshot? _activeDevice;
  Timer? _pollTimer;
  StreamSubscription<Map<Object?, Object?>>? _androidEventsSub;
  int _lastRevision = 0;

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  bool get isLoading => _isLoading;
  bool get isBusy => _isBusy;
  bool get isReconnecting => _isReconnecting;
  bool get liveNotificationEnabled => _liveNotificationEnabled;
  String? get lastConnectedMac => _lastConnectedMac;
  Map<String, String> get deviceNicknames => Map.unmodifiable(_deviceNicknames);
  String? get pendingTransferUri => _pendingTransferUri;
  String? get errorMessage => _errorMessage;
  bool get isNativeBackend => _repo.isNativeBackend;
  String? get backendStatusMessage => _repo.backendStatusMessage;
  List<DeviceModelInfo> get models => _models;
  List<PairedDevice> get pairedDevices => _pairedDevices;
  DeviceStateSnapshot? get activeDevice => _activeDevice;

  String? nicknameFor(String macAddress) => _deviceNicknames[macAddress];

  String displayNameFor(String macAddress, String fallback) {
    final nick = _deviceNicknames[macAddress]?.trim();
    return (nick != null && nick.isNotEmpty) ? nick : fallback;
  }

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
    _safeNotify();
    try {
      final prefsFuture = _loadPreferences();
      _listenAndroidSystemActions();
      final dbPath = _repo.isNativeBackend ? await _resolveDbPath() : ':memory:';
      AppLogger.info('app', 'Initializing repository (native=${_repo.isNativeBackend}, db=$dbPath)');
      await _repo.init(dbPath);
      if (_disposed) return;
      _models = await _repo.deviceModels();
      _pairedDevices = await _repo.pairedDevices();
      if (_disposed) return;
      AppLogger.info('app', 'Loaded ${_models.length} models, ${_pairedDevices.length} paired devices');

      if (_pairedDevices.isNotEmpty && autoConnect) {
        if (_pairedDevices.length > 1) {
          await prefsFuture.timeout(
            const Duration(milliseconds: 200),
            onTimeout: () {},
          );
          if (_disposed) return;
        } else {
          unawaited(prefsFuture);
        }
        final preferred = _pairedDevices
                .where((d) => d.macAddress == _lastConnectedMac)
                .firstOrNull ??
            _pairedDevices.first;
        await connect(preferred.macAddress, silent: true);
      } else {
        unawaited(prefsFuture);
      }

      if (enablePolling && !_disposed) {
        _startRevisionPolling();
      }
    } catch (e, st) {
      AppLogger.error('app', 'Initialize failed', e, st);
      _errorMessage = e.toString();
    } finally {
      _isLoading = false;
      _safeNotify();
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
      if (_disposed ||
          _pollInFlight ||
          _activeDevice == null ||
          _isBusy ||
          _isReconnecting) {
        return;
      }
      final rev = _repo.pollRevision();
      if (rev != _lastRevision) {
        final polledMac = _activeDevice!.macAddress;
        final connGen = _connGen;
        _pollInFlight = true;
        try {
          final latest = await _repo.deviceState();
          if (_disposed || _userDisconnected || connGen != _connGen) return;
          if (latest == null) {
            _lastRevision = rev;
            if (_activeDevice?.macAddress == polledMac) {
              _markDisconnectedAndReconnect(polledMac);
            }
            return;
          }
          if (_activeDevice?.macAddress != latest.macAddress) return;
          _lastRevision = rev;
          _activeDevice = latest;
          _syncAndroidNotification();
          _safeNotify();
          if (!latest.isConnected && !_userDisconnected) {
            _scheduleAutoReconnect(latest.macAddress);
          }
        } catch (e, st) {
          AppLogger.error('app', 'Revision poll refresh failed', e, st);
        } finally {
          _pollInFlight = false;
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
    _safeNotify();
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
        _safeNotify();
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
      _safeNotify();
    }
  }

  Future<void> connect(String macAddress, {bool silent = false}) async {
    final gen = ++_connGen;
    _cancelReconnect();
    _userDisconnected = false;
    _isBusy = true;
    _errorMessage = null;
    _safeNotify();
    AppLogger.info('app', 'Connecting to $macAddress');
    try {
      final snapshot = await _repo.connect(macAddress);
      if (_disposed || gen != _connGen) return;
      _activeDevice = snapshot;
      _lastRevision = snapshot.revision;
      _rememberLastConnectedMac(macAddress);
      AppLogger.info('app', 'Connected to ${snapshot.modelName} ($macAddress)');
      _syncAndroidNotification();
      _flushPendingAmbientMode();
    } catch (e, st) {
      if (_disposed || gen != _connGen) return;
      AppLogger.error('app', 'Connect to $macAddress failed', e, st);
      if (!silent) {
        _errorMessage =
            'Device unavailable. Make sure it is powered on and connected via Bluetooth.';
      }
    } finally {
      if (gen == _connGen) {
        _isBusy = false;
        _safeNotify();
      }
    }
  }

  Future<void> disconnect() async {
    final gen = ++_connGen;
    _userDisconnected = true;
    _cancelReconnect();
    _isBusy = true;
    _safeNotify();
    try {
      await _repo.disconnect();
      if (_disposed || gen != _connGen) return;
      _activeDevice = null;
      _syncAndroidNotification();
    } catch (e) {
      if (_disposed || gen != _connGen) return;
      _errorMessage = e.toString();
    } finally {
      if (gen == _connGen) {
        _isBusy = false;
        _safeNotify();
      }
    }
  }

  Future<List<ConnectionDescriptor>> discoverDevices(
    String model, {
    required bool isDemo,
  }) async {
    if (!isDemo && AndroidRfcommChannel.isSupported) {
      final granted = await AndroidRfcommChannel.ensurePermissions();
      if (_disposed) return const [];
      if (!granted) {
        _errorMessage =
            'Bluetooth permission is required to list paired devices.';
        _safeNotify();
        return const [];
      }
      return AndroidRfcommChannel.listBondedDevices();
    }
    return _repo.listDevices(model, isDemo: isDemo);
  }

  Future<bool> pairAndConnect({
    required String macAddress,
    required String model,
    required bool isDemo,
  }) async {
    final gen = ++_connGen;
    _cancelReconnect();
    _userDisconnected = false;
    _isBusy = true;
    _errorMessage = null;
    _safeNotify();
    try {
      await _repo.pair(
        PairedDevice(macAddress: macAddress, model: model, isDemo: isDemo),
      );
      if (_disposed || gen != _connGen) return false;
      _pairedDevices = await _repo.pairedDevices();
      if (_disposed || gen != _connGen) return false;
      final snapshot = await _repo.connect(macAddress);
      if (_disposed || gen != _connGen) return false;
      _activeDevice = snapshot;
      _lastRevision = snapshot.revision;
      _rememberLastConnectedMac(macAddress);
      _syncAndroidNotification();
      _flushPendingAmbientMode();
      return true;
    } catch (e) {
      if (_disposed || gen != _connGen) return false;
      _errorMessage = 'Pairing failed: $e';
      return false;
    } finally {
      if (gen == _connGen) {
        _isBusy = false;
        _safeNotify();
      }
    }
  }

  Future<void> unpair(String macAddress) async {
    try {
      if (_activeDevice?.macAddress == macAddress) {
        _connGen++;
        _userDisconnected = true;
        _cancelReconnect();
        await _repo.disconnect();
        if (_disposed) return;
        _activeDevice = null;
        _syncAndroidNotification();
      }
      await _repo.unpair(macAddress);
      if (_disposed) return;
      _pairedDevices = await _repo.pairedDevices();
      _safeNotify();
    } catch (e) {
      _errorMessage = e.toString();
      _safeNotify();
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
    final connGen = _connGen;
    try {
      final next = await _repo.setSettings(entries);
      if (_disposed ||
          _userDisconnected ||
          connGen != _connGen ||
          _activeDevice?.macAddress != current.macAddress) {
        return;
      }
      if (next.revision < (_activeDevice?.revision ?? 0)) return;
      _activeDevice = next;
      _lastRevision = next.revision;
      _errorMessage = null;
      _syncAndroidNotification();
      _safeNotify();
      if (!next.isConnected && !_userDisconnected) {
        _scheduleAutoReconnect(next.macAddress);
      }
    } catch (e) {
      if (_disposed || _userDisconnected || connGen != _connGen) return;
      AppLogger.warn('app', 'setSettings error (checking connection): $e');
      final latest = await _safeDeviceState();
      if (_disposed || _userDisconnected || connGen != _connGen) return;
      if (latest == null || !latest.isConnected || _looksLikeDisconnect(e)) {
        _markDisconnectedAndReconnect(current.macAddress);
      } else {
        _errorMessage = 'Failed to apply setting: $e';
        _safeNotify();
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
    final connGen = _connGen;
    try {
      final next = await _repo.quickPresetAction(payload);
      if (_disposed || _userDisconnected || connGen != _connGen) return;
      _activeDevice = next;
      _lastRevision = next.revision;
      _syncAndroidNotification();
      _safeNotify();
    } catch (e) {
      if (_disposed) return;
      _errorMessage = e.toString();
      _safeNotify();
    }
  }

  Future<void> _loadPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getBool(_kLiveNotification);
      if (saved != null &&
          !_liveNotificationModified &&
          saved != _liveNotificationEnabled &&
          !_disposed) {
        _liveNotificationEnabled = saved;
      }
      _lastConnectedMac = prefs.getString(_kLastConnectedMac);
      final rawNicknames = prefs.getString(_kDeviceNicknames);
      if (rawNicknames != null && rawNicknames.isNotEmpty) {
        final decoded = jsonDecode(rawNicknames);
        if (decoded is Map) {
          _deviceNicknames.clear();
          for (final e in decoded.entries) {
            if (e.key is String && e.value is String) {
              final v = (e.value as String).trim();
              if (v.isNotEmpty) _deviceNicknames[e.key as String] = v;
            }
          }
        }
      }
      if (!_disposed) {
        _safeNotify();
        _syncAndroidNotification();
      }
    } catch (e) {
      AppLogger.warn('app', 'Failed to load preferences: $e');
    }
  }

  void _rememberLastConnectedMac(String macAddress) {
    if (_lastConnectedMac == macAddress) return;
    _lastConnectedMac = macAddress;
    unawaited(_savePref((p) => p.setString(_kLastConnectedMac, macAddress)));
  }

  void setDeviceNickname(String macAddress, String? nickname) {
    final trimmed = nickname?.trim() ?? '';
    final changed = trimmed.isEmpty
        ? _deviceNicknames.remove(macAddress) != null
        : _deviceNicknames[macAddress] != trimmed;
    if (!changed) return;
    if (trimmed.isNotEmpty) _deviceNicknames[macAddress] = trimmed;
    _safeNotify();
    _syncAndroidNotification();
    unawaited(_savePref(
      (p) => p.setString(_kDeviceNicknames, jsonEncode(_deviceNicknames)),
    ));
  }

  void importDeviceNicknames(Map<String, String> incoming) {
    var changed = false;
    for (final e in incoming.entries) {
      final v = e.value.trim();
      if (v.isNotEmpty && _deviceNicknames[e.key] != v) {
        _deviceNicknames[e.key] = v;
        changed = true;
      }
    }
    if (!changed) return;
    _safeNotify();
    _syncAndroidNotification();
    unawaited(_savePref(
      (p) => p.setString(_kDeviceNicknames, jsonEncode(_deviceNicknames)),
    ));
  }

  Future<void> _savePref(
    Future<void> Function(SharedPreferences prefs) fn,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await fn(prefs);
    } catch (e) {
      AppLogger.warn('app', 'Failed to save preference: $e');
    }
  }

  void setLiveNotificationEnabled(bool enabled) {
    _liveNotificationModified = true;
    if (_liveNotificationEnabled == enabled) return;
    _liveNotificationEnabled = enabled;
    if (enabled) {
      unawaited(AndroidRfcommChannel.ensureLiveNotificationReady());
    }
    _safeNotify();
    _syncAndroidNotification();
    unawaited(_saveLiveNotification(enabled));
  }

  Future<void> _saveLiveNotification(bool enabled) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kLiveNotification, enabled);
    } catch (e) {
      AppLogger.warn('app', 'Failed to save live notification preference: $e');
    }
  }

  void _listenAndroidSystemActions() {
    if (!AndroidRfcommChannel.isSupported || _androidEventsSub != null) return;
    _androidEventsSub = AndroidRfcommChannel.inboundEvents.listen((event) {
      if (event['type'] == 'setAmbientMode' && event['mode'] is String) {
        setAmbientModeByKind(event['mode'] as String);
      } else if (event['type'] == 'activatePreset' && event['name'] is String) {
        _activatePresetFromSystem(event['name'] as String);
      } else if (event['type'] == 'deepLink' && event['uri'] is String) {
        _pendingTransferUri = event['uri'] as String;
        _safeNotify();
      }
    });
  }

  String? consumePendingTransferUri() {
    final uri = _pendingTransferUri;
    _pendingTransferUri = null;
    return uri;
  }

  String? _pendingPresetName;

  Future<void> _activatePresetFromSystem(String name) async {
    final device = _activeDevice;
    if (device == null || !device.isConnected) {
      _pendingPresetName = name;
      return;
    }
    await activateQuickPreset(name);
  }

  void _flushPendingAmbientMode() {
    final pending = _pendingAmbientMode;
    if (pending != null) {
      _pendingAmbientMode = null;
      unawaited(setAmbientModeByKind(pending));
    }
    final pendingPreset = _pendingPresetName;
    if (pendingPreset != null) {
      _pendingPresetName = null;
      unawaited(activateQuickPreset(pendingPreset));
    }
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

  String _eqLabelOf(DeviceStateSnapshot d) {
    final spatialToggle = d.setting('spatialAudio');
    if (spatialToggle is ToggleSetting && spatialToggle.value) {
      return 'Spatial Audio';
    }
    final eqPreset = d.setting('presetEqualizerProfile');
    if (eqPreset is PresetEqSelectSetting && eqPreset.value != null) {
      return eqPreset.select.labelFor(eqPreset.value!);
    }
    final customEq = d.setting('customEqualizerProfile');
    if (customEq is ModifiableSelectSetting && customEq.value != null) {
      return customEq.select.labelFor(customEq.value!);
    }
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
    String batteryLeft = '';
    String batteryRight = '';
    String batteryCase = '';
    String batterySingle = '';
    if (left is InformationSetting && right is InformationSetting) {
      batteryLeft = left.translatedValue;
      batteryRight = right.translatedValue;
      batteryParts.add('L $batteryLeft • R $batteryRight');
      if (caseBat is InformationSetting) {
        batteryCase = caseBat.translatedValue;
        batteryParts.add('Case $batteryCase');
      }
    } else if (single is InformationSetting) {
      batterySingle = single.translatedValue;
      batteryParts.add('Battery $batterySingle');
    }
    final ambient = d.setting('ambientSoundMode');
    final ambientKind =
        ambient is SelectSetting ? _ambientKindOf(ambient.value) : '';
    final presets = d.quickPresets.take(3).map((p) => p.name).toList();
    AndroidRfcommChannel.syncSystemSurfaces(
      connected: true,
      deviceName: displayNameFor(d.macAddress, d.modelName),
      batteryText: batteryParts.join(' • '),
      ambientMode: ambientKind,
      liveNotification: _liveNotificationEnabled,
      batteryLeft: batteryLeft,
      batteryRight: batteryRight,
      batteryCase: batteryCase,
      batterySingle: batterySingle,
      eqLabel: _eqLabelOf(d),
      quickPresets: presets,
    );
  }

  void clearError() {
    _errorMessage = null;
    _safeNotify();
  }

  @override
  void dispose() {
    _disposed = true;
    _connGen++;
    _cancelReconnect();
    _pollTimer?.cancel();
    _androidEventsSub?.cancel();
    _repo.dispose();
    super.dispose();
  }
}
