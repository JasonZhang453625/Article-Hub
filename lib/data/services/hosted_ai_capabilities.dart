import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../config/backend_config.dart';
import 'auth_service.dart';

/// Model list served by the Memora backend for hosted AI.
///
/// The server owns the canonical set of supported hosted models (see
/// `/ai/capabilities` on the backend). The client caches the response in
/// memory for a short window so the settings screen can populate its model
/// dropdowns without a network round trip on every rebuild.
class HostedAiCapabilities {
  final List<String> chatModels;
  final List<String> summaryModels;
  final List<String> visionModels;
  final bool agentAvailable;
  final int agentProtocolVersion;
  final Set<String>? agentTools;
  final HostedChatRunCapabilities? agentChatRuns;
  final HostedAgentImageInputCapabilities? agentImageInput;
  final HostedAgentClientToolsCapabilities? agentClientTools;
  final HostedTaskCapabilities? agentTasks;

  const HostedAiCapabilities({
    required this.chatModels,
    required this.summaryModels,
    required this.visionModels,
    this.agentAvailable = false,
    this.agentProtocolVersion = 1,
    this.agentTools,
    this.agentChatRuns,
    this.agentImageInput,
    this.agentClientTools,
    this.agentTasks,
  });

  factory HostedAiCapabilities.fromJson(Map<String, dynamic> json) {
    List<String> models(dynamic section) {
      if (section is! Map) return const [];
      final raw = section['models'];
      if (raw is! List) return const [];
      return raw.whereType<String>().toList(growable: false);
    }

    return HostedAiCapabilities(
      chatModels: models(json['chat']),
      summaryModels: models(json['summary']),
      visionModels: _visionModels(json['image']),
      agentAvailable: _agentAvailable(json['agent']),
      agentProtocolVersion: _agentProtocolVersion(json['agent']),
      agentTools: _agentTools(json['agent']),
      agentChatRuns: HostedChatRunCapabilities.fromAgentSection(json['agent']),
      agentImageInput: HostedAgentImageInputCapabilities.fromAgentSection(
        json['agent'],
      ),
      agentClientTools: HostedAgentClientToolsCapabilities.fromAgentSection(
        json['agent'],
      ),
      agentTasks: HostedTaskCapabilities.fromAgentSection(json['agent']),
    );
  }

  static List<String> _visionModels(dynamic imageSection) {
    if (imageSection is! Map) return const [];
    final providers = imageSection['providers'];
    if (providers is! List) return const [];
    final models = <String>[];
    for (final provider in providers) {
      if (provider is! Map) continue;
      if (provider['available'] != true) continue;
      final raw = provider['models'];
      if (raw is! List) continue;
      for (final model in raw.whereType<String>()) {
        if (!models.contains(model)) models.add(model);
      }
    }
    return models;
  }

  static Set<String>? _agentTools(dynamic agentSection) {
    if (agentSection is! Map || agentSection['tools'] is! List) return null;
    return Set.unmodifiable(
      (agentSection['tools'] as List).whereType<String>(),
    );
  }

  static int _agentProtocolVersion(dynamic agentSection) {
    if (agentSection is! Map) return 1;
    final value = agentSection['protocolVersion'];
    return value is int && value > 0 ? value : 1;
  }

  static bool _agentAvailable(dynamic agentSection) =>
      agentSection is Map && agentSection['available'] == true;

  /// Falls back to the built-in list when the server response is empty or
  /// malformed, so the settings screen never shows an empty dropdown.
  bool get hasServerChatModels => chatModels.isNotEmpty;

  bool get hasServerSummaryModels => summaryModels.isNotEmpty;

  bool get hasServerVisionModels => visionModels.isNotEmpty;
}

/// Fail-closed protocol-v4 contract for server-owned durable hosted chat.
class HostedChatRunCapabilities {
  static const int supportedProtocolVersion = 4;
  static const String supportedCreateEndpoint = '/ai/chat/runs';
  static const String supportedPromptSpecId = 'memora.chat';
  static const int supportedPromptSpecVersion = 2;
  static const String supportedPromptSpecWire = 'memora.chat@2';

  final List<String> models;
  final int conciseTokenLimit;
  final int detailedTokenLimit;
  final int maxBodyBytes;
  final int maxQuestionChars;
  final int maxHistoryMessages;
  final int maxHistoryMessageChars;
  final int maxHistoryChars;
  final int maxAttachments;
  final int maxAttachmentIdChars;
  final int maxAttachmentNameChars;
  final int maxAttachmentTextChars;
  final int maxTotalAttachmentTextChars;
  final int maxFiles;
  final int maxFileBytes;
  final int maxTotalFileBytes;
  final int maxPromptChars;
  final int maxImages;
  final int maxImageBytes;
  final int maxTotalImageBytes;

