import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Lightweight app-wide diagnostics log.
///
/// - Keeps the most recent entries in memory ([recent]).
/// - Appends to `<app support>/logs/app.log` (rotated to `app.log.1`) on
///   platforms with a file system.
/// - Redacts credentials before anything is stored.
/// - Never throws: logging must not be able to break the code it observes.
class AppLog {
  AppLog._();

  static const int maxMemoryEntries = 200;
  static const int maxFileBytes = 512 * 1024;
  static const int _maxMessageChars = 2000;
  static const int _maxStackLines = 20;

  static final Queue<String> _recent = Queue<String>();
  static File? _file;
  static int _fileBytes = 0;
  static Future<void> _writeChain = Future<void>.value();

  /// Most recent entries, oldest first.
  static List<String> get recent => List.unmodifiable(_recent);

  /// Path of the active log file, or null when file logging is unavailable.
  static String? get filePath => _file?.path;

  /// Opens the log file. Safe to call more than once; failures leave the log
  /// memory-only.
  static Future<void> init({Directory? directory}) async {
    if (_file != null) return;
    if (directory == null && kIsWeb) return;
    try {
      final base = directory ?? await getApplicationSupportDirectory();
      final logDir = directory != null
          ? base
          : Directory('${base.path}${Platform.pathSeparator}logs');
      await logDir.create(recursive: true);
      final file = File('${logDir.path}${Platform.pathSeparator}app.log');
      var size = await file.exists() ? await file.length() : 0;
      if (size > maxFileBytes) {
        await _rotate(file);
        size = 0;
      }
      _file = file;
      _fileBytes = size;
      // Persist anything logged before the file was ready.
      for (final line in _recent) {
        _enqueueWrite('$line\n');
      }
    } catch (_) {
      _file = null;
    }
  }

  /// Persisted log text (previous + current file), newest last, clipped to the
  /// last [maxChars]. Falls back to the in-memory entries when no file exists.
  static Future<String> readAll({int maxChars = 64 * 1024}) async {
    await _writeChain;
    final file = _file;
    var text = '';
    if (file != null) {
      try {
        final old = File('${file.path}.1');
        final buffer = StringBuffer();
        if (await old.exists()) {
          buffer.write(utf8.decode(await old.readAsBytes(), allowMalformed: true));
        }
        if (await file.exists()) {
          buffer.write(
            utf8.decode(await file.readAsBytes(), allowMalformed: true),
          );
        }
        text = buffer.toString();
      } catch (_) {
        text = '';
      }
    }
    if (text.trim().isEmpty) text = _recent.join('\n');
    if (text.length > maxChars) {
      text = text.substring(text.length - maxChars);
      final firstBreak = text.indexOf('\n');
      if (firstBreak >= 0 && firstBreak < text.length - 1) {
        text = text.substring(firstBreak + 1);
      }
    }
    return text.trim();
  }

  static void info(String tag, String message) =>
      _add('INFO', tag, message, null);

  static void warn(String tag, Object error, [StackTrace? stackTrace]) =>
      _add('WARN', tag, error, stackTrace);

  static void error(String tag, Object error, [StackTrace? stackTrace]) =>
      _add('ERROR', tag, error, stackTrace);

  /// Routes uncaught Flutter framework and async errors into the log while
  /// keeping the default console reporting.
  static void installGlobalHandlers() {
    final previousFlutterHandler = FlutterError.onError;
    FlutterError.onError = (details) {
      error('flutter', details.exception, details.stack);
      if (previousFlutterHandler != null) {
        previousFlutterHandler(details);
      } else {
        FlutterError.presentError(details);
      }
    };
    PlatformDispatcher.instance.onError = (exception, stack) {
      error('platform', exception, stack);
      return true;
    };
  }

  @visibleForTesting
  static Future<void> resetForTest() async {
    await _writeChain;
    _recent.clear();
    _file = null;
    _fileBytes = 0;
    _writeChain = Future<void>.value();
  }

  /// Completes once all queued file writes have finished.
  @visibleForTesting
  static Future<void> flush() => _writeChain;

  /// Removes credentials from [input]. Applied to every stored/sent entry.
  static String redact(String input) {
    var text = input;
    text = text.replaceAllMapped(
      RegExp(r'Bearer\s+[A-Za-z0-9._~+/=-]+', caseSensitive: false),
      (_) => 'Bearer [redacted]',
    );
    text = text.replaceAll(RegExp(r'sk-[A-Za-z0-9_-]{8,}'), 'sk-[redacted]');
    text = text.replaceAllMapped(
      RegExp(
        r'''(api[_-]?key|access[_-]?token|refresh[_-]?token|token|authorization|secret|password)(["']?\s*[:=]\s*["']?)[^\s"',&}]+''',
        caseSensitive: false,
      ),
      (m) => '${m.group(1)}${m.group(2)}[redacted]',
    );
    return text;
  }

  static void _add(String level, String tag, Object message, StackTrace? st) {
    try {
      final buffer = StringBuffer(
        '${DateTime.now().toIso8601String()} $level [$tag] ',
      );
      if (message is String) {
        buffer.write(message);
      } else {
        buffer.write('${message.runtimeType}: $message');
      }
      var line = redact(buffer.toString());
      if (line.length > _maxMessageChars) {
        line = '${line.substring(0, _maxMessageChars)}…';
      }
      if (st != null) {
        final frames = st
            .toString()
            .split('\n')
            .where((l) => l.trim().isNotEmpty)
            .take(_maxStackLines)
            .join('\n');
        line = '$line\n${redact(frames)}';
      }
      _recent.addLast(line);
      while (_recent.length > maxMemoryEntries) {
        _recent.removeFirst();
      }
      developer.log(line, name: 'memora');
      if (kDebugMode) debugPrint(line);
      _enqueueWrite('$line\n');
    } catch (_) {
      // Logging must never throw.
    }
  }

  static void _enqueueWrite(String text) {
    final file = _file;
    if (file == null) return;
    _writeChain = _writeChain.then((_) async {
      try {
        if (_fileBytes > maxFileBytes) {
          await _rotate(file);
          _fileBytes = 0;
        }
        await file.writeAsString(text, mode: FileMode.append, flush: true);
        _fileBytes += text.length;
      } catch (_) {
        // Drop the entry; file logging is best-effort.
      }
    });
  }

  static Future<void> _rotate(File file) async {
    final old = File('${file.path}.1');
    if (await old.exists()) await old.delete();
    if (await file.exists()) await file.rename(old.path);
  }
}
