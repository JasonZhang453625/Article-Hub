import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';
import '../../config/routes.dart';
import '../../data/models/chat_message_record.dart';
import '../../data/models/passage.dart';
import '../../data/models/source_platform.dart';
import '../../data/services/agent_client_tool_store.dart';
import '../../data/services/chat_attachment_pipeline.dart';
import '../../data/services/chat_attachment_service.dart';
import '../../data/services/hosted_agent_service.dart';
import '../../data/services/hosted_ai_capabilities.dart';
import '../../data/services/hosted_task_run_service.dart';
import '../../data/services/rag_citation.dart';
import '../../data/services/rag_conversation_service.dart';
import '../../data/services/retrieval_service.dart';
import '../../shared/providers/chat_providers.dart';
import '../../shared/providers/attachment_providers.dart';
import '../../shared/providers/auth_provider.dart';
import '../../shared/providers/locale_provider.dart';
import '../../shared/providers/passage_providers.dart';
import '../../shared/providers/pipeline_provider.dart';
import '../../shared/providers/settings_providers.dart';
import '../../shared/utils/ai_error_messages.dart';
import '../../shared/utils/locale_strings.dart';
import '../../shared/utils/snackbar_helpers.dart';
import '../../shared/widgets/agent_client_tool_host.dart';
import '../../shared/widgets/glass_backdrop.dart';
import '../../shared/widgets/glass_menu.dart';
import '../../shared/widgets/glass_surface.dart';
import 'chat_message.dart';
import 'chat_bubble.dart';
import 'chat_empty_state.dart';
import 'chat_history_drawer.dart';
import 'chat_input_bar.dart';
import 'chat_settings_sheet.dart';
import 'chat_skills_sheet.dart';
import '../../shared/utils/skill_mentions.dart';
import 'chat_tools_sheet.dart';

enum _ChatToolAction { image, file, skill }

/// Builds only complete user/assistant history pairs for hosted chat.
///
/// Attachment contents are intentionally excluded. Their private provenance
/// is represented by a pair-equal flag that becomes sticky after first use.
List<RagConversationTurn> buildCompletedChatHistory(
  List<ChatMessageRecord> messages,
) {
  final turns = <RagConversationTurn>[];
  ChatMessageRecord? pendingUser;
  var stickyPrivateEvidence = false;
  for (final message in messages) {
    if (message.status != ChatMessageStatus.completed ||
        message.role == ChatMessageRole.system ||
        message.content.trim().isEmpty) {
      continue;
    }
    if (message.role == ChatMessageRole.user) {
      pendingUser = message;
      continue;
    }
    final user = pendingUser;
    if (message.role != ChatMessageRole.assistant || user == null) continue;
    stickyPrivateEvidence =
        stickyPrivateEvidence ||
        _chatMessageUsedPrivateEvidence(user) ||
        _chatMessageUsedPrivateEvidence(message);
    turns.add(
      RagConversationTurn(
        role: 'user',
        content: user.content.trim(),
        privateEvidence: stickyPrivateEvidence,
      ),
    );
    turns.add(
      RagConversationTurn(
        role: 'assistant',
        content: message.content.trim(),
        privateEvidence: stickyPrivateEvidence,
      ),
    );
    pendingUser = null;
  }
  return List.unmodifiable(turns);
}

bool _chatMessageUsedPrivateEvidence(ChatMessageRecord message) {
  final method = message.method?.trim().toLowerCase();
  final localMethod = method?.endsWith('+web') == true
      ? method!.substring(0, method.length - '+web'.length)
      : method;
  final hasLegacyLocalMethod =
      localMethod == RetrievalMethod.vector.name ||
      localMethod == RetrievalMethod.keyword.name ||
      localMethod == RetrievalMethod.hybrid.name ||
      localMethod == 'local' ||
      localMethod == 'attachment';
  return message.privateEvidenceUsed ||
      message.articleIds.isNotEmpty ||
      hasLegacyLocalMethod ||
      message.attachments.isNotEmpty ||
      message.attachmentIdsForCleanup.isNotEmpty ||
      message.attachmentContext?.trim().isNotEmpty == true ||
      message.content.contains(legacyPrivateAttachmentMarker);
}

/// Keeps private-source DLP attached to the current question even when retry
/// construction removes that question/answer pair from conversational history.
bool chatRequestHasPrivateEvidence({
  required ChatMessageRecord currentUser,
  required List<RagConversationTurn> history,
}) {
  return _chatMessageUsedPrivateEvidence(currentUser) ||
      history.any((turn) => turn.privateEvidence);
}

/// Preserves a durable DLP anchor even when a crash left its assistant
/// incomplete, so the source message cannot be represented in wire history.
bool chatThreadHasPrivateEvidence(Iterable<ChatMessageRecord> messages) {
  return messages.any(_chatMessageUsedPrivateEvidence);
}

/// Repairs older pair records where only the assistant carried provenance.
///
/// Retry replaces the assistant in place and removes the pair from prompt
/// history, so the source user must become the durable provenance anchor before
/// the old assistant flag is cleared.
ChatMessageRecord repairRetrySourceUserProvenance({
  required ChatMessageRecord sourceUser,
  required ChatMessageRecord previousAssistant,
  required List<RagConversationTurn> history,
}) {
  final privateEvidence =
      _chatMessageUsedPrivateEvidence(sourceUser) ||
      _chatMessageUsedPrivateEvidence(previousAssistant) ||
      history.any((turn) => turn.privateEvidence);
  return privateEvidence && !sourceUser.privateEvidenceUsed
      ? sourceUser.copyWith(privateEvidenceUsed: true)
      : sourceUser;
}

class _AnswerRunControl {
  final int localRunId;
  String? threadId;
  String? messageId;
  String? requestKey;
  String? serverRunId;
  bool cancelRequested = false;
  bool agentRequestStarted = false;
  bool durableRunExpected = false;