  const HostedChatRunCapabilities({
    required this.models,
    required this.conciseTokenLimit,
    required this.detailedTokenLimit,
    required this.maxBodyBytes,
    required this.maxQuestionChars,
    required this.maxHistoryMessages,
    required this.maxHistoryMessageChars,
    required this.maxHistoryChars,
    required this.maxAttachments,
    required this.maxAttachmentIdChars,
    required this.maxAttachmentNameChars,
    required this.maxAttachmentTextChars,
    required this.maxTotalAttachmentTextChars,
    required this.maxFiles,
    required this.maxFileBytes,
    required this.maxTotalFileBytes,
    required this.maxPromptChars,
    required this.maxImages,
    required this.maxImageBytes,
    required this.maxTotalImageBytes,
  });

  static HostedChatRunCapabilities? fromAgentSection(dynamic agentSection) {
    if (agentSection is! Map || agentSection['protocolVersion'] is! int) {
      return null;
    }
    if ((agentSection['protocolVersion'] as int) < supportedProtocolVersion) {
      return null;
    }
    final raw = agentSection['chatRuns'];
    if (raw is! Map || raw['available'] != true) return null;
    const requiredKeys = {
      'protocolVersion',
      'createEndpoint',
      'durable',
      'promptSpec',
      'models',
      'available',
      'fields',
      'lengthTokenLimits',
      'limits',
      'privacy',
      'resultFields',
    };
    const allowedKeys = {...requiredKeys, 'migration'};
    if (!raw.keys.toSet().containsAll(requiredKeys) ||
        raw.keys.any((key) => !allowedKeys.contains(key))) {
      return null;
    }
    final promptSpec = raw['promptSpec'];
    final fields = raw['fields'];
    final tokenLimits = raw['lengthTokenLimits'];
    final limits = raw['limits'];
    final privacy = raw['privacy'];
    final resultFields = raw['resultFields'];
    final models = _strictNonEmptyStrings(raw['models']);
    if (raw['protocolVersion'] != supportedProtocolVersion ||
        raw['createEndpoint'] != supportedCreateEndpoint ||
        raw['durable'] != true ||
        promptSpec is! Map ||
        !_hasExactMapKeys(promptSpec, const {'id', 'version', 'wire'}) ||
        promptSpec['id'] != supportedPromptSpecId ||
        promptSpec['version'] != supportedPromptSpecVersion ||
        promptSpec['wire'] != supportedPromptSpecWire ||
        models == null ||
        fields is! Map ||
        !_hasExactMapKeys(fields, const {
          'knowledgeMode',
          'length',
          'language',
          'webSearch',
          'localKnowledge',
          'historyMessage',
        }) ||
        !_hasExactStrings(fields['knowledgeMode'], const ['only', 'hybrid']) ||
        !_hasExactStrings(fields['length'], const ['concise', 'detailed']) ||
        !_hasExactStrings(fields['language'], const [
          'follow-user',
          'zh-CN',
          'en',
        ]) ||
        fields['webSearch'] != 'boolean' ||
        fields['localKnowledge'] != 'boolean' ||
        !_hasExactHistoryMessageContract(fields['historyMessage']) ||
        resultFields is! Map ||
        !_hasExactMapKeys(resultFields, const {'privateEvidenceUsed'}) ||
        resultFields['privateEvidenceUsed'] != 'boolean' ||
        tokenLimits is! Map ||
        !_hasExactMapKeys(tokenLimits, const {'concise', 'detailed'}) ||
        limits is! Map ||
        !_hasSupportedLimitKeys(limits) ||
        privacy is! Map ||
        !_hasExactMapKeys(privacy, const {
          'attachmentsWithWebSearch',
          'imagesWithWebSearch',
          'historyPrivateEvidenceWithWebSearch',
          'privateEvidencePropagation',
          'enforcement',
        }) ||
        privacy['attachmentsWithWebSearch'] != false ||
        privacy['imagesWithWebSearch'] != false ||
        privacy['historyPrivateEvidenceWithWebSearch'] != false ||
        privacy['privateEvidencePropagation'] != 'transitive' ||
        privacy['enforcement'] != 'fail-closed') {
      return null;
    }

    final concise = _strictPositiveInteger(tokenLimits['concise']);
    final detailed = _strictPositiveInteger(tokenLimits['detailed']);
    final parsedLimits = <String, int>{};
    for (final key in limits.keys.cast<String>()) {
      final value = _strictPositiveInteger(limits[key]);
      if (value == null) return null;
      parsedLimits[key] = value;
    }
    final maxFiles = parsedLimits['maxFiles'] ?? 4;
    final maxFileBytes = parsedLimits['maxFileBytes'] ?? 5 * 1024 * 1024;
    final maxTotalFileBytes =
        parsedLimits['maxTotalFileBytes'] ?? 12 * 1024 * 1024;
    if (concise == null ||
        detailed == null ||
        detailed < concise ||
        parsedLimits['maxHistoryMessages']! > 20 ||
        parsedLimits['maxHistoryMessageChars']! > 8000 ||
        parsedLimits['maxHistoryChars']! <
            parsedLimits['maxHistoryMessageChars']! ||
        parsedLimits['maxTotalAttachmentTextChars']! <
            parsedLimits['maxAttachmentTextChars']! ||
        maxTotalFileBytes < maxFileBytes ||
        parsedLimits['maxTotalImageBytes']! < parsedLimits['maxImageBytes']!) {
      return null;
    }

    return HostedChatRunCapabilities(
      models: List.unmodifiable(models),
      conciseTokenLimit: concise,
      detailedTokenLimit: detailed,
      maxBodyBytes: parsedLimits['maxBodyBytes']!,
      maxQuestionChars: parsedLimits['maxQuestionChars']!,
      maxHistoryMessages: parsedLimits['maxHistoryMessages']!,
      maxHistoryMessageChars: parsedLimits['maxHistoryMessageChars']!,
      maxHistoryChars: parsedLimits['maxHistoryChars']!,
      maxAttachments: parsedLimits['maxAttachments']!,
      maxAttachmentIdChars: parsedLimits['maxAttachmentIdChars']!,
      maxAttachmentNameChars: parsedLimits['maxAttachmentNameChars']!,
      maxAttachmentTextChars: parsedLimits['maxAttachmentTextChars']!,
      maxTotalAttachmentTextChars: parsedLimits['maxTotalAttachmentTextChars']!,
      maxFiles: maxFiles,
      maxFileBytes: maxFileBytes,
      maxTotalFileBytes: maxTotalFileBytes,
      maxPromptChars: parsedLimits['maxPromptChars']!,
      maxImages: parsedLimits['maxImages']!,
      maxImageBytes: parsedLimits['maxImageBytes']!,
      maxTotalImageBytes: parsedLimits['maxTotalImageBytes']!,
    );
  }

