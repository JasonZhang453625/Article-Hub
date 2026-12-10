import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memora/shared/utils/app_log.dart';

void main() {
  late Directory dir;

  setUp(() async {
    await AppLog.resetForTest();
    dir = await Directory.systemTemp.createTemp('app_log_test');
  });

  tearDown(() async {
    await AppLog.resetForTest();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  test('redacts credentials from messages', () {
    final text = AppLog.redact(
      'Authorization: Bearer abc.def-123 key=sk-abcdefghijkl '
      '{"apiKey": "secret-value", "token":"t0ken"} password=hunter2',
    );
    expect(text, isNot(contains('abc.def-123')));
    expect(text, isNot(contains('sk-abcdefghijkl')));
    expect(text, isNot(contains('secret-value')));
    expect(text, isNot(contains('t0ken')));
    expect(text, isNot(contains('hunter2')));
    expect(text, contains('[redacted]'));
  });

  test('keeps recent entries bounded and writes to file', () async {
    await AppLog.init(directory: dir);
    for (var i = 0; i < AppLog.maxMemoryEntries + 20; i++) {
      AppLog.info('t', 'entry $i');
    }
    AppLog.error('t', StateError('boom'), StackTrace.current);
    await AppLog.flush();

    expect(AppLog.recent.length, AppLog.maxMemoryEntries);
    final content = await File('${dir.path}/app.log').readAsString();
    expect(content, contains('entry 0'));
    expect(content, contains('StateError'));
  });

  test('global handlers route uncaught errors into the log', () {
    final previousFlutter = FlutterError.onError;
    final previousPlatform = PlatformDispatcher.instance.onError;
    addTearDown(() {
      FlutterError.onError = previousFlutter;
      PlatformDispatcher.instance.onError = previousPlatform;
    });

    AppLog.installGlobalHandlers();
    // Replace the presenter so the test does not print the failure.
    final installed = FlutterError.onError!;
    FlutterError.onError = (details) {
      final saved = FlutterError.presentError;
      FlutterError.presentError = (_) {};
      try {
        installed(details);
      } finally {
        FlutterError.presentError = saved;
      }
    };

    FlutterError.onError!(
      FlutterErrorDetails(exception: ArgumentError('framework failure')),
    );
    final handled = PlatformDispatcher.instance.onError!(
      StateError('async failure'),
      StackTrace.current,
    );

    expect(handled, isTrue);
    expect(AppLog.recent.any((l) => l.contains('framework failure')), isTrue);
    expect(AppLog.recent.any((l) => l.contains('async failure')), isTrue);
  });
}
