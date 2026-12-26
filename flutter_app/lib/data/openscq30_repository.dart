import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../models/openscq30_models.dart';
import '../state/app_logger.dart';
import 'android_rfcomm_channel.dart';

abstract class OpenSCQ30Repository {
  bool get isNativeBackend;
  String? get backendStatusMessage;

  Future<void> init(String dbPath);
  Future<List<DeviceModelInfo>> deviceModels();
  Future<List<PairedDevice>> pairedDevices();
  Future<void> pair(PairedDevice device);
  Future<void> unpair(String macAddress);
  Future<List<ConnectionDescriptor>> listDevices(
    String model, {
    required bool isDemo,
  });
  Future<DeviceStateSnapshot> connect(String macAddress);
  Future<void> disconnect();
  Future<DeviceStateSnapshot?> deviceState();
  Future<DeviceStateSnapshot> setSettings(
    List<({String settingId, Map<String, dynamic> value})> entries,
  );
  Future<DeviceStateSnapshot> quickPresetAction(Map<String, dynamic> action);
  int pollRevision();
  List<String> getNativeLogs();
}

typedef _FreeStringNative = ffi.Void Function(ffi.Pointer<Utf8>);
typedef _FreeStringDart = void Function(ffi.Pointer<Utf8>);

typedef _NoArgJsonNative = ffi.Pointer<Utf8> Function();
typedef _NoArgJsonDart = ffi.Pointer<Utf8> Function();

typedef _OneStrJsonNative = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>);
typedef _OneStrJsonDart = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>);

typedef _ListDevicesNative = ffi.Pointer<Utf8> Function(
  ffi.Pointer<Utf8>,
  ffi.Bool,
);
typedef _ListDevicesDart = ffi.Pointer<Utf8> Function(
  ffi.Pointer<Utf8>,
  bool,
);

typedef _SocketReadyNative = ffi.Pointer<Utf8> Function(
  ffi.Bool,
  ffi.Pointer<Utf8>,
);
typedef _SocketReadyDart = ffi.Pointer<Utf8> Function(
  bool,
  ffi.Pointer<Utf8>,
);

typedef _PollRevNative = ffi.Uint64 Function();
typedef _PollRevDart = int Function();

/// Loads `openscq30_flutter_ffi` via `dart:ffi` when available, otherwise falls
/// back to an in-memory Liberty 4 NC preview so UI development and widget tests
/// work out of the box even before compiling the Rust shared library.
OpenSCQ30Repository createOpenSCQ30Repository() {
  try {
    final repo = FfiOpenSCQ30Repository.open();
    AppLogger.info('ffi', 'Loaded native openscq30_flutter_ffi library');
    return repo;
  } catch (e, st) {
    AppLogger.warn('ffi', 'Native library unavailable, using demo fallback: $e');
    AppLogger.error('ffi', 'Library load stack', e, st);
    return DemoFallbackRepository(
      fallbackReason: 'Native Rust library unavailable ($e). Using built-in demo.',
    );
  }
}