  bool supportsModel(String model) {
    final normalized = model.trim().toLowerCase();
    return normalized.isNotEmpty &&
        models.any((candidate) => candidate.toLowerCase() == normalized);
  }

  static bool _hasExactStrings(dynamic value, List<String> expected) {
    if (value is! List || value.length != expected.length) return false;
    for (var index = 0; index < expected.length; index++) {
      if (value[index] != expected[index]) return false;
    }
    return true;
  }

  static bool _hasExactHistoryMessageContract(dynamic value) {
    if (value is! Map ||
        !_hasExactMapKeys(value, const {
          'fields',
          'roles',
          'privateEvidence',
          'pairRule',
          'monotonicRule',
        })) {
      return false;
    }
    return _hasExactStrings(value['fields'], const [
          'role',
          'content',
          'private_evidence',
        ]) &&
        _hasExactStrings(value['roles'], const ['user', 'assistant']) &&
        value['privateEvidence'] == 'boolean' &&
        value['pairRule'] == 'same_value_on_completed_user_assistant_pair' &&
        value['monotonicRule'] == 'true_remains_true_for_all_later_pairs';
  }

  static List<String>? _strictNonEmptyStrings(dynamic value) {
    if (value is! List ||
        value.isEmpty ||
        value.any((item) => item is! String)) {
      return null;
    }
    final normalized = value
        .cast<String>()
        .map((item) => item.trim())
        .toList(growable: false);
    if (normalized.any((item) => item.isEmpty) ||
        normalized.toSet().length != normalized.length) {
      return null;
    }
    return normalized;
  }

  static int? _strictPositiveInteger(dynamic value) =>
      value is int && value > 0 ? value : null;

  static bool _hasExactMapKeys(Map value, Set<String> keys) =>
      value.length == keys.length && value.keys.toSet().containsAll(keys);

  static bool _hasSupportedLimitKeys(Map value) {
    const required = {
      'maxBodyBytes',
      'maxQuestionChars',
      'maxHistoryMessages',
      'maxHistoryMessageChars',
      'maxHistoryChars',
      'maxAttachments',
      'maxAttachmentIdChars',
      'maxAttachmentNameChars',
      'maxAttachmentTextChars',
      'maxTotalAttachmentTextChars',
      'maxPromptChars',
      'maxImages',
      'maxImageBytes',
      'maxTotalImageBytes',
    };
    const office = {'maxFiles', 'maxFileBytes', 'maxTotalFileBytes'};
    final keys = value.keys.toSet();
    if (!keys.containsAll(required) ||
        keys.any((key) => !required.contains(key) && !office.contains(key))) {
      return false;
    }
    final officeKeys = keys.intersection(office);
    return officeKeys.isEmpty || officeKeys.length == office.length;
  }
}

