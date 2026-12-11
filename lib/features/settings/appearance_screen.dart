import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/providers/locale_provider.dart';
import '../../shared/providers/settings_providers.dart';
import '../../shared/widgets/delayed_reveal.dart';
import '../../shared/widgets/glass_controls.dart';
import '../../shared/widgets/glass_surface.dart';
import 'settings_widgets.dart';

class AppearanceScreen extends ConsumerStatefulWidget {
  const AppearanceScreen({super.key});

  @override
  ConsumerState<AppearanceScreen> createState() => _AppearanceScreenState();
}

class _AppearanceScreenState extends ConsumerState<AppearanceScreen> {
  double? _draggingFontSize;
  double? _draggingWebZoom;

  @override
  Widget build(BuildContext context) {
    final settingsAsync = ref.watch(settingsProvider);
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final outlineColor = theme.colorScheme.outline;
    final mutedColor = isDark ? Colors.white54 : const Color(0xFF6C8594);

    return Scaffold(
      appBar: AppBar(title: Text(s.settingsAppearance)),
      body: settingsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (settings) => DelayedReveal(
          delayMs: 40,
          beginOffset: const Offset(0, 0.035),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SectionLabel(label: s.appearance, theme: theme),
                    const SizedBox(height: 8),
                    GlassCard(
                      padding: const EdgeInsets.all(16),
                      showShadow: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.themeMode, style: theme.textTheme.titleMedium),
                          const SizedBox(height: 10),
                          GlassTabs<int>(
                            value: settings.themeModeIndex,
                            semanticsLabel: s.themeMode,
                            onChanged: (v) =>
                                ref.read(settingsProvider.notifier).setThemeMode(v),
                            options: [
                              GlassTabOption(
                                value: 0,
                                icon: Icons.brightness_auto_rounded,
                                label: s.system,
                              ),
                              GlassTabOption(
                                value: 1,
                                icon: Icons.light_mode_rounded,
                                label: s.light,
                              ),
                              GlassTabOption(
                                value: 2,
                                icon: Icons.dark_mode_rounded,
                                label: s.dark,
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Text(s.language, style: theme.textTheme.titleMedium),
                          const SizedBox(height: 10),
                          GlassTabs<int>(
                            value: settings.languageIndex,
                            semanticsLabel: s.language,
                            onChanged: (v) =>
                                ref.read(settingsProvider.notifier).setLanguage(v),
                            options: [
                              GlassTabOption(
                                value: 0,
                                icon: Icons.language_rounded,
                                label: s.system,
                              ),
                              const GlassTabOption(
                                value: 1,
                                icon: Icons.translate_rounded,
                                label: '中文',
                              ),
                              const GlassTabOption(
                                value: 2,
                                icon: Icons.translate_rounded,
                                label: 'English',
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    SectionLabel(label: s.fontSizeSection, theme: theme),
                    const SizedBox(height: 8),
                    GlassCard(
                      padding: const EdgeInsets.all(16),
                      showShadow: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.text_fields_rounded,
                                size: 20,
                                color: theme.colorScheme.primary,
                              ),
                              const SizedBox(width: 10),
                              Text(s.textSize, style: theme.textTheme.titleMedium),
                              const Spacer(),
                              _ValuePill(
                                text:
                                    '${(_draggingFontSize ?? settings.fontSize).round()}',
                                color: theme.colorScheme.primary,
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              const Text(
                                'A',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: GlassSlider(
                                  value: _draggingFontSize ?? settings.fontSize,
                                  min: 10,
                                  max: 24,
                                  divisions: 14,
                                  semanticsLabel: s.textSize,
                                  onChanged: (v) =>
                                      setState(() => _draggingFontSize = v),
                                  onChangeEnd: (v) {
                                    ref
                                        .read(settingsProvider.notifier)
                                        .setFontSize(v);
                                    setState(() => _draggingFontSize = null);
                                  },
                                ),
                              ),
                              const SizedBox(width: 10),
                              const Text(
                                'A',
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(s.preview, style: theme.textTheme.bodyMedium),
                          const SizedBox(height: 14),
                          Divider(
                            height: 1,
                            color: outlineColor.withValues(alpha: 0.25),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Icon(
                                Icons.text_fields_rounded,
                                size: 20,
                                color: theme.colorScheme.primary,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                s.fontWeight,
                                style: theme.textTheme.titleMedium,
                              ),
                              const Spacer(),
                              _ValuePill(
                                text: const [
                                  'Normal',
                                  'Medium',
                                  'Semi-Bold',
                                  'Bold',
                                ][settings.fontWeightIndex],
                                color: theme.colorScheme.primary,
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          GlassSlider(
                            value: settings.fontWeightIndex.toDouble(),
                            min: 0,
                            max: 3,
                            divisions: 3,
                            semanticsLabel: s.fontWeight,
                            onChanged: (v) => ref
                                .read(settingsProvider.notifier)
                                .setFontWeightIndex(v.round()),
                          ),
                          const SizedBox(height: 14),
                          Divider(
                            height: 1,
                            color: outlineColor.withValues(alpha: 0.25),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Icon(
                                Icons.zoom_in_rounded,
                                size: 20,
                                color: theme.colorScheme.primary,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                s.defaultWebZoom,
                                style: theme.textTheme.titleMedium,
                              ),
                              const Spacer(),
                              _ValuePill(
                                text:
                                    '${(_draggingWebZoom ?? settings.webZoomPercent.toDouble()).round()}%',
                                color: theme.colorScheme.primary,
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          GlassSlider(
                            value:
                                _draggingWebZoom ??
                                settings.webZoomPercent.toDouble(),
                            min: 50,
                            max: 200,
                            divisions: 30,
                            semanticsLabel: s.defaultWebZoom,
                            onChanged: (v) =>
                                setState(() => _draggingWebZoom = v),
                            onChangeEnd: (v) {
                              ref
                                  .read(settingsProvider.notifier)
                                  .setWebZoom(v.round());
                              setState(() => _draggingWebZoom = null);
                            },
                          ),
                          const SizedBox(height: 4),
                          Text(
                            s.webZoomDesc,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: mutedColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    SectionLabel(label: s.preferences, theme: theme),
                    const SizedBox(height: 8),
                    GlassCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 16,
                      ),
                      showShadow: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.startupPage,
                            style: theme.textTheme.titleMedium,
                          ),
                          const SizedBox(height: 10),
                          GlassTabs<int>(
                            value: settings.startupTabIndex,
                            semanticsLabel: s.startupPage,
                            onChanged: (v) => ref
                                .read(settingsProvider.notifier)
                                .setStartupTabIndex(v),
                            options: [
                              GlassTabOption(
                                value: 0,
                                icon: Icons.chat_bubble_outline_rounded,
                                label: s.startupChat,
                              ),
                              GlassTabOption(
                                value: 1,
                                icon: Icons.library_books_outlined,
                                label: s.startupKnowledge,
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Divider(
                            height: 1,
                            color: outlineColor.withValues(alpha: 0.25),
                          ),
                          const SizedBox(height: 6),
                          GlassSwitchTile(
                            title: Text(
                              s.memorySortNewestFirst,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              s.memorySortNewestFirstDesc,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: mutedColor,
                              ),
                            ),
                            value: settings.memorySortNewestFirst,
                            onChanged: (v) => ref
                                .read(settingsProvider.notifier)
                                .setMemorySortNewestFirst(v),
                          ),
                          Divider(
                            height: 1,
                            color: outlineColor.withValues(alpha: 0.25),
                          ),
                          const SizedBox(height: 4),
                          GlassSwitchTile(
                            title: Text(
                              s.hideInboxTab,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              s.hideInboxTabDesc,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: mutedColor,
                              ),
                            ),
                            value: settings.hideInboxTab,
                            onChanged: (v) => ref
                                .read(settingsProvider.notifier)
                                .setHideInboxTab(v),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ValuePill extends StatelessWidget {
  final String text;
  final Color color;

  const _ValuePill({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