class FfiOpenSCQ30Repository implements OpenSCQ30Repository {
  FfiOpenSCQ30Repository._(this._libraryPath, ffi.DynamicLibrary lib)
      : _freeString =
            lib.lookupFunction<_FreeStringNative, _FreeStringDart>(
                'openscq30_free_string'),
        _getLogs = lib.lookupFunction<_NoArgJsonNative, _NoArgJsonDart>(
            'openscq30_get_logs'),
        _init = lib.lookupFunction<_OneStrJsonNative, _OneStrJsonDart>(
            'openscq30_init'),
        _deviceModels =
            lib.lookupFunction<_NoArgJsonNative, _NoArgJsonDart>(
                'openscq30_device_models'),
        _pairedDevices =
            lib.lookupFunction<_NoArgJsonNative, _NoArgJsonDart>(
                'openscq30_paired_devices'),
        _pair = lib.lookupFunction<_OneStrJsonNative, _OneStrJsonDart>(
            'openscq30_pair'),
        _unpair = lib.lookupFunction<_OneStrJsonNative, _OneStrJsonDart>(
            'openscq30_unpair'),
        _listDevices =
            lib.lookupFunction<_ListDevicesNative, _ListDevicesDart>(
                'openscq30_list_devices'),
        _connect = lib.lookupFunction<_OneStrJsonNative, _OneStrJsonDart>(
            'openscq30_connect'),
        _disconnect =
            lib.lookupFunction<_NoArgJsonNative, _NoArgJsonDart>(
                'openscq30_disconnect'),
        _deviceState =
            lib.lookupFunction<_NoArgJsonNative, _NoArgJsonDart>(
                'openscq30_device_state'),
        _pollRevision = lib.lookupFunction<_PollRevNative, _PollRevDart>(
            'openscq30_poll_revision'),
        _connectForeignStart =
            lib.lookupFunction<_OneStrJsonNative, _OneStrJsonDart>(
                'openscq30_connect_foreign_start'),
        _connectForeignPoll =
            lib.lookupFunction<_NoArgJsonNative, _NoArgJsonDart>(
                'openscq30_connect_foreign_poll'),
        _rfcommSelectUuid =
            lib.lookupFunction<_OneStrJsonNative, _OneStrJsonDart>(
                'openscq30_rfcomm_select_uuid'),
        _rfcommSocketReady =
            lib.lookupFunction<_SocketReadyNative, _SocketReadyDart>(
                'openscq30_rfcomm_socket_ready'),
        _rfcommPushInbound =
            lib.lookupFunction<_OneStrJsonNative, _OneStrJsonDart>(
                'openscq30_rfcomm_push_inbound'),
        _rfcommDrainOutbound =
            lib.lookupFunction<_NoArgJsonNative, _NoArgJsonDart>(
                'openscq30_rfcomm_drain_outbound'),
        _rfcommNotifyDisconnected =
            lib.lookupFunction<_NoArgJsonNative, _NoArgJsonDart>(
                'openscq30_rfcomm_notify_disconnected');

  factory FfiOpenSCQ30Repository.open() {
    final candidates = _libraryCandidates();
    Object? lastError;
    for (final path in candidates) {
      try {
        return FfiOpenSCQ30Repository._(path, ffi.DynamicLibrary.open(path));
      } catch (e) {
        lastError = e;
      }
    }
    throw StateError('Failed to open openscq30_flutter_ffi: $lastError');
  }

  static List<String> _libraryCandidates() {
    if (Platform.isWindows) {
      return [
        'openscq30_flutter_ffi.dll',
        '../target/release/openscq30_flutter_ffi.dll',
        '../target/debug/openscq30_flutter_ffi.dll',
      ];
    }
    if (Platform.isAndroid) {
      return ['libopenscq30_flutter_ffi.so'];
    }
    if (Platform.isMacOS) {
      return [
        'libopenscq30_flutter_ffi.dylib',
        '../target/release/libopenscq30_flutter_ffi.dylib',
        '../target/debug/libopenscq30_flutter_ffi.dylib',
      ];
    }
    return [
      'libopenscq30_flutter_ffi.so',
      '../target/release/libopenscq30_flutter_ffi.so',
      '../target/debug/libopenscq30_flutter_ffi.so',
    ];
  }

  final String _libraryPath;
  final _FreeStringDart _freeString;
  final _NoArgJsonDart _getLogs;
  final _OneStrJsonDart _init;
  final _NoArgJsonDart _deviceModels;
  final _NoArgJsonDart _pairedDevices;
  final _OneStrJsonDart _pair;
  final _OneStrJsonDart _unpair;
  final _ListDevicesDart _listDevices;
  final _OneStrJsonDart _connect;
  final _NoArgJsonDart _disconnect;
  final _NoArgJsonDart _deviceState;
  final _PollRevDart _pollRevision;
  final _OneStrJsonDart _connectForeignStart;
  final _NoArgJsonDart _connectForeignPoll;
  final _OneStrJsonDart _rfcommSelectUuid;
  final _SocketReadyDart _rfcommSocketReady;
  final _OneStrJsonDart _rfcommPushInbound;
  final _NoArgJsonDart _rfcommDrainOutbound;
  final _NoArgJsonDart _rfcommNotifyDisconnected;

  StreamSubscription<Map<Object?, Object?>>? _androidRxSub;
  Timer? _androidTxTimer;
  bool _drainingOutbound = false;

  @override
  bool get isNativeBackend => true;

  @override
  String? get backendStatusMessage => null;

  dynamic _unwrap(ffi.Pointer<Utf8> ptr) {
    if (ptr == ffi.nullptr) {
      throw StateError('FFI returned null pointer');
    }
    try {
      final raw = ptr.toDartString();
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      if (decoded['ok'] != true) {
        throw StateError(decoded['error']?.toString() ?? 'Unknown FFI error');
      }
      return decoded['data'];
    } finally {
      _freeString(ptr);
    }
  }