HostedChatRunCapabilities? hostedChatRunsForModel(
  HostedAiCapabilities? capabilities,
  String model,
) {
  final chatRuns = capabilities?.agentChatRuns;
  if (capabilities == null ||
      !capabilities.agentAvailable ||
      capabilities.agentProtocolVersion <
          HostedChatRunCapabilities.supportedProtocolVersion ||
      chatRuns == null ||
      !chatRuns.supportsModel(model)) {
    return null;
  }
  return chatRuns;
}

const Set<String> hostedSummaryTaskProfiles = {
  'summary.chunk',
  'summary.final',
  'memory.tags',
  'memory.folder',
};

/// Resolves [configuredModel] to an executable protocol-v4 task model,
/// falling back to the first advertised candidate that supports all
/// [requiredProfiles] when a persisted model id is retired or renamed.
String? resolveHostedTaskModel(
  HostedAiCapabilities? capabilities, {
  required String configuredModel,
  required Set<String> requiredProfiles,
  List<String> preferredModels = const [],
}) {
  final tasks = capabilities?.agentTasks;
  if (capabilities == null ||
      !capabilities.agentAvailable ||
      capabilities.agentProtocolVersion <
          HostedChatRunCapabilities.supportedProtocolVersion ||
      tasks == null ||
      requiredProfiles.isEmpty) {
    return null;
  }

  bool supportsAll(String candidate) => requiredProfiles.every(
    (profileId) => tasks.profileForModel(profileId, candidate) != null,
  );

  final trimmed = configuredModel.trim();
  if (trimmed.isNotEmpty && supportsAll(trimmed)) {
    return trimmed;
  }

  final firstProfileId = requiredProfiles.first;
  final profileCandidates = tasks.profiles
      .where((profile) => profile.id == firstProfileId && profile.available)
      .expand((profile) => profile.models);
  for (final candidate in [...preferredModels, ...profileCandidates]) {
    final normalized = candidate.trim();
    if (normalized.isNotEmpty && supportsAll(normalized)) {
      return normalized;
    }
  }
  return null;
}

String? resolveHostedSummaryTaskModel(
  HostedAiCapabilities? capabilities,
  String configuredModel,
) => resolveHostedTaskModel(
  capabilities,
  configuredModel: configuredModel,
  requiredProfiles: hostedSummaryTaskProfiles,
  preferredModels: capabilities?.summaryModels ?? const [],
);

String? resolveHostedChatTaskModel(
  HostedAiCapabilities? capabilities,
  String configuredModel,
) => resolveHostedTaskModel(
  capabilities,
  configuredModel: configuredModel,
  requiredProfiles: const {'retrieval.rewrite'},
  preferredModels: capabilities?.chatModels ?? const [],
);

/// Resolves [configuredModel] to a supported protocol-v4 chat-run model,
/// falling back to the server-advertised chat models if needed.
String? resolveHostedChatRunModel(
  HostedAiCapabilities? capabilities,
  String configuredModel,
) {
  final trimmed = configuredModel.trim();
  if (trimmed.isNotEmpty &&
      hostedChatRunsForModel(capabilities, trimmed) != null) {
    return trimmed;
  }
  final chatRuns = capabilities?.agentChatRuns;
  if (capabilities == null || chatRuns == null) return null;
  for (final candidate in [...capabilities.chatModels, ...chatRuns.models]) {
    final normalized = candidate.trim();
    if (normalized.isNotEmpty &&
        hostedChatRunsForModel(capabilities, normalized) != null) {
      return normalized;
    }
  }
  return null;
}

/// Resolves [configuredModel] against server-advertised vision models when
/// available, preserving [configuredModel] before capabilities load.
String? resolveHostedVisionModel(
  HostedAiCapabilities? capabilities,
  String configuredModel,
) {
  final trimmed = configuredModel.trim();
  final serverModels = capabilities?.visionModels ?? const <String>[];
  if (serverModels.isNotEmpty) {
    final normalized = trimmed.toLowerCase();
    for (final candidate in serverModels) {
      if (candidate.trim().toLowerCase() == normalized) {
        return candidate.trim();
      }
    }
    return serverModels.first.trim();
  }
  return trimmed.isEmpty ? null : trimmed;
}

/// Fail-closed protocol-v4 contract for server-owned durable Pi task profiles.
class HostedTaskCapabilities {
  static const int supportedVersion = 1;
  static const String supportedCreateEndpoint = '/ai/tasks/runs';

