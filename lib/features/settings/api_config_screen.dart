import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/settings.dart';
import '../../data/services/hosted_ai_capabilities.dart';
import '../../shared/providers/ai_providers.dart';
import '../../shared/providers/auth_provider.dart';
import '../../shared/providers/locale_provider.dart';
import '../../shared/providers/settings_providers.dart';
import '../../shared/widgets/animated_dropdown.dart';
import '../../shared/widgets/delayed_reveal.dart';
import '../../shared/widgets/glass_controls.dart';
import '../../shared/widgets/glass_surface.dart';
import 'settings_widgets.dart';

class ApiConfigScreen extends ConsumerStatefulWidget {
  const ApiConfigScreen({super.key});

  @override
  ConsumerState<ApiConfigScreen> createState() => _ApiConfigScreenState();
}

class _ApiConfigScreenState extends ConsumerState<ApiConfigScreen> {
  static const Duration _autoSaveDelay = Duration(milliseconds: 400);

  late final TextEditingController _aiBaseUrlCtrl, _aiApiKeyCtrl, _aiModelCtrl;
  late final TextEditingController _chatAiBaseUrlCtrl,
      _chatAiApiKeyCtrl,
      _chatAiModelCtrl;
  late final TextEditingController _imageAiBaseUrlCtrl,
      _imageAiApiKeyCtrl,
      _imageAiModelCtrl;
  bool _initialized = false;
  bool _modeSaving = false;
  Timer? _autoSaveTimer;
  bool _chatDirty = false;
  bool _summaryDirty = false;
  bool _imageDirty = false;
  SettingsNotifier? _settingsNotifier;

  @override
  void initState() {
    super.initState();
    _aiBaseUrlCtrl = TextEditingController();
    _aiApiKeyCtrl = TextEditingController();
    _aiModelCtrl = TextEditingController();
    _chatAiBaseUrlCtrl = TextEditingController();
    _chatAiApiKeyCtrl = TextEditingController();
    _chatAiModelCtrl = TextEditingController();
    _imageAiBaseUrlCtrl = TextEditingController();
    _imageAiApiKeyCtrl = TextEditingController();
    _imageAiModelCtrl = TextEditingController();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _refreshHostedCapabilities();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _settingsNotifier = ref.read(settingsProvider.notifier);
    final s = ref.read(settingsProvider).valueOrNull;
    if (s != null) _initializeControllers(s);
  }

  void _initializeControllers(AppSettings settings) {
    if (_initialized) return;
    _initialized = true;
    _aiBaseUrlCtrl.text = settings.aiBaseUrl;
    _aiApiKeyCtrl.text = settings.aiApiKey;
    _aiModelCtrl.text = settings.aiModel;
    _chatAiBaseUrlCtrl.text = settings.chatAiBaseUrl;
    _chatAiApiKeyCtrl.text = settings.chatAiApiKey;
    _chatAiModelCtrl.text = settings.chatAiModel;
    _imageAiBaseUrlCtrl.text = settings.imageAiBaseUrl;
    _imageAiApiKeyCtrl.text = settings.imageAiApiKey;
    _imageAiModelCtrl.text = settings.imageAiModel;
  }

  @override
  void dispose() {
    _autoSaveTimer?.cancel();
    unawaited(_flushAutoSaves());
    _aiBaseUrlCtrl.dispose();
    _aiApiKeyCtrl.dispose();
    _aiModelCtrl.dispose();
    _chatAiBaseUrlCtrl.dispose();
    _chatAiApiKeyCtrl.dispose();
    _chatAiModelCtrl.dispose();
    _imageAiBaseUrlCtrl.dispose();
    _imageAiApiKeyCtrl.dispose();
    _imageAiModelCtrl.dispose();
    super.dispose();
  }

  void _refreshHostedCapabilities() {
    if (ref.read(currentSessionProvider) == null) return;
    HostedAiCapabilitiesCache.instance.clear();
    ref.invalidate(hostedAiCapabilitiesProvider);
  }

  void _scheduleAutoSave({
    bool chat = false,
    bool summary = false,
    bool image = false,
  }) {
    if (chat) _chatDirty = true;
    if (summary) _summaryDirty = true;
    if (image) _imageDirty = true;
    _autoSaveTimer?.cancel();
    _autoSaveTimer = Timer(_autoSaveDelay, () {
      unawaited(_flushAutoSaves());
    });
  }