  dynamic _callWithString(_OneStrJsonDart fn, String arg) {
    final cStr = arg.toNativeUtf8();
    try {
      return _unwrap(fn(cStr));
    } finally {
      malloc.free(cStr);
    }
  }

  // Run blocking FFI calls off the UI isolate so Android's RFCOMM TX/RX pump
  // on the main isolate can flush packets and deliver ACKs without deadlocking.
  Future<dynamic> _callWithStringAsync(String symbol, String arg) async {
    final libPath = _libraryPath;
    if (_androidTxTimer != null) {
      unawaited(Future<void>.delayed(
        const Duration(milliseconds: 5),
        _drainOutboundOnce,
      ));
    }
    final raw = await Isolate.run(() {
      final lib = ffi.DynamicLibrary.open(libPath);
      final fn = lib.lookupFunction<_OneStrJsonNative, _OneStrJsonDart>(symbol);
      final free = lib.lookupFunction<_FreeStringNative, _FreeStringDart>(
          'openscq30_free_string');
      final cStr = arg.toNativeUtf8();
      try {
        final ptr = fn(cStr);
        if (ptr == ffi.nullptr) {
          throw StateError('FFI returned null pointer');
        }
        try {
          return ptr.toDartString();
        } finally {
          free(ptr);
        }
      } finally {
        malloc.free(cStr);
      }
    });
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    if (decoded['ok'] != true) {
      throw StateError(decoded['error']?.toString() ?? 'Unknown FFI error');
    }
    return decoded['data'];
  }

  @override
  Future<void> init(String dbPath) async {
    _callWithString(_init, dbPath);
  }

