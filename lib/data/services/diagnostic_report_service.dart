import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../config/backend_config.dart';
import '../../shared/utils/app_log.dart';
import 'auth_service.dart';

enum DiagnosticSendStatus { sent, notSignedIn, failed }

class DiagnosticSendResult {
  final DiagnosticSendStatus status;
  final String? detail;

  const DiagnosticSendResult(this.status, [this.detail]);

  bool get isSent => status == DiagnosticSendStatus.sent;
}

/// Sends a user-triggered diagnostics report (redacted app log plus app
/// version and platform) to the Memora backend.
///
/// Nothing is sent automatically: [send] is only called from the explicit
/// "send to developer" action on the diagnostics screen.
class DiagnosticReportService {
  static const int maxLogChars = 64 * 1024;

  final AuthSession? Function() _getSession;
  final Future<AuthSession?> Function() _refreshSession;
  final http.Client _client;
  final Duration timeout;

  DiagnosticReportService({
    required AuthSession? Function() getSession,
    required Future<AuthSession?> Function() refreshSession,
    http.Client? client,
    this.timeout = const Duration(seconds: 20),
  }) : _getSession = getSession,
       _refreshSession = refreshSession,
       _client = client ?? http.Client();

  Future<DiagnosticSendResult> send({
    required String log,
    required String platform,
    required String appVersion,
    String? note,
  }) async {
    if (!BackendConfig.isConfigured) {
      return const DiagnosticSendResult(
        DiagnosticSendStatus.failed,
        'backend_not_configured',
      );
    }
    var session = _getSession();
    if (session == null) {
      return const DiagnosticSendResult(DiagnosticSendStatus.notSignedIn);
    }
    if (!session.hasValidAccessToken) {
      session = await _refreshSession();
      if (session == null) {
        return const DiagnosticSendResult(DiagnosticSendStatus.notSignedIn);
      }
    }

    final trimmedLog = log.length > maxLogChars
        ? log.substring(log.length - maxLogChars)
        : log;
    final trimmedNote = note?.trim();
    final body = jsonEncode({
      'platform': platform,
      'appVersion': appVersion,
      'log': AppLog.redact(trimmedLog),
      'entryCount': '\n'.allMatches(trimmedLog).length + 1,
      if (trimmedNote != null && trimmedNote.isNotEmpty)
        'note': AppLog.redact(
          trimmedNote.length > 500
              ? trimmedNote.substring(0, 500)
              : trimmedNote,
        ),
    });

    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final response = await _client
            .post(
              BackendConfig.uri('/diagnostics/client-reports'),
              headers: {
                'Authorization': 'Bearer ${session!.accessToken}',
                'Content-Type': 'application/json',
                'Accept': 'application/json',
              },
              body: body,
            )
            .timeout(timeout);
        if (response.statusCode == 401 && attempt == 0) {
          final refreshed = await _refreshSession();
          if (refreshed != null) {
            session = refreshed;
            continue;
          }
          return const DiagnosticSendResult(DiagnosticSendStatus.notSignedIn);
        }
        if (response.statusCode >= 200 && response.statusCode < 300) {
          return const DiagnosticSendResult(DiagnosticSendStatus.sent);
        }
        return DiagnosticSendResult(
          DiagnosticSendStatus.failed,
          'HTTP ${response.statusCode}',
        );
      } catch (error) {
        return DiagnosticSendResult(
          DiagnosticSendStatus.failed,
          error.runtimeType.toString(),
        );
      }
    }
    return const DiagnosticSendResult(DiagnosticSendStatus.failed);
  }

  void dispose() => _client.close();
}