  final int version;
  final String createEndpoint;
  final int maxBodyBytes;
  final List<HostedTaskProfileCapabilities> profiles;

  const HostedTaskCapabilities({
    required this.version,
    required this.createEndpoint,
    required this.maxBodyBytes,
    required this.profiles,
  });

  factory HostedTaskCapabilities.fromJson(Map<dynamic, dynamic> json) {
    final rawProfiles = json['profiles'];
    return HostedTaskCapabilities(
      version: json['version'] is int ? json['version'] as int : 0,
      createEndpoint: json['createEndpoint'] is String
          ? (json['createEndpoint'] as String).trim()
          : '',
      maxBodyBytes: json['maxBodyBytes'] is int
          ? json['maxBodyBytes'] as int
          : 0,
      profiles: rawProfiles is List
          ? rawProfiles
                .whereType<Map>()
                .map(HostedTaskProfileCapabilities.fromJson)
                .where((profile) => profile.isValid)
                .toList(growable: false)
          : const [],
    );
  }

  static HostedTaskCapabilities? fromAgentSection(dynamic agentSection) {
    if (agentSection is! Map ||
        agentSection['available'] != true ||
        agentSection['protocolVersion'] is! int) {
      return null;
    }
    if ((agentSection['protocolVersion'] as int) < 4) return null;
    final raw = agentSection['tasks'];
    if (raw is! Map) return null;
    final parsed = HostedTaskCapabilities.fromJson(raw);
    if (parsed.version != supportedVersion ||
        parsed.createEndpoint != supportedCreateEndpoint ||
        parsed.maxBodyBytes <= 0 ||
        parsed.profiles.isEmpty) {
      return null;
    }
    return parsed;
  }

  HostedTaskProfileCapabilities? profileForModel(
    String profileId,
    String model,
  ) {
    final normalizedModel = model.trim().toLowerCase();
    if (normalizedModel.isEmpty) return null;
    for (final profile in profiles) {
      if (profile.id == profileId &&
          profile.version == 1 &&
          profile.resultSchemaVersion == 1 &&
          profile.durable &&
          !profile.requiresImages &&
          profile.available &&
          profile.models.any(
            (candidate) => candidate.trim().toLowerCase() == normalizedModel,
          )) {
        return profile;
      }
    }
    return null;
  }
}

class HostedTaskProfileCapabilities {
  final String id;
  final int version;
  final int resultSchemaVersion;
  final bool durable;
  final bool requiresImages;
  final List<String> models;
  final bool available;

  const HostedTaskProfileCapabilities({
    required this.id,
    required this.version,
    required this.resultSchemaVersion,
    required this.durable,
    required this.requiresImages,
    required this.models,
    required this.available,
  });

  factory HostedTaskProfileCapabilities.fromJson(Map<dynamic, dynamic> json) {
    final rawModels = json['models'];
    return HostedTaskProfileCapabilities(
      id: json['id'] is String ? (json['id'] as String).trim() : '',
      version: json['version'] is int ? json['version'] as int : 0,
      resultSchemaVersion: json['resultSchemaVersion'] is int
          ? json['resultSchemaVersion'] as int
          : 0,
      durable: json['durable'] == true,
      requiresImages: json['requiresImages'] == true,
      models: rawModels is List
          ? rawModels
                .whereType<String>()
                .map((model) => model.trim())
                .where((model) => model.isNotEmpty)
                .toList(growable: false)
          : const [],
      available: json['available'] == true,
    );
  }

  bool get isValid =>
      id.isNotEmpty &&
      version > 0 &&
      resultSchemaVersion > 0 &&
      models.isNotEmpty;
}

class HostedAgentClientToolResultLimits {
  final int maxResultBytes;
  final int maxResultTokens;

  const HostedAgentClientToolResultLimits({
    required this.maxResultBytes,
    required this.maxResultTokens,
  });
}

class HostedAgentLocalSearchLimits extends HostedAgentClientToolResultLimits {
  final int maxResults;
  final int maxSnippetsPerResult;

  const HostedAgentLocalSearchLimits({
    required this.maxResults,
    required this.maxSnippetsPerResult,
    required super.maxResultBytes,
    required super.maxResultTokens,
  });
}

/// Fail-closed device-tool contract advertised by Agent protocol v3.
class HostedAgentClientToolsCapabilities {
  static const int supportedVersion = 1;
  static const Set<String> requiredTools = {'local_search', 'read_article'};

  final int version;
  final List<String> models;
  final Set<String> tools;
  final int maxTotalCalls;
  final int maxLocalSearchCalls;
  final int maxReadArticleCalls;
  final int maxResultBytes;
  final int leaseSeconds;
  final int waitSeconds;
  final int wallSeconds;
  final HostedAgentLocalSearchLimits localSearch;
  final HostedAgentClientToolResultLimits readArticle;