  @override
  Future<List<DeviceModelInfo>> deviceModels() async {
    final data = _unwrap(_deviceModels()) as List<dynamic>;
    return data
        .map((e) => DeviceModelInfo.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<List<PairedDevice>> pairedDevices() async {
    final data = _unwrap(_pairedDevices()) as List<dynamic>;
    return data
        .map((e) => PairedDevice.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> pair(PairedDevice device) async {
    _callWithString(_pair, jsonEncode(device.toJson()));
  }

  @override
  Future<void> unpair(String macAddress) async {
    _callWithString(_unpair, macAddress);
  }

  @override
  Future<List<ConnectionDescriptor>> listDevices(
    String model, {
    required bool isDemo,
  }) async {
    final cModel = model.toNativeUtf8();
    try {
      final data = _unwrap(_listDevices(cModel, isDemo)) as List<dynamic>;
      return data
          .map((e) => ConnectionDescriptor.fromJson(e as Map<String, dynamic>))
          .toList();
    } finally {
      malloc.free(cModel);
    }
  }

  @override
  Future<DeviceStateSnapshot> connect(String macAddress) async {
    if (AndroidRfcommChannel.isSupported) {
      final devices = await pairedDevices();
      final target =
          devices.where((d) => d.macAddress == macAddress).firstOrNull;
      if (target != null && !target.isDemo) {
        return _connectAndroidRfcomm(macAddress);
      }
    }
    final data = _callWithString(_connect, macAddress) as Map<String, dynamic>;
    return DeviceStateSnapshot.fromJson(data);
  }

  Future<DeviceStateSnapshot> _connectAndroidRfcomm(String macAddress) async {
    await _stopAndroidPump();
    final granted = await AndroidRfcommChannel.ensurePermissions();
    if (!granted) {
      throw StateError('Bluetooth permission denied');
    }

    _androidRxSub = AndroidRfcommChannel.inboundEvents.listen(
      (event) {
        try {
          final type = event['type'] as String?;
          if (type == 'data') {
            final rawBytes = event['bytes'];
            if (rawBytes is Uint8List) {
              _callWithString(_rfcommPushInbound, jsonEncode(rawBytes.toList()));
            } else if (rawBytes is List) {
              _callWithString(_rfcommPushInbound, jsonEncode(rawBytes));
            }
          } else if (type == 'disconnected') {
            _safeNotifyDisconnected();
          }
        } catch (e) {
          AppLogger.warn('rfcomm', 'Inbound event error ignored: $e');
        }
      },
      onError: (Object e) {
        AppLogger.warn('rfcomm', 'Inbound stream error: $e');
        _safeNotifyDisconnected();
      },
    );

    _callWithString(_connectForeignStart, macAddress);
    _startOutboundPump();

    final deadline = DateTime.now().add(const Duration(seconds: 20));
    while (DateTime.now().isBefore(deadline)) {
      await _drainOutboundOnce();
      final poll = _unwrap(_connectForeignPoll()) as Map<String, dynamic>;
      final status = poll['status'] as String;
      if (status == 'needSocket') {
        try {
          final targetMac = poll['macAddress'] as String? ?? macAddress;
          String uuid;
          if (poll['needsDynamicUuid'] == true) {
            final uuids = await AndroidRfcommChannel.getDeviceUuids(targetMac);
            uuid = _callWithString(_rfcommSelectUuid, jsonEncode(uuids))
                as String;
          } else {
            uuid = poll['constantUuid'] as String;
          }
          await AndroidRfcommChannel.openSocket(targetMac, uuid);
          _unwrap(_rfcommSocketReady(true, ffi.nullptr));
        } catch (e) {
          final errPtr = e.toString().toNativeUtf8();
          try {
            _unwrap(_rfcommSocketReady(false, errPtr));
          } finally {
            malloc.free(errPtr);
          }
        }
      } else if (status == 'connected') {
        final state = await deviceState();
        if (state == null) {
          throw StateError('Connected but device snapshot is null');
        }
        return state;
      } else if (status == 'error') {
        await _stopAndroidPump();
        throw StateError(poll['error']?.toString() ?? 'RFCOMM connect failed');
      }
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }

    await _stopAndroidPump();
    throw StateError('Timed out connecting to $macAddress via Android RFCOMM');
  }

  void _startOutboundPump() {
    _androidTxTimer?.cancel();
    _androidTxTimer = Timer.periodic(
      const Duration(milliseconds: 15),
      (_) => _drainOutboundOnce(),
    );
  }

  void _safeNotifyDisconnected() {
    try {
      _unwrap(_rfcommNotifyDisconnected());
    } catch (e) {
      AppLogger.warn('rfcomm', 'notifyDisconnected failed: $e');
    }
  }

  Future<void> _drainOutboundOnce() async {
    if (_drainingOutbound) return;
    _drainingOutbound = true;
    try {
      final res = _unwrap(_rfcommDrainOutbound()) as Map<String, dynamic>;
      final packets = (res['packets'] as List<dynamic>? ?? const []);
      for (final pkt in packets) {
        final bytes = Uint8List.fromList((pkt as List<dynamic>).cast<int>());
        try {
          await AndroidRfcommChannel.writePacket(bytes);
        } catch (e) {
          AppLogger.warn('rfcomm', 'Write failed (device likely disconnected): $e');
          _safeNotifyDisconnected();
          await _stopAndroidPump();
          return;
        }
      }
      if (res['closeRequested'] == true) {
        await _stopAndroidPump();
      }
    } catch (e) {
      AppLogger.warn('rfcomm', 'Outbound drain error: $e');
    } finally {
      _drainingOutbound = false;
    }
  }

  Future<void> _stopAndroidPump() async {
    _androidTxTimer?.cancel();
    _androidTxTimer = null;
    await _androidRxSub?.cancel();
    _androidRxSub = null;
    await AndroidRfcommChannel.closeSocket();
  }

  @override
  Future<void> disconnect() async {
    await _stopAndroidPump();
    _unwrap(_disconnect());
  }

  @override
  Future<DeviceStateSnapshot?> deviceState() async {
    final data = _unwrap(_deviceState());
    if (data == null) return null;
    return DeviceStateSnapshot.fromJson(data as Map<String, dynamic>);
  }

  @override
  Future<DeviceStateSnapshot> setSettings(
    List<({String settingId, Map<String, dynamic> value})> entries,
  ) async {
    final payload = jsonEncode([
      for (final e in entries) {'settingId': e.settingId, 'value': e.value},
    ]);
    final data = await _callWithStringAsync('openscq30_set_settings', payload)
        as Map<String, dynamic>;
    return DeviceStateSnapshot.fromJson(data);
  }

  @override
  Future<DeviceStateSnapshot> quickPresetAction(
      Map<String, dynamic> action) async {
    final data = await _callWithStringAsync(
      'openscq30_quick_preset_action',
      jsonEncode(action),
    ) as Map<String, dynamic>;
    return DeviceStateSnapshot.fromJson(data);
  }

  @override
  int pollRevision() => _pollRevision();

  @override
  List<String> getNativeLogs() {
    try {
      final data = _unwrap(_getLogs()) as List<dynamic>;
      return data.cast<String>();
    } catch (e) {
      return ['[dart][ERROR][ffi] Failed to read native logs: $e'];
    }
  }
}

/// Pure-Dart fallback mirroring `openscq30-lib`'s demo Liberty 4 NC so widget
/// tests and host previews without the compiled native library remain functional.
class DemoFallbackRepository implements OpenSCQ30Repository {
  DemoFallbackRepository({this.fallbackReason});

  final String? fallbackReason;
  int _revision = 1;
  String? _connectedMac;

  final List<PairedDevice> _paired = [];

  String _ambientMode = 'noiseCanceling';
  String _ancMode = 'manual';
  int _manualAnc = 5;
  String _transparencyMode = 'fullyTransparent';
  bool _windNoiseSuppression = true;
  bool _gamingMode = false;
  bool _touchTone = true;
  bool _wearingDetection = true;
  bool _ldac = true;
  bool _dualConnections = true;
  String _autoPowerOff = '30m';
  String _leftDoublePress = 'playPause';
  String _rightDoublePress = 'nextSong';
  String _leftLongPress = 'ambientSoundMode';
  String _rightLongPress = 'ambientSoundMode';
  String? _presetEq = 'soundcoreSignature';
  String? _customEq;
  final Map<String, List<int>> _customEqProfiles = {
    'Warm Vocal': [10, 15, 25, 30, 20, 10, 0, -5],
  };
  List<int> _eqBands = [0, 0, 0, 0, 0, 0, 0, 0];
  final List<QuickPresetModel> _quickPresets = [
    QuickPresetModel(
      name: 'Commute Max ANC',
      fields: [
        QuickPresetFieldModel(
          settingId: 'ambientSoundMode',
          value: encodeSettingValue('string', 'noiseCanceling'),
          isEnabled: true,
        ),
        QuickPresetFieldModel(
          settingId: 'manualNoiseCanceling',
          value: encodeSettingValue('i32', 5),
          isEnabled: true,
        ),
      ],
    ),
    QuickPresetModel(
      name: 'Office Focus',
      fields: [
        QuickPresetFieldModel(
          settingId: 'ambientSoundMode',
          value: encodeSettingValue('string', 'transparency'),
          isEnabled: true,
        ),
      ],
    ),
  ];

  static const _eqPresets = <String, List<int>>{
    'soundcoreSignature': [0, 0, 0, 0, 0, 0, 0, 0],
    'acoustic': [40, 10, 20, 20, 40, 40, 40, 20],
    'bassBooster': [40, 30, 10, 0, 0, 0, 0, 0],
    'bassReducer': [-40, -30, -10, 0, 0, 0, 0, 0],
    'classical': [30, 30, -20, -20, 0, 20, 30, 40],
    'podcast': [-30, 20, 40, 40, 30, 20, 0, -20],
    'electronic': [25, 20, -10, 10, 25, 10, 25, 20],
  };

  @override
  bool get isNativeBackend => false;

  @override
  String? get backendStatusMessage => fallbackReason;

  @override
  Future<void> init(String dbPath) async {}

  @override
  Future<List<DeviceModelInfo>> deviceModels() async => const [
        DeviceModelInfo(
            model: 'SoundcoreA3947', name: 'Soundcore Liberty 4 NC'),
        DeviceModelInfo(model: 'SoundcoreA3040', name: 'Soundcore Space Q45'),
        DeviceModelInfo(model: 'SoundcoreA3028', name: 'Soundcore Life Q30'),
        DeviceModelInfo(model: 'SoundcoreA3035', name: 'Soundcore Space One'),
        DeviceModelInfo(
            model: 'SoundcoreA3954', name: 'Soundcore Liberty 4 Pro'),
      ];

  @override
  Future<List<PairedDevice>> pairedDevices() async => List.unmodifiable(_paired);

  @override
  Future<void> pair(PairedDevice device) async {
    _paired.removeWhere((d) => d.macAddress == device.macAddress);
    _paired.add(device);
  }

  @override
  Future<void> unpair(String macAddress) async {
    _paired.removeWhere((d) => d.macAddress == macAddress);
    if (_connectedMac == macAddress) _connectedMac = null;
  }

  @override
  Future<List<ConnectionDescriptor>> listDevices(
    String model, {
    required bool isDemo,
  }) async =>
      [
        ConnectionDescriptor(
          name: '$model (Demo)',
          macAddress: '00:11:22:33:44:55',
        ),
      ];

  @override
  Future<DeviceStateSnapshot> connect(String macAddress) async {
    _connectedMac = macAddress;
    _revision++;
    return _buildSnapshot();
  }

  @override
  Future<void> disconnect() async {
    _connectedMac = null;
    _revision++;
  }

  @override
  Future<DeviceStateSnapshot?> deviceState() async =>
      _connectedMac == null ? null : _buildSnapshot();

  @override
  Future<DeviceStateSnapshot> setSettings(
    List<({String settingId, Map<String, dynamic> value})> entries,
  ) async {
    for (final e in entries) {
      final v = e.value['value'];
      switch (e.settingId) {
        case 'ambientSoundMode':
          _ambientMode = v as String;
        case 'noiseCancelingMode':
          _ancMode = v as String;
        case 'manualNoiseCanceling':
          _manualAnc = (v as num).toInt();
        case 'transparencyMode':
          _transparencyMode = v as String;
        case 'windNoiseSuppression':
          _windNoiseSuppression = v as bool;
        case 'gamingMode':
          _gamingMode = v as bool;
        case 'touchTone':
          _touchTone = v as bool;
        case 'wearingDetection':
          _wearingDetection = v as bool;
        case 'ldac':
          _ldac = v as bool;
        case 'dualConnections':
          _dualConnections = v as bool;
        case 'autoPowerOff':
          _autoPowerOff = v as String;
        case 'leftDoublePress':
          _leftDoublePress = v as String;
        case 'rightDoublePress':
          _rightDoublePress = v as String;
        case 'leftLongPress':
          _leftLongPress = v as String;
        case 'rightLongPress':
          _rightLongPress = v as String;
        case 'presetEqualizerProfile':
          _presetEq = v as String?;
          _customEq = null;
          if (_presetEq != null && _eqPresets.containsKey(_presetEq)) {
            _eqBands = List<int>.from(_eqPresets[_presetEq]!);
          }
        case 'customEqualizerProfile':
          if (e.value['type'] == 'modifiableSelectCommand' && v is Map) {
            final cmd = v['type'] as String?;
            final name = v['name'] as String?;
            if (cmd == 'add' && name != null && name.isNotEmpty) {
              _customEqProfiles[name] = List<int>.from(_eqBands);
              _customEq = name;
              _presetEq = null;
            } else if (cmd == 'remove' && name != null) {
              _customEqProfiles.remove(name);
              if (_customEq == name) _customEq = null;
            }
          } else {
            _customEq = v as String?;
            _presetEq = null;
            if (_customEq != null && _customEqProfiles.containsKey(_customEq)) {
              _eqBands = List<int>.from(_customEqProfiles[_customEq]!);
            }
          }
        case 'importCustomEqualizerProfiles':
          if (v is String && v.trim().isNotEmpty) {
            try {
              final parsed = jsonDecode(v);
              if (parsed is List) {
                for (final item in parsed) {
                  if (item is Map &&
                      item['name'] is String &&
                      item['volumeAdjustments'] is List) {
                    _customEqProfiles[item['name'] as String] =
                        (item['volumeAdjustments'] as List)
                            .map((n) => ((n as num).toDouble() * 10).round())
                            .toList();
                  }
                }
              } else if (parsed is Map<String, dynamic>) {
                for (final entry in parsed.entries) {
                  if (entry.value is List) {
                    _customEqProfiles[entry.key] = (entry.value as List)
                        .map((n) => (n as num).toInt())
                        .toList();
                  }
                }
              }
            } catch (_) {}
          }
        case 'volumeAdjustments':
          _eqBands =
              (v as List<dynamic>).map((n) => (n as num).toInt()).toList();
          _presetEq = null;
          _customEq = null;
      }
    }
    _revision++;
    return _buildSnapshot();
  }

  @override
  Future<DeviceStateSnapshot> quickPresetAction(
      Map<String, dynamic> action) async {
    final kind = action['action'] as String;
    final name = action['name'] as String;
    if (kind == 'save') {
      _quickPresets.removeWhere((p) => p.name == name);
      _quickPresets.add(QuickPresetModel(
        name: name,
        fields: [
          QuickPresetFieldModel(
            settingId: 'ambientSoundMode',
            value: encodeSettingValue('string', _ambientMode),
            isEnabled: true,
          ),
          QuickPresetFieldModel(
            settingId: 'manualNoiseCanceling',
            value: encodeSettingValue('i32', _manualAnc),
            isEnabled: true,
          ),
          QuickPresetFieldModel(
            settingId: 'windNoiseSuppression',
            value: encodeSettingValue('bool', _windNoiseSuppression),
            isEnabled: false,
          ),
          QuickPresetFieldModel(
            settingId: 'volumeAdjustments',
            value: encodeSettingValue('i16Vec', List<int>.from(_eqBands)),
            isEnabled: true,
          ),
        ],
      ));
    } else if (kind == 'toggleField') {
      final settingId = action['settingId'] as String;
      final isEnabled = action['isEnabled'] as bool;
      final idx = _quickPresets.indexWhere((p) => p.name == name);
      if (idx >= 0) {
        final existing = _quickPresets[idx];
        _quickPresets[idx] = QuickPresetModel(
          name: existing.name,
          fields: [
            for (final f in existing.fields)
              f.settingId == settingId
                  ? QuickPresetFieldModel(
                      settingId: f.settingId,
                      value: f.value,
                      isEnabled: isEnabled,
                    )
                  : f,
          ],
        );
      }
    } else if (kind == 'delete') {
      _quickPresets.removeWhere((p) => p.name == name);
    } else if (kind == 'activate') {
      final preset = _quickPresets.where((p) => p.name == name).firstOrNull;
      if (preset != null) {
        await setSettings([
          for (final f in preset.fields)
            if (f.isEnabled) (settingId: f.settingId, value: f.value),
        ]);
      }
    }
    _revision++;
    return _buildSnapshot();
  }

  @override
  int pollRevision() => _revision;

  @override
  List<String> getNativeLogs() => const ['[demo] Pure-Dart demo repository active'];

  DeviceStateSnapshot _buildSnapshot() {
    const eqSpec = EqualizerSpec(
      bandHz: [100, 200, 400, 800, 1600, 3200, 6400, 12800],
      fractionDigits: 1,
      min: -60,
      max: 60,
    );
    const buttonOptions = SelectOptions(
      options: [
        'playPause',
        'nextSong',
        'previousSong',
        'volumeUp',
        'volumeDown',
        'ambientSoundMode',
        'voiceAssistant',
        'none',
      ],
      localizedOptions: [
        'Play / Pause',
        'Next Track',
        'Previous Track',
        'Volume Up',
        'Volume Down',
        'Ambient Sound Mode',
        'Voice Assistant',
        'Disabled',
      ],
    );
    final paired = _paired
        .where((d) => d.macAddress == _connectedMac)
        .firstOrNull;
    final model = paired?.model ?? 'SoundcoreA3947';
    return DeviceStateSnapshot(
      macAddress: _connectedMac ?? '00:11:22:33:44:55',
      model: model,
      modelName: model == 'SoundcoreA3947'
          ? 'Soundcore Liberty 4 NC'
          : model,
      isConnected: true,
      revision: _revision,
      categories: {
        'general': {
          'batteryLevelLeft': const InformationSetting(
              value: '85%', translatedValue: '85%'),
          'isChargingLeft': const InformationSetting(
              value: 'false', translatedValue: 'Not Charging'),
          'batteryLevelRight': const InformationSetting(
              value: '90%', translatedValue: '90%'),
          'isChargingRight': const InformationSetting(
              value: 'false', translatedValue: 'Not Charging'),
          'caseBatteryLevel': const InformationSetting(
              value: '60%', translatedValue: '60%'),
        },
        'soundModes': {
          'ambientSoundMode': SelectSetting(
            select: const SelectOptions(
              options: ['noiseCanceling', 'normal', 'transparency'],
              localizedOptions: ['Noise Canceling', 'Normal', 'Transparency'],
            ),
            value: _ambientMode,
          ),
          if (_ambientMode == 'noiseCanceling')
            'noiseCancelingMode': SelectSetting(
              select: const SelectOptions(
                options: ['adaptive', 'manual', 'transportation'],
                localizedOptions: ['Adaptive', 'Manual', 'Transportation'],
              ),
              value: _ancMode,
            ),
          if (_ambientMode == 'noiseCanceling' && _ancMode == 'manual')
            'manualNoiseCanceling': RangeSetting(
              min: 1,
              max: 5,
              step: 1,
              value: _manualAnc,
            ),
          if (_ambientMode == 'transparency')
            'transparencyMode': SelectSetting(
              select: const SelectOptions(
                options: ['fullyTransparent', 'vocalMode'],
                localizedOptions: ['Fully Transparent', 'Vocal Mode'],
              ),
              value: _transparencyMode,
            ),
          'windNoiseSuppression': ToggleSetting(value: _windNoiseSuppression),
        },
        'equalizer': {
          'presetEqualizerProfile': PresetEqSelectSetting(
            spec: eqSpec,
            select: const SelectOptions(
              options: [
                'soundcoreSignature',
                'acoustic',
                'bassBooster',
                'bassReducer',
                'classical',
                'podcast',
                'electronic',
              ],
              localizedOptions: [
                'Signature',
                'Acoustic',
                'Bass Booster',
                'Bass Reducer',
                'Classical',
                'Podcast',
                'Electronic',
              ],
            ),
            presets: _eqPresets.values.toList(),
            value: _presetEq,
          ),
          'volumeAdjustments': EqualizerSetting(
            spec: eqSpec,
            readOnly: false,
            values: List<int>.from(_eqBands),
          ),
          'customEqualizerProfile': ModifiableSelectSetting(
            select: SelectOptions(
              options: _customEqProfiles.keys.toList(),
              localizedOptions: _customEqProfiles.keys.toList(),
            ),
            value: _customEq,
          ),
        },
        'equalizerImportExport': {
          'exportCustomEqualizerProfilesOutput': InformationSetting(
            value: jsonEncode(_customEqProfiles),
            translatedValue: jsonEncode(_customEqProfiles),
          ),
          'importCustomEqualizerProfiles': const ImportStringSetting(
            confirmationMessage:
                'Import custom equalizer profiles? Existing names will be updated.',
          ),
        },
        'buttonConfiguration': {
          'leftDoublePress':
              SelectSetting(select: buttonOptions, value: _leftDoublePress),
          'rightDoublePress':
              SelectSetting(select: buttonOptions, value: _rightDoublePress),
          'leftLongPress':
              SelectSetting(select: buttonOptions, value: _leftLongPress),
          'rightLongPress':
              SelectSetting(select: buttonOptions, value: _rightLongPress),
        },
        'miscellaneous': {
          'gamingMode': ToggleSetting(value: _gamingMode),
          'ldac': ToggleSetting(value: _ldac),
          'wearingDetection': ToggleSetting(value: _wearingDetection),
          'touchTone': ToggleSetting(value: _touchTone),
          'dualConnections': ToggleSetting(value: _dualConnections),
          'autoPowerOff': SelectSetting(
            select: const SelectOptions(
              options: ['30m', '60m', '90m', '120m', 'never'],
              localizedOptions: ['30 min', '60 min', '90 min', '2 hours', 'Never'],
            ),
            value: _autoPowerOff,
          ),
        },
        'deviceInformation': {
          'firmwareVersionLeft': const InformationSetting(
              value: '04.86', translatedValue: '04.86'),
          'firmwareVersionRight': const InformationSetting(
              value: '04.86', translatedValue: '04.86'),
          'serialNumber': const InformationSetting(
              value: 'A3947DEMO0001', translatedValue: 'A3947DEMO0001'),
        },
      },
      categoryTitles: const {
        'general': 'General',
        'soundModes': 'Sound Modes',
        'equalizer': 'Equalizer',
        'buttonConfiguration': 'Touch Controls',
        'miscellaneous': 'Smart Features',
        'deviceInformation': 'Device Info',
      },
      settingTitles: const {
        'ambientSoundMode': 'Ambient Sound Mode',
        'noiseCancelingMode': 'ANC Mode',
        'manualNoiseCanceling': 'ANC Strength',
        'transparencyMode': 'Transparency Style',
        'windNoiseSuppression': 'Wind Noise Reduction',
        'presetEqualizerProfile': 'Soundcore Presets',
        'volumeAdjustments': '8-Band Equalizer',
        'leftDoublePress': 'Double Tap',
        'rightDoublePress': 'Double Tap',
        'leftLongPress': 'Hold 2s',
        'rightLongPress': 'Hold 2s',
        'gamingMode': 'Low-Latency Gaming Mode',
        'ldac': 'LDAC Hi-Res Audio',
        'wearingDetection': 'Wearing Detection',
        'touchTone': 'Touch Feedback Tone',
        'dualConnections': 'Multipoint Dual Connections',
        'autoPowerOff': 'Auto Power Off',
        'firmwareVersionLeft': 'Left Firmware',
        'firmwareVersionRight': 'Right Firmware',
        'serialNumber': 'Serial Number',
      },
      quickPresets: List.unmodifiable(_quickPresets),
    );
  }
}
