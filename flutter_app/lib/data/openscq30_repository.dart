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
import 'demo_fallback_repository.dart';

export 'demo_fallback_repository.dart';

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
  void dispose() {}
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

typedef _BoolNoArgNative = ffi.Bool Function();
typedef _BoolNoArgDart = bool Function();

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
        _rfcommHasOutbound =
            lib.lookupFunction<_BoolNoArgNative, _BoolNoArgDart>(
                'openscq30_rfcomm_has_outbound'),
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
  final _NoArgJsonDart _disconnect;
  final _NoArgJsonDart _deviceState;
  final _PollRevDart _pollRevision;
  final _OneStrJsonDart _connectForeignStart;
  final _NoArgJsonDart _connectForeignPoll;
  final _OneStrJsonDart _rfcommSelectUuid;
  final _SocketReadyDart _rfcommSocketReady;
  final _OneStrJsonDart _rfcommPushInbound;
  final _BoolNoArgDart _rfcommHasOutbound;
  final _NoArgJsonDart _rfcommDrainOutbound;
  final _NoArgJsonDart _rfcommNotifyDisconnected;

  StreamSubscription<Map<Object?, Object?>>? _androidRxSub;
  Timer? _androidTxTimer;
  bool _drainingOutbound = false;
  bool _pumpRunning = false;
  int _idlePumpTicks = 0;
  int _connectGen = 0;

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
    final data = await _callWithStringAsync('openscq30_connect', macAddress)
        as Map<String, dynamic>;
    return DeviceStateSnapshot.fromJson(data);
  }

  Future<DeviceStateSnapshot> _connectAndroidRfcomm(String macAddress) async {
    final gen = ++_connectGen;
    await _stopAndroidPump();
    final granted = await AndroidRfcommChannel.ensurePermissions();
    if (gen != _connectGen) {
      throw StateError('Connection superseded by a newer request');
    }
    if (!granted) {
      throw StateError('Bluetooth permission denied');
    }

    try {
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
              _wakeOutboundPump();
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
        if (gen != _connectGen) {
          throw StateError('Connection superseded by a newer request');
        }
        await _drainOutboundOnce();
        if (gen != _connectGen) {
          throw StateError('Connection superseded by a newer request');
        }
        final poll = _unwrap(_connectForeignPoll()) as Map<String, dynamic>;
        final status = poll['status'] as String;
        if (status == 'needSocket') {
          try {
            final targetMac = poll['macAddress'] as String? ?? macAddress;
            String uuid;
            if (poll['needsDynamicUuid'] == true) {
              final uuids = await AndroidRfcommChannel.getDeviceUuids(targetMac);
              if (gen != _connectGen) {
                throw StateError('Connection superseded by a newer request');
              }
              uuid = _callWithString(_rfcommSelectUuid, jsonEncode(uuids))
                  as String;
            } else {
              uuid = poll['constantUuid'] as String;
            }
            await AndroidRfcommChannel.openSocket(targetMac, uuid);
            if (gen != _connectGen) {
              throw StateError('Connection superseded by a newer request');
            }
            _unwrap(_rfcommSocketReady(true, ffi.nullptr));
          } catch (e) {
            if (gen != _connectGen) rethrow;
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
          throw StateError(poll['error']?.toString() ?? 'RFCOMM connect failed');
        }
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }

      throw StateError('Timed out connecting to $macAddress via Android RFCOMM');
    } catch (_) {
      if (gen == _connectGen) {
        await _stopAndroidPump();
      }
      rethrow;
    }
  }

  void _startOutboundPump() {
    _pumpRunning = true;
    _idlePumpTicks = 0;
    _scheduleNextPumpTick();
  }

  void _wakeOutboundPump() {
    if (!_pumpRunning) return;
    _idlePumpTicks = 0;
    unawaited(_drainOutboundOnce());
    _scheduleNextPumpTick();
  }

  void _scheduleNextPumpTick() {
    _androidTxTimer?.cancel();
    if (!_pumpRunning) return;
    // Poll fast (15ms) during active traffic, then back off to 150ms when idle.
    final delay = _idlePumpTicks < 20
        ? const Duration(milliseconds: 15)
        : const Duration(milliseconds: 150);
    _androidTxTimer = Timer(delay, () async {
      if (!_pumpRunning) return;
      final sent = await _drainOutboundOnce();
      if (!_pumpRunning) return;
      if (sent) {
        _idlePumpTicks = 0;
      } else if (_idlePumpTicks < 20) {
        _idlePumpTicks++;
      }
      _scheduleNextPumpTick();
    });
  }

  void _safeNotifyDisconnected() {
    try {
      _unwrap(_rfcommNotifyDisconnected());
    } catch (e) {
      AppLogger.warn('rfcomm', 'notifyDisconnected failed: $e');
    }
  }

  Future<bool> _drainOutboundOnce() async {
    if (_drainingOutbound || !_rfcommHasOutbound()) return false;
    _drainingOutbound = true;
    var hadTraffic = false;
    try {
      final res = _unwrap(_rfcommDrainOutbound()) as Map<String, dynamic>;
      final packets = (res['packets'] as List<dynamic>? ?? const []);
      hadTraffic = packets.isNotEmpty;
      for (final pkt in packets) {
        final bytes = Uint8List.fromList((pkt as List<dynamic>).cast<int>());
        try {
          await AndroidRfcommChannel.writePacket(bytes);
        } catch (e) {
          AppLogger.warn('rfcomm', 'Write failed (device likely disconnected): $e');
          _safeNotifyDisconnected();
          await _stopAndroidPump();
          return hadTraffic;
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
    return hadTraffic;
  }

  Future<void> _stopAndroidPump() async {
    _pumpRunning = false;
    _androidTxTimer?.cancel();
    _androidTxTimer = null;
    await _androidRxSub?.cancel();
    _androidRxSub = null;
    await AndroidRfcommChannel.closeSocket();
  }

  @override
  Future<void> disconnect() async {
    _connectGen++;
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
    final future = _callWithStringAsync('openscq30_set_settings', payload);
    _wakeOutboundPump();
    final data = await future as Map<String, dynamic>;
    return DeviceStateSnapshot.fromJson(data);
  }

  @override
  Future<DeviceStateSnapshot> quickPresetAction(
      Map<String, dynamic> action) async {
    final future = _callWithStringAsync(
      'openscq30_quick_preset_action',
      jsonEncode(action),
    );
    _wakeOutboundPump();
    final data = await future as Map<String, dynamic>;
    return DeviceStateSnapshot.fromJson(data);
  }

  @override
  void dispose() {
    _connectGen++;
    unawaited(_stopAndroidPump());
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