  const HostedAgentClientToolsCapabilities({
    required this.version,
    required this.models,
    required this.tools,
    required this.maxTotalCalls,
    required this.maxLocalSearchCalls,
    required this.maxReadArticleCalls,
    required this.maxResultBytes,
    required this.leaseSeconds,
    required this.waitSeconds,
    required this.wallSeconds,
    required this.localSearch,
    required this.readArticle,
  });

  static HostedAgentClientToolsCapabilities? fromAgentSection(
    dynamic agentSection,
  ) {
    if (agentSection is! Map || agentSection['protocolVersion'] is! int) {
      return null;
    }
    if ((agentSection['protocolVersion'] as int) < 3) return null;
    final raw = agentSection['clientTools'];
    if (raw is! Map || raw['available'] != true) return null;
    if (!_hasExactKeys(raw, const {
      'available',
      'version',
      'models',
      'tools',
      'limits',
    })) {
      return null;
    }
    final version = raw['version'];
    final models = _strictStringList(raw['models']);
    final parsedTools = _strictStringList(raw['tools']);
    final limits = raw['limits'];
    if (version != supportedVersion ||
        models == null ||
        models.isEmpty ||
        parsedTools == null ||
        parsedTools.isEmpty ||
        limits is! Map) {
      return null;
    }
    final tools = parsedTools.toSet();
    if (tools.length != requiredTools.length ||
        !tools.containsAll(requiredTools)) {
      return null;
    }

    final local = limits['localSearch'];
    final read = limits['readArticle'];
    if (!_hasExactKeys(limits, const {
          'maxTotalCalls',
          'maxLocalSearchCalls',
          'maxReadArticleCalls',
          'maxResultBytes',
          'leaseSeconds',
          'waitSeconds',
          'wallSeconds',
          'localSearch',
          'readArticle',
        }) ||
        local is! Map ||
        read is! Map ||
        !_hasExactKeys(local, const {
          'maxResults',
          'maxSnippetsPerResult',
          'maxResultBytes',
          'maxResultTokens',
        }) ||
        !_hasExactKeys(read, const {'maxResultBytes', 'maxResultTokens'})) {
      return null;
    }
    final maxTotalCalls = _strictPositiveInt(limits['maxTotalCalls']);
    final maxLocalSearchCalls = _strictPositiveInt(
      limits['maxLocalSearchCalls'],
    );
    final maxReadArticleCalls = _strictPositiveInt(
      limits['maxReadArticleCalls'],
    );
    final maxResultBytes = _strictPositiveInt(limits['maxResultBytes']);
    final leaseSeconds = _strictPositiveInt(limits['leaseSeconds']);
    final waitSeconds = _strictPositiveInt(limits['waitSeconds']);
    final wallSeconds = _strictPositiveInt(limits['wallSeconds']);
    final localMaxResults = _strictPositiveInt(local['maxResults']);
    final localMaxSnippets = _strictPositiveInt(local['maxSnippetsPerResult']);
    final localMaxBytes = _strictPositiveInt(local['maxResultBytes']);
    final localMaxTokens = _strictPositiveInt(local['maxResultTokens']);
    final readMaxBytes = _strictPositiveInt(read['maxResultBytes']);
    final readMaxTokens = _strictPositiveInt(read['maxResultTokens']);
    if (maxTotalCalls == null ||
        maxLocalSearchCalls == null ||
        maxReadArticleCalls == null ||
        maxResultBytes == null ||
        leaseSeconds == null ||
        waitSeconds == null ||
        wallSeconds == null ||
        localMaxResults == null ||
        localMaxSnippets == null ||
        localMaxBytes == null ||
        localMaxTokens == null ||
        readMaxBytes == null ||
        readMaxTokens == null) {
      return null;
    }
    if (maxLocalSearchCalls > maxTotalCalls ||
        maxReadArticleCalls > maxTotalCalls ||
        localMaxBytes > maxResultBytes ||
        readMaxBytes > maxResultBytes ||
        leaseSeconds > waitSeconds ||
        waitSeconds > wallSeconds ||
        maxResultBytes < 256 ||
        localMaxBytes < 256 ||
        readMaxBytes < 256 ||
        localMaxTokens < 32 ||
        readMaxTokens < 32) {
      return null;
    }

    return HostedAgentClientToolsCapabilities(
      version: version as int,
      models: List.unmodifiable(models),
      tools: Set.unmodifiable(tools),
      maxTotalCalls: maxTotalCalls,
      maxLocalSearchCalls: maxLocalSearchCalls,
      maxReadArticleCalls: maxReadArticleCalls,
      maxResultBytes: maxResultBytes,
      leaseSeconds: leaseSeconds,
      waitSeconds: waitSeconds,
      wallSeconds: wallSeconds,
      localSearch: HostedAgentLocalSearchLimits(
        maxResults: localMaxResults,
        maxSnippetsPerResult: localMaxSnippets,
        maxResultBytes: localMaxBytes,
        maxResultTokens: localMaxTokens,
      ),
      readArticle: HostedAgentClientToolResultLimits(
        maxResultBytes: readMaxBytes,
        maxResultTokens: readMaxTokens,
      ),
    );
  }

