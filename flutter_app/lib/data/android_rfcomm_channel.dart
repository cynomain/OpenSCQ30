import 'dart:io';

import 'package:flutter/services.dart';

import '../models/openscq30_models.dart';
import '../state/app_logger.dart';

/// Platform channel bridge for Android Bluetooth Classic RFCOMM sockets and
/// persistent device status notification (handled by MainActivity.kt).
class AndroidRfcommChannel {
  static const _method = MethodChannel('com.cynomain.opensc/bluetooth');
  static const _events = EventChannel('com.cynomain.opensc/bluetooth_rx');

  static bool get isSupported => Platform.isAndroid;

  // Cache one broadcast stream so AppController and FfiOpenSCQ30Repository share
  // a single native EventChannel sink instead of overwriting each other.
  static final Stream<Map<Object?, Object?>> inboundEvents = _events
      .receiveBroadcastStream()
      .where((e) => e is Map)
      .cast<Map<Object?, Object?>>();

  static Future<bool> ensurePermissions() async {
    if (!isSupported) return true;
    try {
      return await _method.invokeMethod<bool>('ensurePermissions') ?? false;
    } on PlatformException catch (e) {
      AppLogger.warn('rfcomm', 'ensurePermissions failed: $e');
      return false;
    } on MissingPluginException catch (e) {
      AppLogger.warn('rfcomm', 'ensurePermissions plugin missing: $e');
      return false;
    }
  }

  static Future<List<ConnectionDescriptor>> listBondedDevices() async {
    if (!isSupported) return const [];
    try {
      final raw = await _method.invokeMethod<List<dynamic>>('listBondedDevices');
      if (raw == null) return const [];
      return raw
          .map((e) => ConnectionDescriptor.fromJson(
              Map<String, dynamic>.from(e as Map)))
          .toList();
    } on PlatformException catch (e) {
      AppLogger.warn('rfcomm', 'listBondedDevices failed: $e');
      return const [];
    } on MissingPluginException catch (e) {
      AppLogger.warn('rfcomm', 'listBondedDevices plugin missing: $e');
      return const [];
    }
  }

  static Future<List<String>> getDeviceUuids(String macAddress) async {
    if (!isSupported) return const [];
    try {
      final raw = await _method.invokeMethod<List<dynamic>>(
        'getDeviceUuids',
        {'macAddress': macAddress},
      );
      return raw?.cast<String>() ?? const [];
    } on PlatformException catch (e) {
      AppLogger.warn('rfcomm', 'getDeviceUuids($macAddress) failed: $e');
      return const [];
    } on MissingPluginException catch (e) {
      AppLogger.warn('rfcomm', 'getDeviceUuids plugin missing: $e');
      return const [];
    }
  }

  static Future<void> openSocket(String macAddress, String uuid) async {
    await _method.invokeMethod<bool>('openSocket', {
      'macAddress': macAddress,
      'uuid': uuid,
    });
  }

  static Future<void> writePacket(Uint8List data) async {
    await _method.invokeMethod<bool>('writePacket', {'data': data});
  }

  static Future<void> closeSocket() async {
    if (!isSupported) return;
    try {
      await _method.invokeMethod<bool>('closeSocket');
    } catch (e) {
      AppLogger.warn('rfcomm', 'closeSocket failed: $e');
    }
  }

  static Future<void> syncSystemSurfaces({
    required bool connected,
    required String deviceName,
    required String batteryText,
    required String ambientMode,
    required bool liveNotification,
    String batteryLeft = '',
    String batteryRight = '',
    String batteryCase = '',
    String batterySingle = '',
    String eqLabel = '',
    List<String> quickPresets = const [],
  }) async {
    if (!isSupported) return;
    try {
      await _method.invokeMethod<bool>('syncSystemSurfaces', {
        'connected': connected,
        'deviceName': deviceName,
        'batteryText': batteryText,
        'ambientMode': ambientMode,
        'liveNotification': liveNotification,
        'batteryLeft': batteryLeft,
        'batteryRight': batteryRight,
        'batteryCase': batteryCase,
        'batterySingle': batterySingle,
        'eqLabel': eqLabel,
        'quickPresets': quickPresets,
      });
    } catch (e) {
      AppLogger.warn('rfcomm', 'syncSystemSurfaces failed: $e');
    }
  }

  static Future<void> ensureLiveNotificationReady() async {
    if (!isSupported) return;
    try {
      await _method.invokeMethod<bool>('ensureLiveNotificationReady');
    } catch (e) {
      AppLogger.warn('rfcomm', 'ensureLiveNotificationReady failed: $e');
    }
  }

  static Future<bool> shareText(String text, {String? subject}) async {
    if (!isSupported) return false;
    try {
      return await _method.invokeMethod<bool>('shareText', {
            'text': text,
            'subject': ?subject,
          }) ??
          false;
    } catch (e) {
      AppLogger.warn('rfcomm', 'shareText failed: $e');
      return false;
    }
  }
}
