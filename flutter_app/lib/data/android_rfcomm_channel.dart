import 'dart:io';

import 'package:flutter/services.dart';

import '../models/openscq30_models.dart';

/// Platform channel bridge for Android Bluetooth Classic RFCOMM sockets and
/// persistent device status notification (handled by MainActivity.kt).
class AndroidRfcommChannel {
  static const _method = MethodChannel('com.oppzippy.openscq30/bluetooth');
  static const _events = EventChannel('com.oppzippy.openscq30/bluetooth_rx');

  static bool get isSupported => Platform.isAndroid;

  static Stream<Map<Object?, Object?>> get inboundEvents => _events
      .receiveBroadcastStream()
      .where((e) => e is Map)
      .cast<Map<Object?, Object?>>();

  static Future<bool> ensurePermissions() async {
    if (!isSupported) return true;
    try {
      return await _method.invokeMethod<bool>('ensurePermissions') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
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
    } on PlatformException {
      return const [];
    } on MissingPluginException {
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
    } on PlatformException {
      return const [];
    } on MissingPluginException {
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
    } catch (_) {}
  }

  static Future<void> syncSystemSurfaces({
    required bool connected,
    required String deviceName,
    required String batteryText,
    required String ambientMode,
    required bool showNotification,
  }) async {
    if (!isSupported) return;
    try {
      await _method.invokeMethod<bool>('syncSystemSurfaces', {
        'connected': connected,
        'deviceName': deviceName,
        'batteryText': batteryText,
        'ambientMode': ambientMode,
        'showNotification': showNotification,
      });
    } catch (_) {}
  }

  static Future<void> updateStatusNotification({
    required String title,
    required String body,
  }) async {
    if (!isSupported) return;
    try {
      await _method.invokeMethod<bool>('updateStatusNotification', {
        'title': title,
        'body': body,
      });
    } catch (_) {}
  }

  static Future<void> clearStatusNotification() async {
    if (!isSupported) return;
    try {
      await _method.invokeMethod<bool>('clearStatusNotification');
    } catch (_) {}
  }
}