  Future<void> _flushAutoSaves() async {
    final notifier = _settingsNotifier;
    if (notifier == null) return;

    final saveChat = _chatDirty;
    final saveSummary = _summaryDirty;
    final saveImage = _imageDirty;
    if (!saveChat && !saveSummary && !saveImage) return;

    _chatDirty = false;
    _summaryDirty = false;
    _imageDirty = false;

    final chatBaseUrl = _chatAiBaseUrlCtrl.text.trim();
    final chatApiKey = _chatAiApiKeyCtrl.text.trim();
    final chatModel = _chatAiModelCtrl.text.trim();
    final aiBaseUrl = _aiBaseUrlCtrl.text.trim();
    final aiApiKey = _aiApiKeyCtrl.text.trim();
    final aiModel = _aiModelCtrl.text.trim();
    final imageBaseUrl = _imageAiBaseUrlCtrl.text.trim();
    final imageApiKey = _imageAiApiKeyCtrl.text.trim();
    final imageModel = _imageAiModelCtrl.text.trim();

    try {
      if (saveChat) {
        await notifier.setChatAiConfig(
          baseUrl: chatBaseUrl,
          apiKey: chatApiKey,
          model: chatModel,
        );
      }
      if (saveSummary) {
        await notifier.setAiConfig(
          baseUrl: aiBaseUrl,
          apiKey: aiApiKey,
          model: aiModel,
        );
      }
      if (saveImage) {
        await notifier.setImageAiConfig(
          baseUrl: imageBaseUrl,
          apiKey: imageApiKey,
          model: imageModel,
        );
      }
    } catch (_) {
      // Ignore late flushes if the provider container was already disposed.
    }
  }