  _AnswerRunControl(this.localRunId);
}

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key});

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen>
    with WidgetsBindingObserver {
  final _controller = TextEditingController();
  final _inputFocusNode = FocusNode(debugLabel: 'chat-input');
  final _toolsParkingFocusNode = FocusNode(
    debugLabel: 'chat-tools-parking',
    skipTraversal: true,
  );
  final _scrollController = ScrollController();
  bool _loading = false;
  bool _keyboardWasOpen = false;
  String? _historyTransitionThreadId;
  final List<ChatAttachmentDraft> _attachmentDrafts = [];
  bool _pickingAttachments = false;

  /// Whether the jump-to-bottom button should be visible: true when the
  /// list has content below the viewport, false when already at the bottom.
  bool _showJumpToBottom = false;

  /// Monotonic token identifying the current answer run. A late result from an
  /// older run must never overwrite a newer retry.
  int _answerRunId = 0;
  final Map<int, _AnswerRunControl> _answerRunControls = {};

  /// Hosted server runs are resumed one at a time because the service keeps
  /// the latest event/source metadata on the instance.
  static const int _maxPendingServerRunResumeRetries = 3;
  bool _resumingServerRuns = false;
  bool _pendingServerRunResumeRequested = false;
  int _pendingServerRunResumeFailures = 0;
  Timer? _pendingServerRunResumeRetryTimer;
  final Set<String> _liveServerRunIds = <String>{};
  Future<void>? _hostedCapabilitiesRefresh;
  final GlobalKey _toolsAnchorKey = GlobalKey();
  final GlobalKey _settingsAnchorKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _schedulePendingServerRunResume();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pendingServerRunResumeRetryTimer?.cancel();
    if (_attachmentDrafts.isNotEmpty) {
      unawaited(
        ref
            .read(chatAttachmentServiceProvider)
            .discardDrafts(List.of(_attachmentDrafts)),
      );
    }
    _controller.dispose();
    _inputFocusNode.dispose();
    _toolsParkingFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _pickImageAttachments() {
    return _pickAttachments(images: true);
  }

  Future<void> _pickFileAttachments() {
    return _pickAttachments(images: false);
  }

  Future<void> _pickAttachments({required bool images}) async {
    if (_pickingAttachments) return;
    _pickingAttachments = true;
    try {
      await _pickAttachmentsOnce(images: images);
    } finally {
      _pickingAttachments = false;
    }
  }

  Future<void> _pickAttachmentsOnce({required bool images}) async {
    if (images &&
        !ref.read(chatModelSupportsImageInputProvider) &&
        ref.read(hostedAiEnabledProvider)) {
      await _refreshHostedCapabilities(forceNetwork: true);
      if (!mounted) return;
    }
    if (images && !ref.read(chatModelSupportsImageInputProvider)) {
      showAppSnackBar(
        context,
        message: ref.read(stringsProvider).chatAttachmentVisionRequired,
      );
      return;
    }
    final service = ref.read(chatAttachmentServiceProvider);
    final hostedAgent = ref.read(hostedAgentServiceProvider);
    final usesHostedAgent = hostedAgent != null;
    final agentImageCapabilities = images && usesHostedAgent
        ? ref.read(hostedAgentImageInputCapabilitiesProvider)
        : null;
    final globalRemainingSlots = maxChatAttachments - _attachmentDrafts.length;
    final usedImageSlots = _attachmentDrafts
        .where((draft) => draft.attachment.isImage)
        .length;
    final imageSlotLimit = agentImageCapabilities == null
        ? maxChatAttachments
        : math.min(agentImageCapabilities.maxImages, maxHostedAgentImages);
    final remainingSlots = images
        ? math.min(globalRemainingSlots, imageSlotLimit - usedImageSlots)
        : globalRemainingSlots;
    final usedBytes = _attachmentDrafts.fold<int>(
      0,
      (total, draft) => total + draft.attachment.byteLength,
    );
    final usedImageBytes = _attachmentDrafts
        .where((draft) => draft.attachment.isImage)
        .fold<int>(0, (total, draft) => total + draft.attachment.byteLength);
    final globalRemainingBytes = maxChatAttachmentTotalBytes - usedBytes;
    final imageByteLimit = agentImageCapabilities == null
        ? maxChatAttachmentTotalBytes
        : math.min(
            agentImageCapabilities.maxTotalImageBytes,
            maxHostedAgentImageTotalBytes,
          );
    final remainingImageBytes = math.min(
      globalRemainingBytes,
      imageByteLimit - usedImageBytes,
    );
    if (remainingSlots <= 0) {
      showAppSnackBar(
        context,
        message: images && usesHostedAgent
            ? ref.read(stringsProvider).chatAgentImageTooMany
            : ref.read(stringsProvider).chatAttachmentTooMany,
      );
      return;
    }
    if ((images ? remainingImageBytes : globalRemainingBytes) <= 0) {
      showAppSnackBar(
        context,
        message: usesHostedAgent
            ? ref.read(stringsProvider).chatAgentImageTooLarge
            : ref.read(stringsProvider).chatAttachmentTooLarge,
      );
      return;
    }
    final allowedImages = agentImageCapabilities == null
        ? chatImageExtensions
        : chatImageExtensionsForMimeTypes(
            agentImageCapabilities.mimeTypes.intersection(
              hostedAgentImageMimeTypes,
            ),
          );
    if (images && allowedImages.isEmpty) {
      showAppSnackBar(
        context,
        message: ref.read(stringsProvider).chatAttachmentUnsupported,
      );
      return;
    }
    try {
      final picked = images
          ? await service.pickImages(
              extensions: allowedImages,
              remainingSlots: remainingSlots,
              remainingBytes: remainingImageBytes,
              maxFileBytes: agentImageCapabilities == null
                  ? maxChatAttachmentBytes
                  : math.min(
                      agentImageCapabilities.maxImageBytes,
                      maxHostedAgentImageBytes,
                    ),
            )
          : await service.pickFiles(
              extensions: chatFileExtensions.difference(
                {
                  'docx',
                  'xlsx',
                }.difference(hostedAgent?.officeFileExtensions ?? const {}),
              ),
              remainingSlots: remainingSlots,
              remainingBytes: globalRemainingBytes,
            );
      if (!mounted) {
        await service.discardDrafts(picked);
        return;
      }
      if (picked.isNotEmpty) {
        try {
          if (hostedAgent != null) {
            _validateHostedFiles(hostedAgent, [
              ..._attachmentDrafts,
              ...picked,
            ]);
          }
        } catch (_) {
          await service.discardDrafts(picked);
          rethrow;
        }
        setState(() => _attachmentDrafts.addAll(picked));
      }
    } catch (error) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        message: _localizedAttachmentError(
          ref.read(stringsProvider),
          error,
          hostedImages: images && usesHostedAgent,
        ),
      );
    }
  }

  void _validateHostedFiles(
    HostedAgentService agent,
    List<ChatAttachmentDraft> drafts,
  ) {
    var textCount = 0;
    var officeCount = 0;
    var officeBytes = 0;
    for (final draft in drafts) {
      final file = draft.attachment;
      if (file.isImage) continue;
      final extension = file.officeExtension;
      if (extension != null &&
          !file.isPdf &&
          !agent.officeFileExtensions.contains(extension)) {
        throw ChatAttachmentException(
          'chat_model_no_office_input',
          fileName: file.originalFileName,
        );
      }
      if (!agent.officeFileExtensions.contains(extension)) {
        textCount++;
        continue;
      }
      officeCount++;
      if (file.byteLength > agent.maxFileBytes) {
        throw ChatAttachmentException(
          'hosted_file_limit',
          fileName: file.originalFileName,
        );
      }
      officeBytes += file.byteLength;
    }
    if (textCount > agent.maxAttachments ||
        officeCount > agent.maxFiles ||
        officeBytes > agent.maxTotalFileBytes) {
      throw const ChatAttachmentException('hosted_file_limit');
    }
  }

  void _removeAttachment(ChatAttachmentDraft draft) {
    setState(() => _attachmentDrafts.remove(draft));
    unawaited(
      ref
          .read(chatAttachmentServiceProvider)
          .discardDraft(draft)
          .catchError((_) {}),
    );
  }

  @override
  void didChangeMetrics() {
    // When the keyboard collapses (e.g. system back button) the input field
    // would otherwise keep focus forever — dismiss it explicitly.
    if (!mounted) return;
    final viewInsets = View.of(context).viewInsets.bottom;
    if (viewInsets == 0 && _keyboardWasOpen) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    _keyboardWasOpen = viewInsets > 0;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Reconnect to a durable hosted run after the OS has paused the app or
      // the network connection has been recreated. The server task itself is
      // independent of this lifecycle callback.
      _schedulePendingServerRunResume();
      if (ref.read(hostedAiEnabledProvider) &&
          ref.read(hostedAgentServiceProvider) == null) {
        unawaited(_refreshHostedCapabilities(forceNetwork: true));
      }
    }
  }

  Future<void> _refreshHostedCapabilities({bool forceNetwork = false}) {
    final active = _hostedCapabilitiesRefresh;
    if (active != null) return active;

    late final Future<void> refresh;
    refresh = _runHostedCapabilitiesRefresh(forceNetwork: forceNetwork)
        .whenComplete(() {
          if (identical(_hostedCapabilitiesRefresh, refresh)) {
            _hostedCapabilitiesRefresh = null;
          }
        });
    _hostedCapabilitiesRefresh = refresh;
    return refresh;
  }

  Future<void> _runHostedCapabilitiesRefresh({
    required bool forceNetwork,
  }) async {
    if (!mounted || !ref.read(hostedAiEnabledProvider)) return;
    if (forceNetwork) HostedAiCapabilitiesCache.instance.clear();
    ref.invalidate(hostedAiCapabilitiesProvider);
    try {
      await ref.read(hostedAiCapabilitiesProvider.future);
    } catch (_) {
      // The provider schedules its own retry. Callers use the nullable Agent
      // service as the fail-closed availability result.
    }
  }

  Future<void> _send([String? overrideQuery]) async {
    final typedQuery = overrideQuery ?? _controller.text.trim();
    final drafts = List<ChatAttachmentDraft>.of(_attachmentDrafts);
    if (typedQuery.isEmpty && drafts.isEmpty ||
        _loading ||
        _pickingAttachments ||
        _resumingServerRuns) {
      return;
    }
    final s = ref.read(stringsProvider);
    final query = typedQuery.isEmpty
        ? s.chatAttachmentDefaultPrompt
        : typedQuery;

    final hostedAgent = ref.read(hostedAgentServiceProvider);
    final hostedImages =
        hostedAgent != null && drafts.any((draft) => draft.attachment.isImage);
    if (hostedAgent != null) {
      try {
        _validateHostedFiles(hostedAgent, drafts);
      } catch (error) {
        showAppSnackBar(context, message: _localizedAttachmentError(s, error));
        return;
      }
    }
    if (hostedImages) {
      final capabilities = ref.read(hostedAgentImageInputCapabilitiesProvider);
      try {
        if (capabilities == null) {
          throw const ChatAttachmentException('chat_model_no_image_input');
        }
        validateNativeImageAttachmentEnvelope(
          drafts.map((draft) => draft.attachment),
          maxImages: math.min(capabilities.maxImages, maxHostedAgentImages),
          maxImageBytes: math.min(
            capabilities.maxImageBytes,
            maxHostedAgentImageBytes,
          ),
          maxTotalImageBytes: math.min(
            capabilities.maxTotalImageBytes,
            maxHostedAgentImageTotalBytes,
          ),
          allowedMimeTypes: capabilities.mimeTypes.intersection(
            hostedAgentImageMimeTypes,
          ),
        );
      } catch (error) {
        showAppSnackBar(
          context,
          message: _localizedAttachmentError(s, error, hostedImages: true),
        );
        return;
      }
    }

    // Dismiss the keyboard as soon as a message is sent.
    FocusScope.of(context).unfocus();

    final chatState = ref.read(chatSessionsProvider).valueOrNull;
    if (chatState == null) return;
    final history = _completedHistory(chatState.messages);
    final threadPrivateEvidenceContext = chatThreadHasPrivateEvidence(
      chatState.messages,
    );

    setState(() {
      _loading = true;
      _attachmentDrafts.removeWhere(drafts.contains);
    });
    final runId = ++_answerRunId;
    final runControl = _AnswerRunControl(runId);
    _answerRunControls[runId] = runControl;
    final sessions = ref.read(chatSessionsProvider.notifier);
    ChatMessageRecord? pending;
    PersistedUserMessage? persistedUser;
    try {
      persistedUser = await sessions.addUserMessage(
        query,
        attachments: drafts
            .map((draft) => draft.attachment)
            .toList(growable: false),
      );
      runControl.threadId = persistedUser.threadId;
      if (mounted) {
        if (overrideQuery == null) _controller.clear();
      }
      pending = await sessions.addPendingMessage(
        threadId: persistedUser.threadId,
        query: query,
      );
      runControl
        ..messageId = pending.id
        ..requestKey = pending.aiRunRequestKey;
      if (runControl.cancelRequested || runId != _answerRunId) {
        await _finishUnstartedCancellation(runControl);
        return;
      }
      await _runAnswer(
        pending: pending,
        userMessage: persistedUser.message,
        history: history,
        threadPrivateEvidenceContext: threadPrivateEvidenceContext,
        runControl: runControl,
      );
    } catch (error, stackTrace) {
      if (persistedUser == null && mounted && drafts.isNotEmpty) {
        setState(() => _attachmentDrafts.insertAll(0, drafts));
      }
      _handleRunFailure(
        pending: pending,
        error: error,
        stackTrace: stackTrace,
        runId: runId,
      );
    } finally {
      _answerRunControls.remove(runId);
      _finishLoading(runId);
    }
  }

  /// Re-runs an answer on its original message, without duplicating the user
  /// question or creating a second assistant bubble.
  Future<void> _retry(ChatMessage message) async {
    final query = message.query ?? '';
    if (query.isEmpty || _loading || _resumingServerRuns) return;
    final chatState = ref.read(chatSessionsProvider).valueOrNull;
    if (chatState == null) return;
    final record = _findMessage(chatState.messages, message.id);
    if (record == null ||
        record.role != ChatMessageRole.assistant ||
        record.errorCode == 'hosted_cancel_requested' ||
        record.hasUnresolvedAiRunCreate) {
      return;
    }
    final recordIndex = chatState.messages.indexOf(record);
    ChatMessageRecord? sourceUserMessage;
    for (var index = recordIndex - 1; index >= 0; index--) {
      final candidate = chatState.messages[index];
      if (candidate.role == ChatMessageRole.user) {
        sourceUserMessage = candidate;
        break;
      }
    }
    if (sourceUserMessage == null) return;
    final retryHistoryMessages = chatState.messages
        .where((item) => item.id != record.id)
        .toList();
    // The user question immediately before this assistant record is passed
    // separately as [pending.query], so it must not be duplicated in history.
    if (retryHistoryMessages.isNotEmpty &&
        retryHistoryMessages.last.role == ChatMessageRole.user &&
        retryHistoryMessages.last.content == query) {
      retryHistoryMessages.removeLast();
    }
    final history = _completedHistory(retryHistoryMessages);
    final threadPrivateEvidenceContext = chatThreadHasPrivateEvidence(
      chatState.messages,
    );
    final retrySourceUser = repairRetrySourceUserProvenance(
      sourceUser: sourceUserMessage,
      previousAssistant: record,
      history: history,
    );

    setState(() {
      _loading = true;
    });
    final runId = ++_answerRunId;
    final retried = record.retrying(aiRunRequestKey: const Uuid().v4());
    final runControl = _AnswerRunControl(runId)
      ..threadId = retried.threadId
      ..messageId = retried.id
      ..requestKey = retried.aiRunRequestKey;
    _answerRunControls[runId] = runControl;
    try {
      if (retrySourceUser.privateEvidenceUsed !=
          sourceUserMessage.privateEvidenceUsed) {
        // Persist the repaired source before clearing the old assistant flag.
        // A crash between these writes can only fail closed with extra taint.
        await ref
            .read(chatSessionsProvider.notifier)
            .updateMessage(retrySourceUser);
      }
      await ref.read(chatSessionsProvider.notifier).updateMessage(retried);
      if (runControl.cancelRequested || runId != _answerRunId) {
        await _finishUnstartedCancellation(runControl);
        return;
      }
      await _runAnswer(
        pending: retried,
        userMessage: retrySourceUser,
        history: history,
        threadPrivateEvidenceContext: threadPrivateEvidenceContext,
        runControl: runControl,
      );
    } catch (error, stackTrace) {
      _handleRunFailure(
        pending: retried,
        error: error,
        stackTrace: stackTrace,
        runId: runId,
      );
    } finally {
      _answerRunControls.remove(runId);
      _finishLoading(runId);
    }
  }

  /// Runs the RAG pipeline and writes the outcome back onto [pending].
  ///
  /// [runId] identifies this specific answer run. If the widget started a
  /// newer run (retry) in the meantime, this run's result and loading-flag
  /// reset are discarded.
  Future<void> _runAnswer({
    required ChatMessageRecord pending,
    required ChatMessageRecord userMessage,
    required List<RagConversationTurn> history,
    required bool threadPrivateEvidenceContext,
    required _AnswerRunControl runControl,
  }) async {
    final runId = runControl.localRunId;
    final sessions = ref.read(chatSessionsProvider.notifier);
    var activePending = pending;
    final settings = ref.read(settingsProvider).valueOrNull;
    final s = ref.read(stringsProvider);
    Future<void> finish(ChatMessageRecord updated) =>
        sessions.updateMessage(updated);

    if (settings == null || ref.read(chatAiGatewayProvider) == null) {
      await finish(
        pending.copyWith(
          content: s.configureAiFirst,
          status: ChatMessageStatus.failed,
          errorCode: 'ai_not_configured',
        ),
      );
      return;
    }
    final activeSettings = settings;

    if (ref.read(hostedAiEnabledProvider) &&
        ref.read(hostedAgentServiceProvider) == null) {
      await _refreshHostedCapabilities(forceNetwork: true);
    }
    if (ref.read(hostedAiEnabledProvider) &&
        ref.read(hostedAgentServiceProvider) == null) {
      await finish(
        pending.copyWith(
          content: localizedAiErrorMessage(
            s,
            'Hosted Agent protocol is not available.',
          ),
          status: ChatMessageStatus.failed,
          errorCode: 'hosted_agent_protocol_unavailable',
        ),
      );
      return;
    }

    final conversation = ref.read(ragConversationServiceProvider);
    if (conversation == null) {
      await finish(
        pending.copyWith(
          content: s.configureAiFirst,
          status: ChatMessageStatus.failed,
          errorCode: 'ai_unavailable',
        ),
      );
      return;
    }

    final articles = ref.read(articlesProvider).valueOrNull ?? [];
    final completedArticles = articles
        .where(
          (a) =>
              a.processingStatus == ProcessingStatus.completed && a.hasMemory,
        )
        .toList();

    final hostedAgentForCreate = ref.read(hostedAgentServiceProvider);
    final usesHostedAgent = hostedAgentForCreate != null;
    final agentClientTools = usesHostedAgent
        ? ref.read(hostedAgentClientToolsCapabilitiesProvider)
        : null;
    final agentImageCapabilities = usesHostedAgent
        ? ref.read(hostedAgentImageInputCapabilitiesProvider)
        : null;
    var preparedAttachments = const PreparedChatAttachments();
    if (userMessage.attachments.isNotEmpty) {
      try {
        preparedAttachments = await ref
            .read(chatAttachmentPipelineProvider)
            .prepare(
              attachments: userMessage.attachments,
              useNativeImageInput: ref.read(
                chatModelSupportsImageInputProvider,
              ),
              nativeOfficeExtensions:
                  hostedAgentForCreate?.officeFileExtensions ?? const {},
              maxNativeImages: agentImageCapabilities != null
                  ? math.min(
                      agentImageCapabilities.maxImages,
                      maxHostedAgentImages,
                    )
                  : maxChatAttachments,
              maxNativeImageBytes: agentImageCapabilities != null
                  ? math.min(
                      agentImageCapabilities.maxImageBytes,
                      maxHostedAgentImageBytes,
                    )
                  : maxChatAttachmentBytes,
              maxNativeImageTotalBytes: agentImageCapabilities != null
                  ? math.min(
                      agentImageCapabilities.maxTotalImageBytes,
                      maxHostedAgentImageTotalBytes,
                    )
                  : maxChatAttachmentTotalBytes,
              allowedNativeImageMimeTypes: agentImageCapabilities?.mimeTypes
                  .intersection(hostedAgentImageMimeTypes),
              cachedTextContext: userMessage.attachmentContext,
              cachedIncludesImageUnderstanding:
                  userMessage.attachmentContextIncludesImages,
            );
        final preparedContext = preparedAttachments.textContext.trim();
        if (preparedContext.isNotEmpty &&
            (preparedContext != userMessage.attachmentContext ||
                preparedAttachments.includesImageUnderstanding !=
                    userMessage.attachmentContextIncludesImages)) {
          await sessions.updateMessage(
            userMessage.copyWith(
              attachmentContext: preparedContext,
              attachmentContextIncludesImages:
                  preparedAttachments.includesImageUnderstanding,
            ),
          );
        }
      } catch (error) {
        if (runControl.cancelRequested || runId != _answerRunId) {
          await _finishUnstartedCancellation(runControl);
          return;
        }
        await finish(
          pending.copyWith(
            content: _localizedAttachmentError(
              s,
              error,
              hostedImages:
                  usesHostedAgent &&
                  userMessage.attachments.any(
                    (attachment) => attachment.isImage,
                  ),
            ),
            status: ChatMessageStatus.failed,
            errorCode: 'attachment_preparation_failed',
          ),
        );
        return;
      }
    }

    // With an empty knowledge base, web search (explicitly enabled) is still
    // a valid source — only block when the user expects local-only answers.
    if (completedArticles.isEmpty &&
        activeSettings.chatKnowledgeSourceIndex == 0 &&
        !ref.read(chatWebSearchEnabledProvider) &&
        userMessage.attachments.isEmpty &&
        agentClientTools == null) {
      final privateEvidenceUsed = await _persistCompletedTurnPrivateEvidence(
        assistantMessage: pending,
        userMessage: userMessage,
        serverPrivateEvidence: false,
      );
      await finish(
        pending.copyWith(
          content: s.knowledgeBaseEmpty,
          isNoResult: true,
          query: pending.query,
          status: ChatMessageStatus.completed,
          privateEvidenceUsed: privateEvidenceUsed,
        ),
      );
      return;
    }

    final streamedAnswer = StringBuffer();
    final toolProgress = <String, String>{};
    final activeToolEvents = <String, Map<String, dynamic>>{};
    var lastPartialPersist = DateTime.fromMillisecondsSinceEpoch(0);
    var partialPersistChain = Future<void>.value();
    String? liveServerRunId;
    String? activeCreateOwnerUserId;
    String? activeCreateRequestKey;

    bool durableRunStillPending() {
      if (liveServerRunId == null) return false;
      final status = ref.read(hostedAgentServiceProvider)?.lastRunStatus;
      return status != 'completed' &&
          status != 'failed' &&
          status != 'cancelled';
    }

    Future<void> keepDurableRunPending(String partialAnswer) async {
      final hostedAgent = ref.read(hostedAgentServiceProvider);
      await finish(
        activePending.copyWith(
          content: partialAnswer.isEmpty
              ? activePending.content
              : partialAnswer,
          status: ChatMessageStatus.sending,
          aiRunEventSeq: hostedAgent?.lastEventSeq ?? 0,
          webUrls: hostedAgent?.lastWebUrls ?? activePending.webUrls,
        ),
      );
    }

    List<String> serializedToolEvents() => [
      for (final entry in activeToolEvents.values) jsonEncode(entry),
    ];

    void publishDelta(String delta) {
      if (!mounted || runId != _answerRunId || delta.isEmpty) return;
      streamedAnswer.write(delta);
      final partial = activePending.copyWith(
        content: streamedAnswer.toString(),
        status: ChatMessageStatus.sending,
      );
      // Update the visible bubble for every delta, but throttle durable writes
      // so a long answer does not turn Hive into a per-token queue. The page
      // does NOT auto-scroll here: the viewport stays put while text streams
      // in — only the user's own scrolling moves the page.
      sessions.replaceMessageInMemory(partial);

      final now = DateTime.now();
      if (now.difference(lastPartialPersist) <
          const Duration(milliseconds: 250)) {
        return;
      }
      lastPartialPersist = now;
      partialPersistChain = partialPersistChain.then((_) async {
        if (runControl.cancelRequested || runId != _answerRunId) return;
        try {
          await sessions.updateMessage(partial);
        } catch (_) {
          // The final write below is authoritative. A transient partial-write
          // failure should not stop the current stream from reaching the UI.
        }
      });
    }

    void publishAgentEvent(HostedAgentEvent event) {
      if (!mounted || runId != _answerRunId) return;
      // Reasoning text is deliberately never surfaced in the client; the
      // working indicator in the bubble animates while the Agent is busy.
      if (event.type == 'thinking.delta') return;
      final tool = (event.data['tool'] ?? '').toString().trim();
      if (tool.isEmpty) return;
      final callId = (event.data['callId'] ?? '').toString().trim();
      final key = callId.isEmpty ? '$tool-${toolProgress.length}' : callId;
      switch (event.type) {
        case 'tool.call.started':
          final query = (event.data['query'] ?? '').toString().trim();
          toolProgress[key] = tool == 'web_search'
              ? query.isEmpty
                    ? '🔎 ${s.chatToolSearching}'
                    : '🔎 ${s.chatToolSearching}: $query'
              : '🛠️ ${s.chatToolCalling}: $tool';
          activeToolEvents[key] = <String, dynamic>{
            'tool': tool,
            'state': 'started',
            if (query.isNotEmpty) 'query': query,
          };
          break;
        case 'tool.call.completed':
          final sourceCount = event.data['sourceCount'];
          final sources = sourceCount is num && sourceCount > 0
              ? ' (${sourceCount.toInt()} ${s.chatToolSources})'
              : '';
          toolProgress[key] = '✓ ${s.chatToolCompleted}: $tool$sources';
          activeToolEvents[key] = <String, dynamic>{
            'tool': tool,
            'state': 'completed',
            if (sourceCount is num && sourceCount > 0)
              'sourceCount': sourceCount.toInt(),
          };
          break;
        case 'tool.call.failed':
          toolProgress[key] = '⚠️ ${s.chatToolFailed}: $tool';
          activeToolEvents[key] = <String, dynamic>{
            'tool': tool,
            'state': 'failed',
          };
          break;
        default:
          return;
      }
      final partial = activePending.copyWith(
        content: streamedAnswer.toString(),
        toolEvents: serializedToolEvents(),
        status: ChatMessageStatus.sending,
      );
      sessions.replaceMessageInMemory(partial);
      partialPersistChain = partialPersistChain.then((_) async {
        if (runControl.cancelRequested || runId != _answerRunId) return;
        try {
          await sessions.updateMessage(partial);
        } catch (_) {
          // Best-effort tool-state persist; the terminal write is authoritative.
        }
      });
    }

    if (runControl.cancelRequested || runId != _answerRunId) {
      await _finishUnstartedCancellation(runControl);
      return;
    }
    String? hostedRunOwnerUserId;
    if (usesHostedAgent) {
      final requestKey = pending.aiRunRequestKey;
      final ownerUserId = hostedAgentForCreate.currentUserId;
      final hasAttachments = userMessage.attachments.isNotEmpty;
      final usesDeviceClientTools = !hasAttachments && agentClientTools != null;
      final ownerDeviceId = hostedAgentForCreate.currentDeviceId;
      if (requestKey == null ||
          ownerUserId == null ||
          usesDeviceClientTools && ownerDeviceId == null) {
        await finish(
          pending.copyWith(
            content: localizedAiErrorMessage(s, 'Sign in to use hosted AI.'),
            status: ChatMessageStatus.failed,
            errorCode: 'hosted_auth_unavailable',
          ),
        );
        return;
      }
      final knowledgeMode = activeSettings.chatKnowledgeSourceIndex == 0
          ? 'only'
          : 'hybrid';
      final negotiatedProtocolVersion =
          ref
              .read(hostedAiCapabilitiesProvider)
              .valueOrNull
              ?.agentProtocolVersion ??
          0;
      final marked = usesDeviceClientTools
          ? await sessions.markClientToolRunCreateStarted(
              messageId: pending.id,
              expectedRequestKey: requestKey,
              ownerUserId: ownerUserId,
              ownerDeviceId: ownerDeviceId!,
              protocolVersion: negotiatedProtocolVersion,
              clientToolsVersion: agentClientTools.version,
              knowledgeMode: knowledgeMode,
            )
          : await sessions.markServerRunCreateStarted(
              messageId: pending.id,
              expectedRequestKey: requestKey,
              ownerUserId: ownerUserId,
            );
      if (marked == null) {
        // Stop, delete, or a newer retry won the repository CAS. Sending a
        // create now could only produce an orphan owned by the old attempt.
        return;
      }
      activePending = marked;
      hostedRunOwnerUserId = ownerUserId;
      activeCreateOwnerUserId = ownerUserId;
      activeCreateRequestKey = requestKey;
    }
    if (runControl.cancelRequested || runId != _answerRunId) {
      await _finishUnstartedCancellation(runControl);
      final createOwner = activeCreateOwnerUserId;
      final createKey = activeCreateRequestKey;
      if (createOwner != null && createKey != null) {
        await sessions.finishServerRunCreate(
          ownerUserId: createOwner,
          requestKey: createKey,
        );
      }
      return;
    }
    runControl.durableRunExpected = usesHostedAgent;
    runControl.agentRequestStarted = true;

    try {
      final result = await conversation.askWithProgress(
        RagConversationRequest(
          question: pending.query ?? '',
          history: history,
          articles: completedArticles,
          knowledgeOnly: activeSettings.chatKnowledgeSourceIndex == 0,
          detailedAnswer: activeSettings.chatAnswerLengthIndex == 1,
          languageHint: aiChatLanguagePrompt(activeSettings.languageIndex),
          rewriteLanguage: hostedTaskRewriteLanguageForIndex(
            activeSettings.languageIndex,
          ),
          chatLanguage: hostedChatLanguageForIndex(
            activeSettings.languageIndex,
          ),
          webSearch: ref.read(chatWebSearchEnabledProvider),
          attachmentContext: preparedAttachments.textContext,
          textAttachments: preparedAttachments.textInputs,
          imageInputs: preparedAttachments.imageInputs,
          fileInputs: preparedAttachments.fileInputs,
          privateEvidenceContext:
              threadPrivateEvidenceContext ||
              chatRequestHasPrivateEvidence(
                currentUser: userMessage,
                history: history,
              ),
        ),
        onDelta: publishDelta,
        onAgentEvent: publishAgentEvent,
        onRunCreated: (serverRunId) async {
          runControl.serverRunId = serverRunId;
          liveServerRunId = serverRunId;
          _liveServerRunIds.add(serverRunId);
          final attached = await sessions.attachServerRun(
            messageId: pending.id,
            expectedRequestKey: pending.aiRunRequestKey,
            expectedOwnerUserId: hostedRunOwnerUserId,
            expectedOwnerDeviceId: activePending.aiRunOwnerDeviceId,
            expectedProtocolVersion: activePending.aiRunProtocolVersion,
            expectedClientToolsVersion: activePending.aiRunClientToolsVersion,
            expectedKnowledgeMode: activePending.aiRunKnowledgeMode,
            runId: serverRunId,
          );
          if (attached == null) {
            // Delete/retry won the repository CAS. Never resurrect or
            // overwrite that state: persist a deletion compensation when the
            // thread is gone, otherwise cancel this superseded run directly.
            runControl.cancelRequested = true;
            try {
              if (!sessions.containsThread(pending.threadId)) {
                await sessions.queueDeletedThreadRunCancellation(
                  threadId: pending.threadId,
                  runId: serverRunId,
                  ownerUserId: hostedRunOwnerUserId,
                  requestKey: pending.aiRunRequestKey,
                );
              } else {
                await ref.read(hostedAgentRunCancellerProvider)(
                  serverRunId,
                  expectedOwnerUserId: hostedRunOwnerUserId,
                );
              }
            } catch (error, stackTrace) {
              developer.log(
                'late hosted run cancellation failed',
                name: 'memora.chat',
                error: error,
                stackTrace: stackTrace,
              );
            }
            return;
          }
          activePending = attached;
          // Persisting the server id is the onRunCreated commit point. If Stop
          // raced with it, the request marker is also CAS-protected and is
          // retried after process restart until the backend acknowledges it.
          if (runControl.cancelRequested || runId != _answerRunId) {
            await sessions.requestServerRunCancellation(
              messageId: pending.id,
              expectedRequestKey: pending.aiRunRequestKey,
              runId: serverRunId,
            );
          }
        },
        idempotencyKey: pending.aiRunRequestKey ?? pending.id,
      );
      await partialPersistChain;
      if (runId != _answerRunId) {
        // This run was superseded by a newer retry while
        // the request was in flight — discard its outcome.
        if (runControl.serverRunId == null) {
          await _finishUnstartedCancellation(runControl);
        }
        return;
      }
      switch (result.outcome) {
        case RagConversationOutcome.answer:
          final privateEvidenceUsed =
              await _persistCompletedTurnPrivateEvidence(
                assistantMessage: activePending,
                userMessage: userMessage,
                serverPrivateEvidence: result.privateEvidenceUsed,
              );
          await finish(
            activePending.copyWith(
              content: result.answer ?? streamedAnswer.toString(),
              articleIds: result.citedIds,
              webUrls: result.webUrls,
              method: result.method,
              logId: result.logId,
              status: ChatMessageStatus.completed,
              privateEvidenceUsed: privateEvidenceUsed,
              toolEvents: serializedToolEvents(),
            ),
          );
          break;
        case RagConversationOutcome.noResult:
          final noResultPrivateEvidence =
              await _persistCompletedTurnPrivateEvidence(
                assistantMessage: activePending,
                userMessage: userMessage,
                serverPrivateEvidence: result.privateEvidenceUsed,
              );
          await finish(
            activePending.copyWith(
              content: s.notEnoughInfo,
              isNoResult: true,
              weakArticleIds: result.weakArticleIds,
              method: result.method,
              logId: result.logId,
              query: pending.query,
              status: ChatMessageStatus.completed,
              privateEvidenceUsed: noResultPrivateEvidence,
            ),
          );
          break;
        case RagConversationOutcome.error:
          final answer = (result.answer ?? streamedAnswer.toString()).trim();
          if (durableRunStillPending()) {
            await keepDurableRunPending(answer);
            break;
          }
          final friendlyError = localizedAiErrorMessage(s, result.error);
          await finish(
            activePending.copyWith(
              content: answer.isEmpty
                  ? friendlyError
                  : '$answer\n\n$friendlyError',
              method: result.method,
              logId: result.logId,
              status: ChatMessageStatus.failed,
              errorCode: 'rag_error',
            ),
          );
          break;
      }
    } catch (error) {
      await partialPersistChain;
      if (runId != _answerRunId) {
        if (runControl.serverRunId == null) {
          await _finishUnstartedCancellation(runControl);
        }
        return;
      }
      final answer = streamedAnswer.toString().trim();
      if (durableRunStillPending()) {
        await keepDurableRunPending(answer);
        return;
      }
      final friendlyError = localizedAiErrorMessage(s, error);
      await finish(
        activePending.copyWith(
          content: answer.isEmpty ? friendlyError : '$answer\n\n$friendlyError',
          status: ChatMessageStatus.failed,
          errorCode: 'unexpected_error',
        ),
      );
    } finally {
      final createOwner = activeCreateOwnerUserId;
      final createKey = activeCreateRequestKey;
      if (createOwner != null && createKey != null) {
        await sessions.finishServerRunCreate(
          ownerUserId: createOwner,
          requestKey: createKey,
        );
      }
      final serverRunId = liveServerRunId;
      if (serverRunId != null) {
        _liveServerRunIds.remove(serverRunId);
        _schedulePendingServerRunResume();
      }
    }
  }

  /// Queues a durable-run recovery attempt without ever running it beside a
  /// live answer request. Keeping the request latched is important: settings
  /// and authentication can still be loading on the first frame, and a live
  /// POST has no server run id until its create response arrives.
  void _schedulePendingServerRunResume() {
    if (!mounted) return;
    // A real lifecycle/provider/live-run transition is a fresh signal. Let it
    // retry immediately even if an earlier automatic backoff was exhausted.
    _pendingServerRunResumeRetryTimer?.cancel();
    _pendingServerRunResumeRetryTimer = null;
    _pendingServerRunResumeFailures = 0;
    _pendingServerRunResumeRequested = true;
    unawaited(_resumePendingServerRuns());
  }

  void _schedulePendingServerRunResumeRetry() {
    if (!mounted ||
        _pendingServerRunResumeRetryTimer != null ||
        _pendingServerRunResumeFailures >= _maxPendingServerRunResumeRetries) {
      return;
    }
    _pendingServerRunResumeFailures++;
    final delay = Duration(
      milliseconds: 300 * (1 << (_pendingServerRunResumeFailures - 1)),
    );
    _pendingServerRunResumeRetryTimer = Timer(delay, () {
      _pendingServerRunResumeRetryTimer = null;
      if (!mounted) return;
      unawaited(_resumePendingServerRuns());
    });
  }

  Future<void> _resumePendingServerRuns() async {
    if (!mounted || _resumingServerRuns || !_pendingServerRunResumeRequested) {
      return;
    }
    // [_loading] is set before any persistence or network await in send/retry,
    // closing the window before onRunCreated can add a server id. The queued
    // request is deliberately retained and drained by [_finishLoading].
    if (_loading || _liveServerRunIds.isNotEmpty) return;
    final hostedAgent = ref.read(hostedAgentServiceProvider);
    // The provider is temporarily null while settings/auth are loading. A
    // provider listener in build will retry when it becomes available.
    if (hostedAgent == null) return;

    _resumingServerRuns = true;
    _pendingServerRunResumeRequested = false;
    var recoveryFailed = false;
    try {
      final sessions = ref.read(chatSessionsProvider.notifier);
      await sessions.retryPendingRunCancellations();
      recoveryFailed = await sessions.reconcileAmbiguousServerRuns(
        ownerUserId: hostedAgent.currentUserId,
        ownerDeviceId: hostedAgent.currentDeviceId,
      );
      final pending = await sessions.pendingServerMessages(
        ownerUserId: hostedAgent.currentUserId,
        ownerDeviceId: hostedAgent.currentDeviceId,
      );
      for (final message in pending) {
        final runId = message.aiRunId;
        if (!mounted ||
            runId == null ||
            runId.trim().isEmpty ||
            _liveServerRunIds.contains(runId)) {
          continue;
        }
        try {
          await _resumeOneServerRun(
            message,
            runId: runId,
            hostedAgent: hostedAgent,
          );
        } catch (_) {
          // One unavailable or locally unpersistable run must not starve the
          // other conversations in this recovery batch. _resumeOneServerRun
          // already logs the precise failure and leaves this message pending.
          recoveryFailed = true;
        }
      }
      if (recoveryFailed) {
        _pendingServerRunResumeRequested = true;
        _schedulePendingServerRunResumeRetry();
      } else {
        _pendingServerRunResumeFailures = 0;
        _pendingServerRunResumeRetryTimer?.cancel();
        _pendingServerRunResumeRetryTimer = null;
      }
    } catch (error, stackTrace) {
      recoveryFailed = true;
      _pendingServerRunResumeRequested = true;
      _schedulePendingServerRunResumeRetry();
      developer.log(
        'failed to resume hosted chat runs',
        name: 'memora.chat',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      _resumingServerRuns = false;
      if (mounted && _pendingServerRunResumeRequested && !recoveryFailed) {
        unawaited(_resumePendingServerRuns());
      }
    }
  }

  Future<void> _resumeOneServerRun(
    ChatMessageRecord message, {
    required String runId,
    required HostedAgentService hostedAgent,
  }) async {
    final sessions = ref.read(chatSessionsProvider.notifier);
    final buffer = StringBuffer(message.content);
    final toolEvents = <String, Map<String, dynamic>>{};
    for (final raw in message.toolEvents) {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) continue;
      final key =
          (decoded['callId'] as String?) ??
          decoded['tool']?.toString() ??
          raw.hashCode.toString();
      toolEvents[key] = decoded;
    }

    bool isStillCurrent() {
      return sessions.isPendingServerRun(messageId: message.id, runId: runId);
    }

    void onResumeEvent(HostedAgentEvent event) {
      if (event.type == 'thinking.delta') return;
      final tool = (event.data['tool'] ?? '').toString().trim();
      if (tool.isEmpty) return;
      final callId = (event.data['callId'] ?? '').toString().trim();
      final key = callId.isEmpty ? '$tool-${toolEvents.length}' : callId;
      switch (event.type) {
        case 'tool.call.started':
          toolEvents[key] = <String, dynamic>{
            'tool': tool,
            'state': 'started',
            if (callId.isNotEmpty) 'callId': callId,
            if ((event.data['query'] ?? '').toString().trim().isNotEmpty)
              'query': (event.data['query'] ?? '').toString().trim(),
          };
          break;
        case 'tool.call.completed':
          final sourceCount = event.data['sourceCount'];
          toolEvents[key] = <String, dynamic>{
            'tool': tool,
            'state': 'completed',
            if (callId.isNotEmpty) 'callId': callId,
            if (sourceCount is num && sourceCount > 0)
              'sourceCount': sourceCount.toInt(),
          };
          break;
        case 'tool.call.failed':
          toolEvents[key] = <String, dynamic>{
            'tool': tool,
            'state': 'failed',
            if (callId.isNotEmpty) 'callId': callId,
          };
          break;
      }
    }

    List<String> serializedToolEvents() => [
      for (final entry in toolEvents.values) jsonEncode(entry),
    ];

    try {
      await for (final delta in hostedAgent.resumeStream(
        runId,
        afterEventSeq: message.aiRunEventSeq ?? 0,
        onEvent: onResumeEvent,
      )) {
        if (!isStillCurrent()) return;
        if (delta.isEmpty) continue;
        if (hostedAgent.lastChunkIsFullAnswer) buffer.clear();
        buffer.write(delta);
        await sessions.updateMessage(
          message.copyWith(
            content: buffer.toString(),
            toolEvents: serializedToolEvents(),
            status: ChatMessageStatus.sending,
            aiRunEventSeq: hostedAgent.lastEventSeq,
            webUrls: hostedAgent.lastWebUrls,
          ),
        );
      }

      if (!isStillCurrent()) return;
      final answer = buffer.toString().trim();
      final s = ref.read(stringsProvider);
      if (hostedAgent.lastRunStatus == 'failed' ||
          hostedAgent.lastRunStatus == 'cancelled') {
        final friendly = localizedAiErrorMessage(
          s,
          hostedAgent.lastError ?? 'Hosted Agent failed.',
        );
        await sessions.updateMessage(
          message.copyWith(
            content: answer.isEmpty ? friendly : '$answer\n\n$friendly',
            toolEvents: serializedToolEvents(),
            status: ChatMessageStatus.failed,
            errorCode: hostedAgent.lastRunStatus == 'cancelled'
                ? 'hosted_run_cancelled'
                : 'hosted_run_failed',
            aiRunEventSeq: hostedAgent.lastEventSeq,
          ),
        );
        return;
      }
      if (answer.isEmpty) {
        final error = localizedAiErrorMessage(
          s,
          hostedAgent.lastError ?? 'Hosted Agent returned an empty answer.',
        );
        await sessions.updateMessage(
          message.copyWith(
            content: error,
            toolEvents: serializedToolEvents(),
            status: ChatMessageStatus.failed,
            errorCode: 'hosted_run_failed',
            aiRunEventSeq: hostedAgent.lastEventSeq,
          ),
        );
        return;
      }
      final citedWebUrls = extractValidWebCitations(
        response: answer,
        urls: hostedAgent.lastWebUrls,
      );
      var citedArticleIds = const <String>[];
      final session = ref.read(currentSessionProvider);
      if (message.usesDeviceClientTools &&
          session != null &&
          session.user.id == message.aiRunOwnerUserId &&
          session.device.id == message.aiRunOwnerDeviceId) {
        // Await the repository itself rather than interpreting a loading
        // articles provider as an empty vault. If hydration fails, the outer
        // recovery catch deliberately leaves this durable run pending and the
        // run-scoped refs intact for a later retry/restart.
        final articleRepository = await ref.read(
          articleRepositoryProvider.future,
        );
        citedArticleIds = await ref
            .read(agentClientToolStoreProvider)
            .resolveCitedArticleIds(
              binding: AgentToolRunBinding(
                ownerUserId: session.user.id,
                ownerDeviceId: session.device.id,
                runId: runId,
              ),
              answer: answer,
              localSources: hostedAgent.lastLocalSources
                  .map(
                    (source) => (id: source.id, articleRef: source.articleRef),
                  )
                  .toList(growable: false),
              existingArticleIds: articleRepository
                  .getAll()
                  .map((article) => article.id)
                  .toSet(),
            );
      }
      final privateEvidenceUsed = await _persistCompletedTurnPrivateEvidence(
        assistantMessage: message,
        serverPrivateEvidence: hostedAgent.lastPrivateEvidenceUsed,
      );
      await sessions.updateMessage(
        message.copyWith(
          content: answer,
          toolEvents: serializedToolEvents(),
          status: ChatMessageStatus.completed,
          articleIds: citedArticleIds,
          webUrls: citedWebUrls,
          method: citedArticleIds.isNotEmpty && citedWebUrls.isNotEmpty
              ? 'hybrid'
              : citedArticleIds.isNotEmpty
              ? 'local'
              : citedWebUrls.isNotEmpty
              ? 'web'
              : message.method,
          aiRunEventSeq: hostedAgent.lastEventSeq,
          privateEvidenceUsed: privateEvidenceUsed,
        ),
      );
    } on HostedAgentResumeException catch (error, stackTrace) {
      developer.log(
        'hosted chat run resume failed',
        name: 'memora.chat',
        error: error,
        stackTrace: stackTrace,
      );
      if (!isStillCurrent()) return;
      if (error.retryable) rethrow;
      final friendly = localizedAiErrorMessage(
        ref.read(stringsProvider),
        error,
      );
      await sessions.updateMessage(
        message.copyWith(
          content: buffer.isEmpty
              ? friendly
              : '${buffer.toString()}\n\n$friendly',
          status: ChatMessageStatus.failed,
          errorCode: error.statusCode == 404
              ? 'hosted_run_not_found'
              : 'hosted_run_failed',
          aiRunEventSeq: hostedAgent.lastEventSeq,
        ),
      );
    } catch (error, stackTrace) {
      // Local persistence failures and unexpected client errors are not
      // evidence that the durable server run failed. Keep the persisted run
      // pending and let the outer bounded backoff retry it.
      developer.log(
        'hosted chat run persistence/recovery failed',
        name: 'memora.chat',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  List<RagConversationTurn> _completedHistory(
    List<ChatMessageRecord> messages,
  ) => buildCompletedChatHistory(messages);

  Future<bool> _persistCompletedTurnPrivateEvidence({
    required ChatMessageRecord assistantMessage,
    ChatMessageRecord? userMessage,
    required bool serverPrivateEvidence,
  }) async {
    final sessions = ref.read(chatSessionsProvider.notifier);
    final messages = await sessions.messagesForThread(
      assistantMessage.threadId,
    );
    var assistantIndex = messages.indexWhere(
      (message) => message.id == assistantMessage.id,
    );
    ChatMessageRecord? sourceUser;
    if (userMessage != null &&
        userMessage.threadId == assistantMessage.threadId) {
      for (final message in messages) {
        if (message.id == userMessage.id) {
          sourceUser = message;
          break;
        }
      }
      sourceUser ??= userMessage;
    }
    if (sourceUser == null && assistantIndex >= 0) {
      for (var index = assistantIndex - 1; index >= 0; index--) {
        if (messages[index].role == ChatMessageRole.user) {
          sourceUser = messages[index];
          break;
        }
      }
    }
    var inheritedPrivateEvidence = false;
    if (assistantIndex < 0) assistantIndex = messages.length;
    for (var index = 0; index < assistantIndex; index++) {
      final message = messages[index];
      if (message.status == ChatMessageStatus.completed &&
          _chatMessageUsedPrivateEvidence(message)) {
        inheritedPrivateEvidence = true;
        break;
      }
    }
    final pairPrivateEvidence =
        serverPrivateEvidence ||
        inheritedPrivateEvidence ||
        (sourceUser != null && _chatMessageUsedPrivateEvidence(sourceUser)) ||
        _chatMessageUsedPrivateEvidence(assistantMessage);
    if (pairPrivateEvidence &&
        sourceUser != null &&
        !sourceUser.privateEvidenceUsed) {
      await sessions.updateMessage(
        sourceUser.copyWith(privateEvidenceUsed: true),
      );
    }
    return pairPrivateEvidence;
  }

  ChatMessageRecord? _findMessage(List<ChatMessageRecord> messages, String id) {
    for (final message in messages) {
      if (message.id == id) return message;
    }
    return null;
  }

  void _handleRunFailure({
    required ChatMessageRecord? pending,
    required Object error,
    required StackTrace stackTrace,
    required int runId,
  }) {
    if (runId != _answerRunId || !mounted) return;
    developer.log(
      'chat answer run failed outside the normal RAG error path',
      name: 'memora.chat',
      error: error,
      stackTrace: stackTrace,
    );
    final s = ref.read(stringsProvider);
    final friendlyMessage = localizedAiErrorMessage(s, error);
    if (pending != null) {
      ref
          .read(chatSessionsProvider.notifier)
          .replaceMessageInMemory(
            pending.copyWith(
              content: friendlyMessage,
              status: ChatMessageStatus.failed,
              errorCode: 'local_persistence_error',
            ),
          );
    }
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(friendlyMessage)));
    }
  }

  Future<void> _stopGeneration() async {
    if (!_loading) return;
    final stoppingRunId = _answerRunId;
    final control = _answerRunControls[stoppingRunId];
    if (control == null) return;

    control.cancelRequested = true;
    // Invalidate every UI/result callback before the first persistence or
    // network await. The still-running future retains [control] so a late
    // onRunCreated callback can attach-and-cancel or tombstone the server run.
    _answerRunId++;
    // A HostedAgentService observer intentionally carries `last*` state for
    // one run. Give any subsequent send a fresh observer while the cancelled
    // stream drains on its captured instance, so late terminal events cannot
    // contaminate the next answer's status or citations.
    final hostedAgent = ref.read(hostedAgentServiceProvider);
    hostedAgent?.cancelPendingCreate();
    ref.invalidate(hostedAgentServiceProvider);
    if (mounted) setState(() => _loading = false);

    final messageId = control.messageId;
    if (messageId == null) return;
    final sessions = ref.read(chatSessionsProvider.notifier);
    await sessions.markRunCancellationRequested(
      messageId: messageId,
      expectedRequestKey: control.requestKey,
    );
    final serverRunId = control.serverRunId;
    if (serverRunId != null) {
      await ref.read(agentClientToolLifecycleProvider).revokeRun(serverRunId);
      await sessions.requestServerRunCancellation(
        messageId: messageId,
        expectedRequestKey: control.requestKey,
        runId: serverRunId,
      );
    } else if (!control.agentRequestStarted || !control.durableRunExpected) {
      await sessions.completeUncreatedRunCancellation(
        messageId: messageId,
        expectedRequestKey: control.requestKey,
      );
    }
  }

  Future<void> _finishUnstartedCancellation(_AnswerRunControl control) async {
    final messageId = control.messageId;
    if (messageId == null) return;
    final sessions = ref.read(chatSessionsProvider.notifier);
    await sessions.markRunCancellationRequested(
      messageId: messageId,
      expectedRequestKey: control.requestKey,
    );
    final serverRunId = control.serverRunId;
    if (serverRunId != null) {
      await sessions.requestServerRunCancellation(
        messageId: messageId,
        expectedRequestKey: control.requestKey,
        runId: serverRunId,
      );
      return;
    }
    if (control.durableRunExpected && control.agentRequestStarted) {
      // The create transport ended without proving whether the backend
      // committed the stable key. Keep `hosted_cancel_requested`; startup or
      // lifecycle reconciliation will GET by key and either cancel the found
      // run or complete Stop after repeated 404s.
      return;
    }
    await sessions.completeUncreatedRunCancellation(
      messageId: messageId,
      expectedRequestKey: control.requestKey,
    );
  }

  void _finishLoading(int runId) {
    // Only the current run may release the loading flag; a stale run must not
    // unlock the input while a retry is already in progress.
    if (runId != _answerRunId) return;
    if (mounted) {
      setState(() => _loading = false);
      _schedulePendingServerRunResume();
    }
  }

  /// Updates the jump-to-bottom button's visibility as the user scrolls:
  /// shown whenever the viewport is not at the very bottom of the list.
  void _onListScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final atBottom =
        position.pixels >= position.maxScrollExtent - 1 &&
        position.maxScrollExtent > 0;
    final show = !atBottom && position.maxScrollExtent > 0;
    if (show != _showJumpToBottom) {
      setState(() => _showJumpToBottom = show);
    }
  }

  /// User-triggered scroll to the latest message (jump-to-bottom button).
  void _jumpToBottom() {
    if (!_scrollController.hasClients) return;
    FocusScope.of(context).unfocus();
    _scrollController.animateTo(
      _scrollController.position.maxScrollExtent,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  Rect? _anchorRectFor(GlobalKey anchorKey, NavigatorState navigator) {
    final box = anchorKey.currentContext?.findRenderObject() as RenderBox?;
    final overlayBox =
        navigator.overlay?.context.findRenderObject() as RenderBox?;
    if (box == null || overlayBox == null || !box.attached) return null;
    return box.localToGlobal(Offset.zero, ancestor: overlayBox) & box.size;
  }

  Future<void> _showChatTools() async {
    final restoreInputFocus = _inputFocusNode.hasFocus;
    if (restoreInputFocus) {
      _toolsParkingFocusNode.requestFocus();
    } else {
      FocusScope.of(context).unfocus();
    }
    if (ref.read(hostedAiEnabledProvider) &&
        ref.read(hostedAgentServiceProvider) == null) {
      unawaited(_refreshHostedCapabilities(forceNetwork: true));
    }
    final navigator = Navigator.of(context, rootNavigator: true);
    final localizations = MaterialLocalizations.of(context);
    final anchorRect = _anchorRectFor(_toolsAnchorKey, navigator);
    final route = GlassMenuRoute<_ChatToolAction>(
      anchorRect: anchorRect,
      side: GlassMenuSide.top,
      align: GlassMenuAlign.start,
      sideOffset: 10,
      minWidth: 196,
      maxWidth: 248,
      capturedThemes: InheritedTheme.capture(
        from: context,
        to: navigator.context,
      ),
      barrierLabel: localizations.scrimLabel,
      requestFocus: false,
      builder: (_) => Consumer(
        builder: (context, sheetRef, _) {
          final s = sheetRef.watch(stringsProvider);
          final hostedAgent = sheetRef.watch(hostedAgentServiceProvider);

          return ChatToolsSheet(
            s: s,
            onAddImage: () => Navigator.of(context).pop(_ChatToolAction.image),
            onAddFile: () => Navigator.of(context).pop(_ChatToolAction.file),
            onOpenSkills: hostedAgent == null
                ? null
                : () => Navigator.of(context).pop(_ChatToolAction.skill),
          );
        },
      ),
    );
    final action = await navigator.push(route);
    await route.completed;
    if (!mounted) return;
    switch (action) {
      case _ChatToolAction.image:
        await _pickImageAttachments();
        break;
      case _ChatToolAction.file:
        await _pickFileAttachments();
        break;
      case _ChatToolAction.skill:
        await _showChatSkills();
        break;
      case null:
        break;
    }
    if (mounted && restoreInputFocus) {
      _inputFocusNode.requestFocus();
    }
  }

  Future<void> _showChatSkills() async {
    final hostedAgent = ref.read(hostedAgentServiceProvider);
    if (hostedAgent == null) {
      showAppSnackBar(
        context,
        message: ref.read(stringsProvider).chatSkillsUnavailable,
      );
      return;
    }
    final selected = await showModalBottomSheet<HostedAgentSkill>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => ChatSkillsSheet(
        s: ref.read(stringsProvider),
        loadCatalog: hostedAgent.fetchSkillCatalog,
      ),
    );
    if (!mounted || selected == null) return;
    _controller.value = insertSkillMention(_controller.value, selected.name);
    _inputFocusNode.requestFocus();
  }

  void _showChatSettings() {
    final settings = ref.read(settingsProvider).valueOrNull;
    if (settings == null) return;
    FocusScope.of(context).unfocus();
    if (ref.read(hostedAiEnabledProvider) &&
        ref.read(hostedAgentServiceProvider) == null) {
      unawaited(_refreshHostedCapabilities(forceNetwork: true));
    }

    final navigator = Navigator.of(context, rootNavigator: true);
    final localizations = MaterialLocalizations.of(context);
    final anchorRect = _anchorRectFor(_settingsAnchorKey, navigator);
    navigator.push(
      GlassMenuRoute<void>(
        anchorRect: anchorRect,
        side: GlassMenuSide.bottom,
        align: GlassMenuAlign.end,
        sideOffset: 8,
        minWidth: 236,
        maxWidth: 296,
        capturedThemes: InheritedTheme.capture(
          from: context,
          to: navigator.context,
        ),
        barrierLabel: localizations.scrimLabel,
        requestFocus: false,
        builder: (_) => Consumer(
          builder: (context, sheetRef, _) {
            final s = sheetRef.watch(stringsProvider);
            final liveSettings =
                sheetRef.watch(settingsProvider).valueOrNull ?? settings;
            final hosted = sheetRef.watch(hostedAiEnabledProvider);
            final isLoading =
                hosted &&
                sheetRef.watch(hostedAiCapabilitiesProvider).isLoading;
            return ChatSettingsSheet(
              s: s,
              answerLength: liveSettings.chatAnswerLengthIndex,
              knowledgeSource: liveSettings.chatKnowledgeSourceIndex,
              webSearchEnabled: sheetRef.watch(chatWebSearchEnabledProvider),
              webSearchAvailable: sheetRef.watch(webSearchConfiguredProvider),
              webSearchLoading: isLoading,
              webSearchUnavailableMessage: hosted
                  ? (isLoading
                        ? s.chatHostedToolsLoading
                        : s.chatHostedToolsUnavailable)
                  : null,
              onToggleWebSearch: (enabled) =>
                  sheetRef.read(chatWebSearchEnabledProvider.notifier).state =
                      enabled,
              onChanged: (answerLength, knowledgeSource) => sheetRef
                  .read(settingsProvider.notifier)
                  .setChatPreferences(
                    answerLength: answerLength,
                    knowledgeSource: knowledgeSource,
                  ),
            );
          },
        ),
      ),
    );
  }

  void _onFeedback(String messageId, String? logId, int feedback) {
    final record = ref
        .read(chatSessionsProvider)
        .valueOrNull
        ?.messages
        .where((message) => message.id == messageId)
        .firstOrNull;
    unawaited(
      ref
          .read(chatSessionsProvider.notifier)
          .updateFeedback(messageId, feedback),
    );
    if (logId != null) {
      unawaited(
        ref.read(retrievalLogServiceProvider).updateFeedback(logId, feedback),
      );
    }
    if (record != null) {
      unawaited(
        ref
            .read(conversationFeedbackServiceProvider)
            .submit(
              messageId: record.id,
              threadId: record.threadId,
              feedback: feedback,
              retrievalLogId: record.logId ?? logId,
              method: record.method,
              isNoResult: record.isNoResult,
            ),
      );
    }
  }

  void _onCitationClick(String? logId, String articleId) {
    if (logId == null) return;
    ref.read(retrievalLogServiceProvider).recordCitationClick(logId, articleId);
  }

  /// Saves an assistant answer as a full-text memory: the answer text becomes
  /// the memory body, and the pipeline runs the tags/folder stages (no AI
  /// re-summarization of the answer).
  Future<void> _saveAnswerToMemory(ChatMessage message) async {
    final s = ref.read(stringsProvider);
    final text = message.text.trim();
    if (text.isEmpty) {
      showAppSnackBar(context, message: s.saveAnswerNoContent);
      return;
    }

    final articles = ref.read(articlesProvider).valueOrNull ?? [];
    if (articles.any((a) => a.url == _chatMemoryUrl(message.id))) {
      showAppSnackBar(context, message: s.saveAnswerExists);
      return;
    }

    try {
      final id = const Uuid().v4();
      final title = message.query == null || message.query!.trim().isEmpty
          ? s.appTitle
          : message.query!.trim();
      final article = Article(
        id: id,
        url: _chatMemoryUrl(message.id),
        title: _truncateTitle(title),
        source: SourcePlatform.local,
        isFullText: true,
        processingStatus: ProcessingStatus.pending,
      );
      // Full-text path: inject the answer text directly as the memory body,
      // then run only the tags/folder stages synchronously. Processing before
      // adding keeps the record out of the processing queue (which would try
      // to re-fetch the memora:// URL); when `add` fires the queue scan the
      // article is already completed and gets skipped.
      final processed = await ref
          .read(processingPipelineProvider)
          .processFile(article, text, fullText: true);
      await ref.read(articlesProvider.notifier).add(processed ?? article);
      if (mounted) {
        showAppSnackBar(context, message: s.saveAnswerSuccess);
      }
    } catch (e, st) {
      developer.log(
        'save answer failed: $e',
        name: 'memora.chat',
        error: e,
        stackTrace: st,
      );
      if (mounted) {
        showAppSnackBar(context, message: '${s.saveAnswerFailed}: $e');
      }
    }
  }

  String _chatMemoryUrl(String messageId) => 'memora://chat/$messageId';

  String _truncateTitle(String title) {
    return title.length > 60 ? title.substring(0, 60) : title;
  }

  Future<void> _startNewThread() async {
    await ref.read(chatSessionsProvider.notifier).startNewThread();
    _controller.clear();
  }

  Future<void> _selectThread(String threadId) async {
    if (!mounted) return;
    // Set the target without rebuilding the current conversation. The
    // provider update below mounts the selected thread with an entry tween;
    // ordinary startup hydration and streaming updates remain static.
    _historyTransitionThreadId = threadId;
    await ref.read(chatSessionsProvider.notifier).selectThread(threadId);
  }

  Future<void> _deleteThread(String threadId) async {
    final controls = _answerRunControls.values
        .where((control) => control.threadId == threadId)
        .toList(growable: false);
    for (final control in controls) {
      control.cancelRequested = true;
    }
    if (controls.any((control) => control.localRunId == _answerRunId)) {
      _answerRunId++;
      ref.invalidate(hostedAgentServiceProvider);
      if (mounted) setState(() => _loading = false);
    }

    final sessions = ref.read(chatSessionsProvider.notifier);
    // Persist Stop intent before the repository deletion. If onRunCreated won
    // first, deleteThread captures its run id in the tombstone; if deletion
    // wins, the callback's atomic attach fails and queues the late id there.
    for (final control in controls) {
      final messageId = control.messageId;
      if (messageId == null) continue;
      await sessions.markRunCancellationRequested(
        messageId: messageId,
        expectedRequestKey: control.requestKey,
      );
    }
    await sessions.deleteThread(
      threadId,
      ownerUserId: ref.read(hostedAgentServiceProvider)?.currentUserId,
    );
    // Only after the deletion tombstone is durable may local tool receipts be
    // erased. A crash at any earlier await leaves an explicit cancel intent;
    // a crash after deletion leaves the tombstone as the recovery authority.
    for (final control in controls) {
      final serverRunId = control.serverRunId;
      if (serverRunId != null) {
        await ref.read(agentClientToolLifecycleProvider).revokeRun(serverRunId);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<HostedAgentService?>(hostedAgentServiceProvider, (
      previous,
      next,
    ) {
      if (next != null && !identical(previous, next)) {
        _schedulePendingServerRunResume();
      }
    });
    ref.listen<AsyncValue<ChatSessionState>>(chatSessionsProvider, (
      previous,
      next,
    ) {
      if (next.hasValue && previous?.hasValue != true) {
        _schedulePendingServerRunResume();
      }
    });
    final articles = ref.watch(articlesProvider).valueOrNull ?? [];
    final articlesById = {for (final article in articles) article.id: article};
    final hasKnowledge = articles.any(
      (a) => a.processingStatus == ProcessingStatus.completed && a.hasMemory,
    );
    final s = ref.watch(stringsProvider);
    final chatAsync = ref.watch(chatSessionsProvider);
    final chatState = chatAsync.valueOrNull;
    final messages =
        chatState?.messages
            .map(ChatMessage.fromRecord)
            .toList(growable: false) ??
        const <ChatMessage>[];
    final chatUnavailable = chatAsync.hasError || chatAsync.isLoading;
    // Browsing tools and chat history is safe while an answer is in flight:
    // the pending record is persisted by id, so switching views does not
    // cancel or overwrite the active run.
    final drawerEnabled = chatState != null;
    final brightness = Theme.of(context).brightness;
    final topInset = MediaQuery.paddingOf(context).top;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final composerRestingBottom = bottomInset > 0 ? bottomInset + 4.0 : 8.0;

    return Focus(
      focusNode: _toolsParkingFocusNode,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: brightness == Brightness.dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        child: Scaffold(
          // The outer shell handles the keyboard inset and hides navigation.
          resizeToAvoidBottomInset: false,
          // Let the drawer be pulled out by a swipe starting anywhere on screen
          // (edge width 0 → full-width drag), not just the left edge.
          drawerEdgeDragWidth: 0,
          drawerEnableOpenDragGesture: drawerEnabled,
          drawer: chatState == null
              ? null
              : ChatHistoryDrawer(
                  threads: chatState.threads,
                  activeThreadId: chatState.activeThreadId,
                  s: s,
                  enabled: drawerEnabled,
                  onNewThread: _startNewThread,
                  onSelectThread: _selectThread,
                  onDeleteThread: _deleteThread,
                  onRenameThread: ref
                      .read(chatSessionsProvider.notifier)
                      .renameThread,
                  onSetThreadPinned: ref
                      .read(chatSessionsProvider.notifier)
                      .setThreadPinned,
                ),
          body: GlassBackdropGroup(
            child: Stack(
              fit: StackFit.expand,
              children: [
                GlassBackdropSource(
                  repaintToken: Object.hash(
                    chatState?.activeThreadId,
                    messages.length,
                    _loading,
                  ),
                  child: chatAsync.isLoading
                      ? const Center(child: CircularProgressIndicator())
                      : chatAsync.hasError
                      ? Center(child: Text(s.failedToLoad))
                      : messages.isEmpty
                      ? Padding(
                          padding: EdgeInsets.only(
                            bottom: composerRestingBottom + 56,
                          ),
                          child: ChatEmptyState(
                            hasKnowledge: hasKnowledge,
                            s: s,
                          ),
                        )
                      : TweenAnimationBuilder<double>(
                          key: ValueKey(
                            'chat-conversation-transition-${chatState!.activeThreadId}',
                          ),
                          tween: Tween(
                            begin:
                                chatState.activeThreadId ==
                                    _historyTransitionThreadId
                                ? 0
                                : 1,
                            end: 1,
                          ),
                          duration: const Duration(milliseconds: 320),
                          curve: Curves.easeOutCubic,
                          builder: (context, value, child) => Opacity(
                            key: ValueKey(
                              'chat-conversation-opacity-${chatState.activeThreadId}',
                            ),
                            opacity: value,
                            child: Transform.translate(
                              offset: Offset(0, 12 * (1 - value)),
                              child: child,
                            ),
                          ),
                          child: NotificationListener<ScrollNotification>(
                            onNotification: (notification) {
                              if (notification.metrics.axis == Axis.vertical) {
                                _onListScroll();
                              }
                              return false;
                            },
                            child: ListView.builder(
                              key: const ValueKey('chat-message-list'),
                              controller: _scrollController,
                              // Keep a bounded amount of already-built
                              // rich message UI around the viewport. This
                              // avoids reparsing long Markdown answers
                              // during quick scrolling.
                              cacheExtent: 800,
                              // Reserve top clearance below the floating header
                              // buttons and bottom clearance above the floating
                              // composer + dock.
                              padding: EdgeInsets.fromLTRB(
                                16,
                                topInset + 68,
                                16,
                                composerRestingBottom + 74,
                              ),
                              itemCount: messages.length,
                              itemBuilder: (context, index) {
                                final message = messages[index];
                                return ChatBubble(
                                  key: ValueKey(
                                    'chat-message-reveal-${message.id}',
                                  ),
                                  message: message,
                                  articlesById: articlesById,
                                  onFeedback: (feedback) => _onFeedback(
                                    message.id,
                                    message.logId,
                                    feedback,
                                  ),
                                  onCitationClick: (articleId) =>
                                      _onCitationClick(
                                        message.logId,
                                        articleId,
                                      ),
                                  onSuggestionTap: _send,
                                  onRetry: _retry,
                                  onSave: _saveAnswerToMemory,
                                  onBrowseKnowledge: () {
                                    context.go(AppRoutes.knowledge);
                                  },
                                );
                              },
                            ),
                          ),
                        ),
                ),
                // Floating bottom composer + jump-to-bottom button sit outside
                // GlassBackdropSource so keyboard translation runs purely on
                // the GPU compositor layer without relayouting the list or
                // triggering backdrop snapshot readbacks.
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: ChatInputBar(
                    controller: _controller,
                    loadSkills: ref
                        .watch(hostedAgentServiceProvider)
                        ?.fetchSkillCatalog,
                    focusNode: _inputFocusNode,
                    loading: _loading || chatUnavailable,
                    s: s,
                    attachments: _attachmentDrafts,
                    onRemoveAttachment: _removeAttachment,
                    onSend: () => _send(),
                    onStop: _loading
                        ? () => unawaited(_stopGeneration())
                        : null,
                    onOpenTools: _showChatTools,
                    toolsAnchorKey: _toolsAnchorKey,
                    topAccessory: Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AnimatedOpacity(
                        opacity: _showJumpToBottom ? 1 : 0,
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOut,
                        child: IgnorePointer(
                          ignoring: !_showJumpToBottom,
                          child: _ChatTopButton(
                            surfaceKey: const ValueKey('chat-jump-surface'),
                            buttonKey: const ValueKey('chat-jump-button'),
                            icon: Icons.arrow_downward_rounded,
                            tooltip: s.chatJumpToBottom,
                            onPressed: _showJumpToBottom ? _jumpToBottom : null,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: topInset + 88,
                  child: _ChatTopFade(brightness: brightness),
                ),
                Positioned(
                  top: topInset + 8,
                  left: 0,
                  right: 0,
                  child: Padding(
                    // Match ChatInputBar so each top button shares a vertical
                    // centerline with the tool/send button below, including when
                    // the content row reaches its 760px desktop width cap.
                    padding: const EdgeInsets.only(left: 16, right: 8),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 760),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Builder(
                              builder: (drawerContext) => _ChatTopButton(
                                surfaceKey: const ValueKey(
                                  'chat-sidebar-surface',
                                ),
                                buttonKey: const ValueKey(
                                  'chat-sidebar-button',
                                ),
                                icon: Icons.menu_rounded,
                                tooltip: s.chatHistory,
                                onPressed: drawerEnabled
                                    ? () => Scaffold.of(
                                        drawerContext,
                                      ).openDrawer()
                                    : null,
                              ),
                            ),
                            KeyedSubtree(
                              key: _settingsAnchorKey,
                              child: _ChatTopButton(
                                surfaceKey: const ValueKey(
                                  'chat-settings-surface',
                                ),
                                buttonKey: const ValueKey(
                                  'chat-settings-button',
                                ),
                                icon: Icons.tune_rounded,
                                tooltip: s.chatSettings,
                                onPressed: _showChatSettings,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _localizedAttachmentError(
  LocaleStrings s,
  Object error, {
  bool hostedImages = false,
}) {
  if (error is! ChatAttachmentException) {
    return localizedAiErrorMessage(s, error);
  }
  final message = switch (error.code) {
    'too_many' =>
      hostedImages ? s.chatAgentImageTooMany : s.chatAttachmentTooMany,
    'too_large' || 'total_too_large' =>
      hostedImages ? s.chatAgentImageTooLarge : s.chatAttachmentTooLarge,
    'unsupported_type' => s.chatAttachmentUnsupported,
    'chat_model_no_image_input' => s.chatAttachmentVisionRequired,
    'chat_model_no_office_input' => s.chatAttachmentUnsupported,
    'hosted_file_limit' => s.chatHostedFileLimit,
    'pdf_no_text' => s.chatAttachmentPdfNoText,
    _ => s.chatAttachmentReadFailed,
  };
  final fileName = error.fileName?.trim() ?? '';
  return fileName.isEmpty ? message : '$message ($fileName)';
}

class _ChatTopFade extends StatelessWidget {
  final Brightness brightness;

  const _ChatTopFade({required this.brightness});

  @override
  Widget build(BuildContext context) {
    final color = brightness == Brightness.dark ? Colors.black : Colors.white;
    return IgnorePointer(
      child: DecoratedBox(
        key: const ValueKey('chat-top-fade'),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [color, color.withAlpha(242), color.withAlpha(0)],
            stops: const [0, 0.42, 1],
          ),
        ),
      ),
    );
  }
}

class _ChatTopButton extends StatelessWidget {
  final Key surfaceKey;
  final Key buttonKey;
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  const _ChatTopButton({
    required this.surfaceKey,
    required this.buttonKey,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox.square(
      key: surfaceKey,
      dimension: 48,
      child: Center(
        child: GlassButton(
          key: buttonKey,
          iconOnly: true,
          dimension: 44,
          material: GlassMaterial.clear,
          foregroundColor: isDark
              ? const Color(0xFFF5F5F7)
              : const Color(0xFF10273F),
          tooltip: tooltip,
          onPressed: onPressed,
          child: Icon(icon, size: 22),
        ),
      ),
    );
  }
}
