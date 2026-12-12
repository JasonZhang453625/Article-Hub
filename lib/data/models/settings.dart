import 'package:flutter/material.dart';
import 'package:hive/hive.dart';

import 'source_platform.dart';

class AppSettings {
  static const int typeId = 2;

  // Read-time migration marker only. Never serialize it or copy it to new records.
  bool _hasLegacyProviderFields = false;
  bool get hasLegacyProviderFields => _hasLegacyProviderFields;

  static const String defaultHostedTextModel = 'deepseek-v4-pro';
  static const String defaultHostedVisionModel = 'sensenova-6.8-flash-lite';
  static const List<String> hostedTextModels = [
    'deepseek-v4-pro',
    'deepseek-v4-flash',
  ];
  static const List<String> hostedVisionModels = [
    'sensenova-6.8-flash-lite',
    'mimo-v2.5',
  ];

  static const Set<String> _retiredHostedTextModels = {
    'mimo-v2.5',
    'mimo-v2.5-pro',
  };

  /// SenseNova only guarantees temporary compatibility routing for the 6.7
  /// model id, so migrate persisted settings and backup imports to 6.8.
  static const Set<String> _legacyHostedVisionModels = {
    'sensenova-6.7-flash-lite',
  };

  /// Migrates the expired hosted MiMo text subscription to DeepSeek while
  /// preserving future server-advertised text model ids.
  static String normalizeHostedTextModel(String? value) {
    final normalized = value?.trim() ?? '';
    if (normalized.isEmpty || _retiredHostedTextModels.contains(normalized)) {
      return defaultHostedTextModel;
    }
    return normalized;
  }

  static String normalizeHostedVisionModel(String? value) {
    final normalized = value?.trim() ?? '';
    if (normalized.isEmpty || _legacyHostedVisionModels.contains(normalized)) {
      return defaultHostedVisionModel;
    }
    return normalized;
  }

  double fontSize;
  int webZoomPercent;

  /// 0 = system, 1 = light, 2 = dark
  int themeModeIndex;
  List<String> sourcePlatformOrder;
  List<String> hiddenSourcePlatforms;

  /// When true, the app checks the clipboard on launch/resume and offers to
  /// save a detected URL.
  bool clipboardDetectionEnabled;

  /// Backend-provided model id used for AI memory summarization.
  String hostedAiModel;

  /// Backend-provided model ids for chat and image understanding.
  String hostedChatModel;
  String hostedVisionModel;

  /// Language: 0 = follow system, 1 = Chinese, 2 = English
  int languageIndex;

  /// Summary verbosity: 0 = concise (3 bullets), 1 = detailed (adaptive by article length)
  int summaryVerbosityIndex;

  /// Chat answer length: 0 = short, 1 = detailed
  int chatAnswerLengthIndex;

  /// Chat knowledge source: 0 = knowledge base only, 1 = knowledge base + general knowledge
  int chatKnowledgeSourceIndex;

  /// When true, the Inbox/Progress tab is hidden in the bottom navigation bar.
  bool hideInboxTab;

  /// Font weight: 0 = normal (w400), 1 = medium (w500), 2 = semibold (w600), 3 = bold (w700)
  int fontWeightIndex;

  /// Startup tab: 0 = Chat, 1 = Knowledge
  int startupTabIndex;

  /// Memory list order: true = newest created first, false = oldest first.
  bool memorySortNewestFirst;

  /// First time the app was launched (milliseconds since epoch). Null until set.
  int? firstLaunchMs;

  /// Cumulative tokens consumed across all AI API calls.
  int totalTokensUsed;

  /// When true, the app automatically syncs changes to the cloud when logged
  /// in (on launch, app resume, or connectivity regain). When false, only
  /// manual sync via the account screen runs.
  bool cloudSyncEnabled;

  AppSettings({
    this.fontSize = 14.0,
    this.webZoomPercent = 100,
    this.themeModeIndex = 1,
    this.clipboardDetectionEnabled = true,
    this.hostedAiModel = defaultHostedTextModel,
    this.hostedChatModel = defaultHostedTextModel,
    this.hostedVisionModel = defaultHostedVisionModel,
    this.languageIndex = 0,
    this.summaryVerbosityIndex = 0,
    this.chatAnswerLengthIndex = 0,
    this.chatKnowledgeSourceIndex = 0,
    this.hideInboxTab = false,
    this.fontWeightIndex = 0,
    this.startupTabIndex = 0,
    this.memorySortNewestFirst = true,
    this.firstLaunchMs,
    this.totalTokensUsed = 0,
    this.cloudSyncEnabled = false,
    List<String>? sourcePlatformOrder,
    List<String>? hiddenSourcePlatforms,
  }) : sourcePlatformOrder = normalizeSourcePlatformOrder(
         sourcePlatformOrder ?? defaultSourcePlatformOrder,
       ),
       hiddenSourcePlatforms = normalizeHiddenSourcePlatforms(
         hiddenSourcePlatforms ?? const [],
       );

