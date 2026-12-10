import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:memora/data/services/auth_service.dart';
import 'package:memora/data/services/diagnostic_report_service.dart';

import 'conversation_feedback_service_test.dart' show testSession;

void main() {
  test('sends a redacted report to the diagnostics endpoint', () async {
    http.Request? sent;
    final client = MockClient((request) async {
      sent = request;
      return http.Response('{"id":"r1"}', 201);
    });
    final service = DiagnosticReportService(
      getSession: testSession,
      refreshSession: () async => null,
      client: client,
    );

    final result = await service.send(
      log: '2026 ERROR [x] Bearer abc.def failed\n2026 INFO [y] ok',
      platform: 'android',
      appVersion: '2.2.4+20204',
      note: ' stuck ',
    );

    expect(result.isSent, isTrue);
    expect(sent!.method, 'POST');
    expect(sent!.url.path, '/diagnostics/client-reports');
    expect(sent!.headers['Authorization'], startsWith('Bearer '));
    final body = jsonDecode(sent!.body) as Map<String, dynamic>;
    expect(body['platform'], 'android');
    expect(body['appVersion'], '2.2.4+20204');
    expect(body['note'], 'stuck');
    expect(body['entryCount'], 2);
    expect(body['log'], isNot(contains('abc.def')));
  });

  test('reports not-signed-in without calling the network', () async {
    var called = false;
    final service = DiagnosticReportService(
      getSession: () => null,
      refreshSession: () async => null,
      client: MockClient((_) async {
        called = true;
        return http.Response('', 201);
      }),
    );
    final result = await service.send(
      log: 'x',
      platform: 'android',
      appVersion: '1',
    );
    expect(result.status, DiagnosticSendStatus.notSignedIn);
    expect(called, isFalse);
  });

  test('surfaces HTTP and network failures without throwing', () async {
    AuthSession? session() => testSession();
    final http500 = DiagnosticReportService(
      getSession: session,
      refreshSession: () async => null,
      client: MockClient((_) async => http.Response('', 500)),
    );
    final failed = await http500.send(
      log: 'x',
      platform: 'android',
      appVersion: '1',
    );
    expect(failed.status, DiagnosticSendStatus.failed);
    expect(failed.detail, 'HTTP 500');

    final offline = DiagnosticReportService(
      getSession: session,
      refreshSession: () async => null,
      client: MockClient((_) async => throw http.ClientException('offline')),
    );
    final result = await offline.send(
      log: 'x',
      platform: 'android',
      appVersion: '1',
    );
    expect(result.status, DiagnosticSendStatus.failed);
  });
}
