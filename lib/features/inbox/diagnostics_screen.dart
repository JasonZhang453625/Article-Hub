import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/services/diagnostic_report_service.dart';
import '../../shared/providers/ai_providers.dart';
import '../../shared/providers/app_update_provider.dart';
import '../../shared/providers/locale_provider.dart';
import '../../shared/utils/app_log.dart';
import '../../shared/utils/snackbar_helpers.dart';
import '../../shared/widgets/glass_surface.dart';
import 'diagnostics_strings.dart';

/// Shows the persisted app log and lets the user copy it or send it to the
/// developer on demand.
class DiagnosticsScreen extends ConsumerStatefulWidget {
  const DiagnosticsScreen({super.key});

  @override
  ConsumerState<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends ConsumerState<DiagnosticsScreen> {
  String? _log;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final text = await AppLog.readAll();
    if (!mounted) return;
    setState(() => _log = text);
  }

  Future<void> _copy() async {
    final text = _log ?? '';
    if (text.isEmpty) return;
    final s = ref.read(stringsProvider);
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    showAppSnackBar(context, message: s.diagnosticsCopied);
  }

  Future<void> _send() async {
    final s = ref.read(stringsProvider);
    final text = _log ?? '';
    if (text.isEmpty || _sending) return;

    final controller = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.diagnosticsSendTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.diagnosticsSendHint),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              maxLength: 500,
              maxLines: 3,
              decoration: InputDecoration(labelText: s.diagnosticsNoteLabel),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(s.diagnosticsCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(s.diagnosticsSend),
          ),
        ],
      ),
    );
    final note = controller.text;
    controller.dispose();
    if (confirmed != true || !mounted) return;

    setState(() => _sending = true);
    String version = 'unknown';
    try {
      final info = await ref.read(packageInfoProvider.future);
      version = '${info.version}+${info.buildNumber}';
    } catch (_) {}
    final result = await ref
        .read(diagnosticReportServiceProvider)
        .send(
          log: text,
          platform: kIsWeb ? 'web' : defaultTargetPlatform.name,
          appVersion: version,
          note: note,
        );
    if (!mounted) return;
    setState(() => _sending = false);

    switch (result.status) {
      case DiagnosticSendStatus.sent:
        AppLog.info('diagnostics', 'report sent to developer');
        showAppSnackBar(context, message: s.diagnosticsSent);
      case DiagnosticSendStatus.notSignedIn:
        showAppSnackBar(context, message: s.diagnosticsNeedLogin);
      case DiagnosticSendStatus.failed:
        AppLog.warn('diagnostics', 'send failed: ${result.detail}');
        showAppSnackBar(
          context,
          message: '${s.diagnosticsSendFailed}'
              '${result.detail == null ? '' : ' (${result.detail})'}',
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);
    final log = _log;
    final hasLog = log != null && log.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Text(s.diagnosticsTitle),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: GlassButton(
              iconOnly: true,
              dimension: 38,
              material: GlassMaterial.clear,
              tooltip: s.diagnosticsRefresh,
              onPressed: _load,
              child: const Icon(Icons.refresh_rounded, size: 19),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: GlassButton(
              iconOnly: true,
              dimension: 38,
              material: GlassMaterial.clear,
              tooltip: s.diagnosticsCopy,
              onPressed: hasLog ? _copy : null,
              child: const Icon(Icons.copy_rounded, size: 19),
            ),
          ),
        ],
      ),
      body: log == null
          ? const Center(child: CircularProgressIndicator())
          : !hasLog
          ? Center(child: Text(s.diagnosticsEmpty))
          : Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: GlassCard(
                borderRadius: 22,
                padding: const EdgeInsets.all(14),
                child: SizedBox(
                  width: double.infinity,
                  height: double.infinity,
                  child: Scrollbar(
                    child: SingleChildScrollView(
                      child: SelectableText(
                        log,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          child: SizedBox(
            width: double.infinity,
            child: GlassButton(
              dimension: 48,
              material: GlassMaterial.tinted,
              tintColor: theme.colorScheme.primary,
              foregroundColor: Colors.white,
              onPressed: hasLog && !_sending ? _send : null,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_sending)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  else
                    const Icon(Icons.send_rounded, size: 18),
                  const SizedBox(width: 8),
                  Text(_sending ? s.diagnosticsSending : s.diagnosticsSend),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