  static List<String> get defaultSourcePlatformOrder =>
      SourcePlatform.values.map((platform) => platform.name).toList();

  static List<String> normalizeSourcePlatformOrder(Iterable<String> order) {
    final validNames = defaultSourcePlatformOrder;
    final normalized = <String>[];

    for (final name in order) {
      if (validNames.contains(name) && !normalized.contains(name)) {
        normalized.add(name);
      }
    }

    for (final name in validNames) {
      if (!normalized.contains(name)) {
        normalized.add(name);
      }
    }

    return normalized;
  }

  static List<String> normalizeHiddenSourcePlatforms(Iterable<String> names) {
    final validNames = defaultSourcePlatformOrder.toSet();
    final normalized = <String>[];

    for (final name in names) {
      if (validNames.contains(name) && !normalized.contains(name)) {
        normalized.add(name);
      }
    }

    return normalized;
  }

  List<SourcePlatform> get orderedSourcePlatforms {
    return sourcePlatformOrder
        .map((name) {
          try {
            return SourcePlatform.values.byName(name);
          } catch (_) {
            return null;
          }
        })
        .whereType<SourcePlatform>()
        .toList(growable: false);
  }

  Set<String> get hiddenSourcePlatformNameSet {
    return hiddenSourcePlatforms.toSet();
  }

  List<SourcePlatform> get visibleSourcePlatforms {
    final hiddenNames = hiddenSourcePlatformNameSet;
    return orderedSourcePlatforms
        .where((platform) => !hiddenNames.contains(platform.name))
        .toList(growable: false);
  }