  bool supportsModel(String model) {
    final candidate = model.trim();
    return candidate.isNotEmpty && models.contains(candidate);
  }

  static List<String>? _strictStringList(dynamic value) {
    if (value is! List ||
        value.isEmpty ||
        value.any((item) => item is! String)) {
      return null;
    }
    final normalized = value
        .cast<String>()
        .map((item) => item.trim())
        .toList(growable: false);
    if (normalized.any((item) => item.isEmpty) ||
        normalized.toSet().length != normalized.length) {
      return null;
    }
    return normalized;
  }

  static int? _strictPositiveInt(dynamic value) =>
      value is int && value > 0 ? value : null;

  static bool _hasExactKeys(Map value, Set<String> keys) =>
      value.length == keys.length && value.keys.toSet().containsAll(keys);
}

HostedAgentClientToolsCapabilities? hostedAgentClientToolsForModel(
  HostedAiCapabilities? capabilities,
  String model,
) {
  final tools = capabilities?.agentClientTools;
  if (capabilities == null ||
      !capabilities.agentAvailable ||
      capabilities.agentProtocolVersion < 3 ||
      tools == null ||
      !tools.supportsModel(model)) {
    return null;
  }
  return tools;
}

class HostedAgentImageInputCapabilities {
  final List<String> models;
  final Set<String> mimeTypes;
  final int maxImages;
  final int maxImageBytes;
  final int maxTotalImageBytes;
  final int maxBodyBytes;

  const HostedAgentImageInputCapabilities({
    required this.models,
    required this.mimeTypes,
    required this.maxImages,
    required this.maxImageBytes,
    required this.maxTotalImageBytes,
    required this.maxBodyBytes,
  });

  factory HostedAgentImageInputCapabilities.fromJson(
    Map<dynamic, dynamic> json,
  ) {
    final models = _stringList(json['models']);
    final mimeTypes = _stringList(json['mimeTypes'])
        .map((value) => value.trim().toLowerCase())
        .where((value) => value.isNotEmpty)
        .toSet();
    return HostedAgentImageInputCapabilities(
      models: models,
      mimeTypes: Set.unmodifiable(mimeTypes),
      maxImages: _positiveInt(json['maxImages']),
      maxImageBytes: _positiveInt(json['maxImageBytes']),
      maxTotalImageBytes: _positiveInt(json['maxTotalImageBytes']),
      maxBodyBytes: _positiveInt(json['maxBodyBytes']),
    );
  }

  static HostedAgentImageInputCapabilities? fromAgentSection(
    dynamic agentSection,
  ) {
    if (agentSection is! Map) return null;
    final imageInput = agentSection['imageInput'];
    if (imageInput is! Map) return null;
    final parsed = HostedAgentImageInputCapabilities.fromJson(imageInput);
    if (parsed.models.isEmpty ||
        parsed.mimeTypes.isEmpty ||
        parsed.maxImages == 0 ||
        parsed.maxImageBytes == 0 ||
        parsed.maxTotalImageBytes == 0 ||
        parsed.maxBodyBytes == 0) {
      return null;
    }
    return parsed;
  }

  static List<String> _stringList(dynamic value) {
    if (value is! List) return const [];
    return value
        .whereType<String>()
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList(growable: false);
  }

  static int _positiveInt(dynamic value) =>
      value is int && value > 0 ? value : 0;
}

HostedAgentImageInputCapabilities? hostedAgentImageInputForModel(
  HostedAiCapabilities? capabilities,
  String model,
) {
  final normalizedModel = model.trim().toLowerCase();
  final imageInput = capabilities?.agentImageInput;
  if (capabilities == null ||
      !capabilities.agentAvailable ||
      capabilities.agentProtocolVersion < 2 ||
      imageInput == null ||
      normalizedModel.isEmpty ||
      !imageInput.models.any(
        (candidate) => candidate.trim().toLowerCase() == normalizedModel,
      )) {
    return null;
  }
  return imageInput;
}

/// Fetches hosted-AI capabilities from the backend.
class HostedAiCapabilitiesService {
  final AuthSession? Function() _getSession;
  final Future<AuthSession?> Function() _refreshSession;
  final http.Client _client;
  final Duration timeout;