  Future<void> _toggleHosted(bool enabled) async {
    if (_modeSaving || ref.read(currentSessionProvider) == null) return;
    setState(() => _modeSaving = true);
    try {
      await ref
          .read(settingsProvider.notifier)
          .setAiProviderMode(enabled ? 1 : 0);
      if (enabled && mounted) {
        _refreshHostedCapabilities();
      }
    } finally {
      if (mounted) setState(() => _modeSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final settings = ref.watch(settingsProvider).valueOrNull;
    if (settings != null) _initializeControllers(settings);
    final isLoggedIn = ref.watch(currentSessionProvider) != null;
    final hostedEnabled = isLoggedIn && settings?.aiProviderMode == 1;
    final capabilities =
        ref.watch(hostedAiCapabilitiesProvider).valueOrNull ??
        const HostedAiCapabilities(
          chatModels: [],
          summaryModels: [],
          visionModels: [],
        );
    final chatModelOptions = hostedTextModelOptions(
      serverModels: capabilities.chatModels,
      builtInModels: AppSettings.hostedTextModels,
    );
    final summaryModelOptions = hostedTextModelOptions(
      serverModels: capabilities.summaryModels,
      builtInModels: AppSettings.hostedTextModels,
    );
    final visionModelOptions = hostedTextModelOptions(
      serverModels: capabilities.visionModels,
      builtInModels: AppSettings.hostedVisionModels,
    );
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cardColor = theme.colorScheme.surface;
    final outlineColor = theme.colorScheme.outline;

    return Scaffold(
      appBar: AppBar(title: Text(s.apiConfig)),
      body: DelayedReveal(
        delayMs: 40,
        beginOffset: const Offset(0, 0.035),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GlassCard(
                borderRadius: 24,
                showShadow: false,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: GlassSwitchTile(
                  key: const ValueKey('hosted-ai-switch'),
                  value: hostedEnabled,
                  onChanged: !isLoggedIn || _modeSaving ? null : _toggleHosted,
                  title: Text(
                    s.aiModeHosted,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: isLoggedIn ? null : theme.disabledColor,
                    ),
                  ),
                  subtitle: Text(
                    isLoggedIn ? s.aiModeHostedDesc : s.aiModeLoginRequired,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: isLoggedIn ? null : theme.disabledColor,
                    ),
                  ),
                  secondary: _modeSaving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          Icons.cloud_rounded,
                          color: isLoggedIn
                              ? theme.colorScheme.primary
                              : theme.disabledColor,
                        ),
                ),
              ),
              const SizedBox(height: 14),
              SectionLabel(
                label: hostedEnabled ? s.aiModeHosted : s.aiModeByok,
                theme: theme,
              ),
              const SizedBox(height: 8),
              if (hostedEnabled && settings != null) ...[
                _HostedModelCard(
                  key: const ValueKey('hosted-chat-card'),
                  icon: Icons.chat_bubble_rounded,
                  title: s.chatAiSection,
                  label: s.hostedModelLabel,
                  value: _hostedTextValue(
                    settings.hostedChatModel,
                    chatModelOptions,
                  ),
                  options: chatModelOptions,
                  onChanged: (value) {
                    if (value != null) {
                      ref
                          .read(settingsProvider.notifier)
                          .setHostedAiModels(chatModel: value);
                    }
                  },
                  theme: theme,
                  cardColor: cardColor,
                  outlineColor: outlineColor,
                ),
                const SizedBox(height: 14),
                _HostedModelCard(
                  key: const ValueKey('hosted-summary-card'),
                  icon: Icons.auto_awesome_rounded,
                  title: s.aiSummarySection,
                  label: s.hostedModelLabel,
                  value: _hostedTextValue(
                    settings.hostedAiModel,
                    summaryModelOptions,
                  ),
                  options: summaryModelOptions,
                  onChanged: (value) {
                    if (value != null) {
                      ref
                          .read(settingsProvider.notifier)
                          .setHostedAiModels(summaryModel: value);
                    }
                  },
                  theme: theme,
                  cardColor: cardColor,
                  outlineColor: outlineColor,
                ),
                const SizedBox(height: 14),
                _HostedModelCard(
                  key: const ValueKey('hosted-vision-card'),
                  icon: Icons.image_search_rounded,
                  title: s.imageAiSection,
                  label: s.hostedModelLabel,
                  value: _hostedVisionValue(
                    settings.hostedVisionModel,
                    visionModelOptions,
                  ),
                  options: visionModelOptions,
                  onChanged: (value) {
                    if (value != null) {
                      ref
                          .read(settingsProvider.notifier)
                          .setHostedAiModels(visionModel: value);
                    }
                  },
                  theme: theme,
                  cardColor: cardColor,
                  outlineColor: outlineColor,
                ),
                const SizedBox(height: 10),
              ] else ...[
                _ApiCard(
                  icon: Icons.chat_bubble_rounded,
                  title: s.chatAiSection,
                  fields: [
                    _field(
                      s.baseUrl,
                      _chatAiBaseUrlCtrl,
                      'https://api.openai.com/v1',
                      onChanged: (_) => _scheduleAutoSave(chat: true),
                    ),
                    _field(
                      s.apiKey,
                      _chatAiApiKeyCtrl,
                      'sk-...',
                      obscured: true,
                      onChanged: (_) => _scheduleAutoSave(chat: true),
                    ),
                    _field(
                      s.model,
                      _chatAiModelCtrl,
                      'gpt-4o-mini',
                      onChanged: (_) => _scheduleAutoSave(chat: true),
                    ),
                  ],
                  onEditingComplete: () => unawaited(_flushAutoSaves()),
                  theme: theme,
                  cardColor: cardColor,
                  outlineColor: outlineColor,
                  isDark: isDark,
                ),
                const SizedBox(height: 14),
                _ApiCard(
                  icon: Icons.auto_awesome_rounded,
                  title: s.aiSummarySection,
                  fields: [
                    _field(
                      s.baseUrl,
                      _aiBaseUrlCtrl,
                      'https://api.openai.com/v1',
                      onChanged: (_) => _scheduleAutoSave(summary: true),
                    ),
                    _field(
                      s.apiKey,
                      _aiApiKeyCtrl,
                      'sk-...',
                      obscured: true,
                      onChanged: (_) => _scheduleAutoSave(summary: true),
                    ),
                    _field(
                      s.model,
                      _aiModelCtrl,
                      'gpt-4o-mini',
                      onChanged: (_) => _scheduleAutoSave(summary: true),
                    ),
                  ],
                  onEditingComplete: () => unawaited(_flushAutoSaves()),
                  theme: theme,
                  cardColor: cardColor,
                  outlineColor: outlineColor,
                  isDark: isDark,
                ),
                const SizedBox(height: 14),
                _ApiCard(
                  icon: Icons.image_search_rounded,
                  title: s.imageAiSection,
                  fields: [
                    _field(
                      s.baseUrl,
                      _imageAiBaseUrlCtrl,
                      'https://api.openai.com/v1',
                      onChanged: (_) => _scheduleAutoSave(image: true),
                    ),
                    _field(
                      s.apiKey,
                      _imageAiApiKeyCtrl,
                      'sk-...',
                      obscured: true,
                      onChanged: (_) => _scheduleAutoSave(image: true),
                    ),
                    _field(
                      s.model,
                      _imageAiModelCtrl,
                      'mimo-v2.5',
                      onChanged: (_) => _scheduleAutoSave(image: true),
                    ),
                  ],
                  onEditingComplete: () => unawaited(_flushAutoSaves()),
                  theme: theme,
                  cardColor: cardColor,
                  outlineColor: outlineColor,
                  isDark: isDark,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  _Field _field(
    String label,
    TextEditingController ctrl,
    String hint, {
    bool obscured = false,
    ValueChanged<String>? onChanged,
  }) => _Field(
    label: label,
    controller: ctrl,
    hint: hint,
    obscured: obscured,
    onChanged: onChanged,
  );

  String _hostedTextValue(String value, List<String> options) {
    if (options.contains(value)) return value;
    if (options.contains(AppSettings.defaultHostedTextModel)) {
      return AppSettings.defaultHostedTextModel;
    }
    return options.isNotEmpty ? options.first : AppSettings.defaultHostedTextModel;
  }

  String _hostedVisionValue(String value, List<String> options) {
    if (options.contains(value)) return value;
    if (options.contains(AppSettings.defaultHostedVisionModel)) {
      return AppSettings.defaultHostedVisionModel;
    }
    return options.isNotEmpty
        ? options.first
        : AppSettings.defaultHostedVisionModel;
  }
}

class _Field {
  final String label;
  final TextEditingController controller;
  final String hint;
  final bool obscured;
  final ValueChanged<String>? onChanged;
  _Field({
    required this.label,
    required this.controller,
    required this.hint,
    this.obscured = false,
    this.onChanged,
  });
}

class _ApiCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final List<_Field> fields;
  final VoidCallback onEditingComplete;
  final ThemeData theme;
  final Color cardColor;
  final Color outlineColor;
  final bool isDark;

  const _ApiCard({
    required this.icon,
    required this.title,
    required this.fields,
    required this.onEditingComplete,
    required this.theme,
    required this.cardColor,
    required this.outlineColor,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      borderRadius: 24,
      padding: const EdgeInsets.all(16),
      showShadow: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: theme.colorScheme.primary),
              const SizedBox(width: 10),
              Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
            ],
          ),
          const SizedBox(height: 16),
          for (var i = 0; i < fields.length; i++) ...[
            Text(
              fields[i].label,
              style: theme.textTheme.labelLarge?.copyWith(
                color: isDark ? Colors.white70 : const Color(0xFF4A6678),
              ),
            ),
            const SizedBox(height: 6),
            GlassSurface(
              material: GlassMaterial.clear,
              optics: GlassOptics.input(dark: isDark),
              tintColor: isDark ? const Color(0xFF1F2730) : Colors.white,
              borderRadius: 16,
              restHeight: 48,
              canvasOverflow: const EdgeInsets.fromLTRB(10, 6, 10, 14),
              child: TextField(
                controller: fields[i].controller,
                obscureText: fields[i].obscured,
                onChanged: fields[i].onChanged,
                onEditingComplete: onEditingComplete,
                onTapOutside: (_) => onEditingComplete(),
                decoration: InputDecoration(
                  hintText: fields[i].hint,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  errorBorder: InputBorder.none,
                  focusedErrorBorder: InputBorder.none,
                  filled: false,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                ),
                style: theme.textTheme.bodyMedium,
              ),
            ),
            if (i < fields.length - 1) const SizedBox(height: 14),
          ],
        ],
      ),
    );
  }
}

class _HostedModelCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String label;
  final String value;
  final List<String> options;
  final ValueChanged<String?> onChanged;
  final ThemeData theme;
  final Color cardColor;
  final Color outlineColor;

  const _HostedModelCard({
    super.key,
    required this.icon,
    required this.title,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    required this.theme,
    required this.cardColor,
    required this.outlineColor,
  });

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      borderRadius: 24,
      padding: const EdgeInsets.all(16),
      showShadow: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: theme.colorScheme.primary),
              const SizedBox(width: 10),
              Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
            ],
          ),
          const SizedBox(height: 16),
          AnimatedDropdownButton<String>(
            key: ValueKey('hosted-model-$title-$value'),
            value: value,
            options: options,
            hint: label,
            labelOf: (v) => v,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}