  ThemeMode get themeMode {
    switch (themeModeIndex) {
      case 1:
        return ThemeMode.light;
      case 2:
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  FontWeight get fontWeight {
    switch (fontWeightIndex) {
      case 1:
        return FontWeight.w500;
      case 2:
        return FontWeight.w600;
      case 3:
        return FontWeight.w700;
      default:
        return FontWeight.w400;
    }
  }

  AppSettings copyWith({
    double? fontSize,
    int? webZoomPercent,
    int? themeModeIndex,
    bool? clipboardDetectionEnabled,
    String? hostedAiModel,
    String? hostedChatModel,
    String? hostedVisionModel,
    int? languageIndex,
    int? summaryVerbosityIndex,
    int? chatAnswerLengthIndex,
    int? chatKnowledgeSourceIndex,
    bool? hideInboxTab,
    int? fontWeightIndex,
    int? startupTabIndex,
    bool? memorySortNewestFirst,
    int? firstLaunchMs,
    int? totalTokensUsed,
    bool? cloudSyncEnabled,
    List<String>? sourcePlatformOrder,
    List<String>? hiddenSourcePlatforms,
  }) {
    return AppSettings(
      fontSize: fontSize ?? this.fontSize,
      webZoomPercent: webZoomPercent ?? this.webZoomPercent,
      themeModeIndex: themeModeIndex ?? this.themeModeIndex,
      clipboardDetectionEnabled:
          clipboardDetectionEnabled ?? this.clipboardDetectionEnabled,
      hostedAiModel: hostedAiModel ?? this.hostedAiModel,
      hostedChatModel: hostedChatModel ?? this.hostedChatModel,
      hostedVisionModel: hostedVisionModel ?? this.hostedVisionModel,
      languageIndex: languageIndex ?? this.languageIndex,
      summaryVerbosityIndex:
          summaryVerbosityIndex ?? this.summaryVerbosityIndex,
      chatAnswerLengthIndex:
          chatAnswerLengthIndex ?? this.chatAnswerLengthIndex,
      chatKnowledgeSourceIndex:
          chatKnowledgeSourceIndex ?? this.chatKnowledgeSourceIndex,
      hideInboxTab: hideInboxTab ?? this.hideInboxTab,
      fontWeightIndex: fontWeightIndex ?? this.fontWeightIndex,
      startupTabIndex: startupTabIndex ?? this.startupTabIndex,
      memorySortNewestFirst:
          memorySortNewestFirst ?? this.memorySortNewestFirst,
      firstLaunchMs: firstLaunchMs ?? this.firstLaunchMs,
      totalTokensUsed: totalTokensUsed ?? this.totalTokensUsed,
      cloudSyncEnabled: cloudSyncEnabled ?? this.cloudSyncEnabled,
      sourcePlatformOrder: sourcePlatformOrder ?? this.sourcePlatformOrder,
      hiddenSourcePlatforms:
          hiddenSourcePlatforms ?? this.hiddenSourcePlatforms,
    );
  }

  /// Serializes application preferences and backend model selections.
  Map<String, dynamic> toJson() {
    return {
      'fontSize': fontSize,
      'webZoomPercent': webZoomPercent,
      'themeModeIndex': themeModeIndex,
      'clipboardDetectionEnabled': clipboardDetectionEnabled,
      'hostedAiModel': hostedAiModel,
      'hostedChatModel': hostedChatModel,
      'hostedVisionModel': hostedVisionModel,
      'languageIndex': languageIndex,
      'summaryVerbosityIndex': summaryVerbosityIndex,
      'chatAnswerLengthIndex': chatAnswerLengthIndex,
      'chatKnowledgeSourceIndex': chatKnowledgeSourceIndex,
      'hideInboxTab': hideInboxTab,
      'fontWeightIndex': fontWeightIndex,
      'startupTabIndex': startupTabIndex,
      'memorySortNewestFirst': memorySortNewestFirst,
      'firstLaunchMs': firstLaunchMs,
      'totalTokensUsed': totalTokensUsed,
      'cloudSyncEnabled': cloudSyncEnabled,
      'sourcePlatformOrder': sourcePlatformOrder,
      'hiddenSourcePlatforms': hiddenSourcePlatforms,
    };
  }

  /// Serializes every setting needed to restore a local backup.
  Map<String, dynamic> toBackupJson() => toJson();

  /// Serializes cross-device configuration for account sync.
  Map<String, dynamic> toSyncJson() {
    return {'schemaVersion': 2, ...toJson()};
  }

  /// Parses settings JSON while safely ignoring legacy BYOK fields from older
  /// backups or sync payloads.
  factory AppSettings.fromJson(Map<String, dynamic> json) {
    return AppSettings(
      fontSize: (json['fontSize'] as num?)?.toDouble() ?? 14.0,
      webZoomPercent: (json['webZoomPercent'] as num?)?.toInt() ?? 100,
      themeModeIndex: (json['themeModeIndex'] as num?)?.toInt() ?? 1,
      clipboardDetectionEnabled: json['clipboardDetectionEnabled'] is bool
          ? json['clipboardDetectionEnabled'] as bool
          : true,
      hostedAiModel: normalizeHostedTextModel(
        json['hostedAiModel'] is String
            ? json['hostedAiModel'] as String
            : null,
      ),
      hostedChatModel: normalizeHostedTextModel(
        json['hostedChatModel'] is String
            ? json['hostedChatModel'] as String
            : (json['hostedAiModel'] is String
                  ? json['hostedAiModel'] as String
                  : null),
      ),
      hostedVisionModel: normalizeHostedVisionModel(
        json['hostedVisionModel'] is String
            ? json['hostedVisionModel'] as String
            : null,
      ),
      languageIndex: (json['languageIndex'] as num?)?.toInt() ?? 0,
      summaryVerbosityIndex:
          (json['summaryVerbosityIndex'] as num?)?.toInt() ?? 0,
      chatAnswerLengthIndex:
          (json['chatAnswerLengthIndex'] as num?)?.toInt() ?? 0,
      chatKnowledgeSourceIndex:
          (json['chatKnowledgeSourceIndex'] as num?)?.toInt() ?? 0,
      hideInboxTab: json['hideInboxTab'] is bool
          ? json['hideInboxTab'] as bool
          : false,
      fontWeightIndex: (json['fontWeightIndex'] as num?)?.toInt() ?? 0,
      startupTabIndex: (json['startupTabIndex'] as num?)?.toInt() ?? 0,
      memorySortNewestFirst: json['memorySortNewestFirst'] is bool
          ? json['memorySortNewestFirst'] as bool
          : true,
      firstLaunchMs: json['firstLaunchMs'] as int?,
      totalTokensUsed: (json['totalTokensUsed'] as num?)?.toInt() ?? 0,
      cloudSyncEnabled: json['cloudSyncEnabled'] is bool
          ? json['cloudSyncEnabled'] as bool
          : false,
      sourcePlatformOrder: (json['sourcePlatformOrder'] as List?)
          ?.whereType<String>()
          .toList(),
      hiddenSourcePlatforms: (json['hiddenSourcePlatforms'] as List?)
          ?.whereType<String>()
          .toList(),
    );
  }
}

class AppSettingsAdapter extends TypeAdapter<AppSettings> {
  @override
  final int typeId = AppSettings.typeId;

  // Retired BYOK field indices kept permanently reserved for binary
  // compatibility with older Hive boxes:
  // 6: aiBaseUrl, 7: aiApiKey, 8: aiModel,
  // 10: embeddingBaseUrl, 11: embeddingApiKey, 12: embeddingModel,
  // 22: tavilyApiKey, 23: aiProviderMode,
  // 25: chatAiBaseUrl, 26: chatAiApiKey, 27: chatAiModel,
  // 28: imageAiBaseUrl, 29: imageAiApiKey, 30: imageAiModel.
  // Never reuse these numbers for new fields.

  @override
  AppSettings read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{};
    for (int i = 0; i < numOfFields; i++) {
      fields[reader.readByte()] = reader.read();
    }
    return AppSettings(
        fontSize: (fields[0] as num?)?.toDouble() ?? 14.0,
        webZoomPercent: (fields[1] as num?)?.toInt() ?? 100,
        themeModeIndex: (fields[2] as num?)?.toInt() ?? 1,
        sourcePlatformOrder: (fields[3] as List?)?.cast<String>(),
        hiddenSourcePlatforms: (fields[4] as List?)?.cast<String>(),
        clipboardDetectionEnabled: (fields[5] as bool?) ?? true,
        languageIndex: (fields[9] as num?)?.toInt() ?? 0,
        summaryVerbosityIndex: (fields[13] as num?)?.toInt() ?? 0,
        chatAnswerLengthIndex: (fields[14] as num?)?.toInt() ?? 0,
        chatKnowledgeSourceIndex: (fields[15] as num?)?.toInt() ?? 0,
        hideInboxTab: (fields[16] as bool?) ?? false,
        fontWeightIndex: (fields[17] as num?)?.toInt() ?? 0,
        startupTabIndex: (fields[18] as num?)?.toInt() ?? 0,
        firstLaunchMs: fields[19] as int?,
        totalTokensUsed: (fields[20] as num?)?.toInt() ?? 0,
        memorySortNewestFirst: (fields[21] as bool?) ?? true,
        hostedAiModel: AppSettings.normalizeHostedTextModel(
          fields[24] as String?,
        ),
        hostedChatModel: AppSettings.normalizeHostedTextModel(
          (fields[31] as String?) ?? (fields[24] as String?),
        ),
        hostedVisionModel: AppSettings.normalizeHostedVisionModel(
          fields[32] as String?,
        ),
        cloudSyncEnabled: (fields[33] as bool?) ?? false,
      )
      .._hasLegacyProviderFields = const [
        6,
        7,
        8,
        10,
        11,
        12,
        22,
        23,
        25,
        26,
        27,
        28,
        29,
        30,
      ].any(fields.containsKey);
  }

  @override
  void write(BinaryWriter writer, AppSettings obj) {
    writer
      ..writeByte(20)
      ..writeByte(0)
      ..write(obj.fontSize)
      ..writeByte(1)
      ..write(obj.webZoomPercent)
      ..writeByte(2)
      ..write(obj.themeModeIndex)
      ..writeByte(3)
      ..write(obj.sourcePlatformOrder)
      ..writeByte(4)
      ..write(obj.hiddenSourcePlatforms)
      ..writeByte(5)
      ..write(obj.clipboardDetectionEnabled)
      ..writeByte(9)
      ..write(obj.languageIndex)
      ..writeByte(13)
      ..write(obj.summaryVerbosityIndex)
      ..writeByte(14)
      ..write(obj.chatAnswerLengthIndex)
      ..writeByte(15)
      ..write(obj.chatKnowledgeSourceIndex)
      ..writeByte(16)
      ..write(obj.hideInboxTab)
      ..writeByte(17)
      ..write(obj.fontWeightIndex)
      ..writeByte(18)
      ..write(obj.startupTabIndex)
      ..writeByte(19)
      ..write(obj.firstLaunchMs)
      ..writeByte(20)
      ..write(obj.totalTokensUsed)
      ..writeByte(21)
      ..write(obj.memorySortNewestFirst)
      ..writeByte(24)
      ..write(obj.hostedAiModel)
      ..writeByte(31)
      ..write(obj.hostedChatModel)
      ..writeByte(32)
      ..write(obj.hostedVisionModel)
      ..writeByte(33)
      ..write(obj.cloudSyncEnabled);
  }
}