  HostedAiCapabilitiesService({
    required AuthSession? Function() getSession,
    required Future<AuthSession?> Function() refreshSession,
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
  }) : _getSession = getSession,
       _refreshSession = refreshSession,
       _client = client ?? http.Client();

  Future<HostedAiCapabilities> fetch() async {
    final session = _getSession();
    if (session == null || !BackendConfig.isConfigured) {
      return const HostedAiCapabilities(
        chatModels: [],
        summaryModels: [],
        visionModels: [],
      );
    }
    final ownerUserId = session.user.id;
    final ownerDeviceId = session.device.id;
    var response = await _fetchForSession(session);
    if (response.statusCode == 401) {
      final refreshed = await _refreshSession();
      if (refreshed == null ||
          refreshed.user.id != ownerUserId ||
          refreshed.device.id != ownerDeviceId) {
        throw const HostedAiCapabilitiesException(
          'The hosted AI account or device changed during refresh.',
          statusCode: 401,
        );
      }
      // A capability read has no ambiguous write state. Retry exactly once
      // with the refreshed owner, then surface a second 401 to the caller.
      response = await _fetchForSession(refreshed);
    }
    if (response.statusCode != 200) {
      throw HostedAiCapabilitiesException(
        'Request failed with status ${response.statusCode}.',
        statusCode: response.statusCode,
      );
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const HostedAiCapabilitiesException('Invalid server response.');
    }
    return HostedAiCapabilities.fromJson(decoded);
  }

  Future<http.Response> _fetchForSession(AuthSession session) {
    return _client
        .get(
          BackendConfig.uri('/ai/capabilities'),
          headers: {'Authorization': 'Bearer ${session.accessToken}'},
        )
        .timeout(timeout);
  }

  Future<HostedAiCapabilities> fetchWithRetry({
    int maxAttempts = 3,
    Duration initialDelay = const Duration(milliseconds: 200),
  }) async {
    if (maxAttempts < 1) {
      throw ArgumentError.value(maxAttempts, 'maxAttempts', 'must be positive');
    }
    Object? lastError;
    StackTrace? lastStackTrace;
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      try {
        return await fetch();
      } catch (error, stackTrace) {
        lastError = error;
        lastStackTrace = stackTrace;
        if (!_isRetryable(error) || attempt + 1 >= maxAttempts) rethrow;
        final multiplier = 1 << attempt;
        await Future<void>.delayed(initialDelay * multiplier);
      }
    }
    Error.throwWithStackTrace(lastError!, lastStackTrace!);
  }

  static bool _isRetryable(Object error) {
    if (error is TimeoutException || error is http.ClientException) return true;
    if (error is HostedAiCapabilitiesException) {
      final status = error.statusCode;
      return status == null || status == 408 || status == 429 || status >= 500;
    }
    return false;
  }
}

/// Effective hosted text-model list for a purpose: server-driven when the
/// backend advertised models, built-in defaults otherwise.
List<String> hostedTextModelOptions({
  required List<String> serverModels,
  required List<String> builtInModels,
}) {
  return serverModels.isNotEmpty ? serverModels : builtInModels;
}

class HostedAiCapabilitiesException implements Exception {
  final String message;
  final int? statusCode;

  const HostedAiCapabilitiesException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// Keeps the last fetched capabilities in memory so repeated reads within a
/// short window (e.g. rebuilding the settings screen) do not hit the network
/// again. The list is deliberately not persisted: it is advisory UI data and
/// the backend is the source of truth.
class HostedAiCapabilitiesCache {
  static final HostedAiCapabilitiesCache instance = HostedAiCapabilitiesCache();

  HostedAiCapabilities? _value;
  DateTime? _fetchedAt;
  String? _scope;
  static const Duration _ttl = Duration(minutes: 5);

  HostedAiCapabilities? get value => _value;

  bool get isFresh {
    final fetchedAt = _fetchedAt;
    if (fetchedAt == null) return false;
    return DateTime.now().difference(fetchedAt) < _ttl;
  }

  bool isFreshFor(String scope) => _scope == scope && isFresh;

  Duration get remainingTtl {
    final fetchedAt = _fetchedAt;
    if (fetchedAt == null) return Duration.zero;
    final remaining = _ttl - DateTime.now().difference(fetchedAt);
    return remaining.isNegative ? Duration.zero : remaining;
  }

  void store(HostedAiCapabilities capabilities, {String scope = 'default'}) {
    _value = capabilities;
    _fetchedAt = DateTime.now();
    _scope = scope;
  }

  void clear() {
    _value = null;
    _fetchedAt = null;
    _scope = null;
  }
}
