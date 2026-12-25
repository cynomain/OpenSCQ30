import 'dart:collection';

import 'package:flutter/foundation.dart';

/// In-memory + console structured logger for Dart, FFI, and Android RFCOMM
/// events so users can inspect or copy full diagnostic logs right from the app.
class AppLogger {
  AppLogger._();

  static const int _maxLines = 500;
  static final ListQueue<String> _entries = ListQueue<String>(_maxLines);

  static void info(String tag, String message) => _add('INFO', tag, message);
  static void warn(String tag, String message) => _add('WARN', tag, message);
  static void error(String tag, String message, [Object? err, StackTrace? st]) {
    final buf = StringBuffer(message);
    if (err != null) buf.write(' | error=$err');
    if (st != null) buf.write('\n$st');
    _add('ERROR', tag, buf.toString());
  }

  static void _add(String level, String tag, String message) {
    final ts = DateTime.now().toIso8601String();
    final line = '[$ts][dart][$level][$tag] $message';
    if (_entries.length >= _maxLines) {
      _entries.removeFirst();
    }
    _entries.addLast(line);
    debugPrint(line);
  }

  static List<String> get dartLines => List.unmodifiable(_entries);

  static void clear() => _entries.clear();
}
