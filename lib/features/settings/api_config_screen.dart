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
import '../../shared/widgets/glass_surface.dart';

class ApiConfigScreen extends ConsumerStatefulWidget {
  const ApiConfigScreen({super.key});

  @override
  ConsumerState<ApiConfigScreen> createState() => _ApiConfigScreenState();
}

class _ApiConfigScreenState extends ConsumerState<ApiConfigScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _refreshHostedCapabilities();
    });
  }

  void _refreshHostedCapabilities() {
    if (ref.read(currentSessionProvider) == null) return;
    HostedAiCapabilitiesCache.instance.clear();
    ref.invalidate(hostedAiCapabilitiesProvider);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final settings = ref.watch(settingsProvider).valueOrNull;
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

    return Scaffold(
      appBar: AppBar(title: Text(s.apiConfig)),
      body: DelayedReveal(
        delayMs: 40,
        beginOffset: const Offset(0, 0.035),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: settings == null
              ? const SizedBox.shrink()
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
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
                    ),
                    const SizedBox(height: 10),
                  ],
                ),
        ),
      ),
    );
  }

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

class _HostedModelCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String label;
  final String value;
  final List<String> options;
  final ValueChanged<String?> onChanged;
  final ThemeData theme;

  const _HostedModelCard({
    super.key,
    required this.icon,
    required this.title,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    required this.theme,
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
