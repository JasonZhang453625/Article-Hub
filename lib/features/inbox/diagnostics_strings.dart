import '../../shared/utils/locale_strings.dart';

/// Strings for the error-detail sheet and the diagnostics log screen.
extension DiagnosticsStrings on LocaleStrings {
  String get diagnosticsTitle => isChinese ? '诊断日志' : 'Diagnostics log';
  String get diagnosticsEmpty =>
      isChinese ? '暂无日志记录' : 'No log entries yet';
  String get diagnosticsCopy => isChinese ? '复制' : 'Copy';
  String get diagnosticsCopied => isChinese ? '已复制到剪贴板' : 'Copied to clipboard';
  String get diagnosticsRefresh => isChinese ? '刷新' : 'Refresh';
  String get diagnosticsSend => isChinese ? '发送给开发者' : 'Send to developer';
  String get diagnosticsSendTitle =>
      isChinese ? '发送诊断日志' : 'Send diagnostics log';
  String get diagnosticsSendHint => isChinese
      ? '将发送最近的日志（已自动隐去密钥），不含文章和对话内容。需要已登录账号。'
      : 'Sends the recent log (credentials redacted). Article and chat content are not included. Requires a signed-in account.';
  String get diagnosticsNoteLabel =>
      isChinese ? '问题描述（可选）' : 'What went wrong? (optional)';
  String get diagnosticsSending => isChinese ? '发送中…' : 'Sending…';
  String get diagnosticsSent => isChinese ? '已发送，谢谢反馈' : 'Sent. Thank you!';
  String get diagnosticsNeedLogin =>
      isChinese ? '请先登录账号后再发送' : 'Sign in to send the log';
  String get diagnosticsSendFailed => isChinese ? '发送失败' : 'Failed to send';
  String get diagnosticsCancel => isChinese ? '取消' : 'Cancel';
  String get errorDetailsTitle => isChinese ? '错误详情' : 'Error details';
  String get errorDetailsStage => isChinese ? '失败阶段' : 'Failed stage';
  String get errorDetailsRaw => isChinese ? '原始错误' : 'Raw error';
  String get errorDetailsRetries => isChinese ? '已重试次数' : 'Retries';
  String get errorDetailsOpenLog =>
      isChinese ? '查看诊断日志' : 'Open diagnostics log';
}
