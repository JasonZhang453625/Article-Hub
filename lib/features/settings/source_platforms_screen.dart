import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/source_platform.dart';
import '../../shared/providers/settings_providers.dart';
import '../../shared/widgets/delayed_reveal.dart';
import '../../shared/widgets/glass_controls.dart';
import '../../shared/widgets/glass_surface.dart';

class SourcePlatformsScreen extends ConsumerWidget {
  const SourcePlatformsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsAsync = ref.watch(settingsProvider);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Source Platforms'),
      ),
      body: settingsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Error: $e'),
              ),
              const SizedBox(height: 8),
              GlassButton(
                material: GlassMaterial.tinted,
                tintColor: theme.colorScheme.primary,
                foregroundColor: Colors.white,
                onPressed: () => ref.invalidate(settingsProvider),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.refresh, size: 18),
                    SizedBox(width: 8),
                    Text('Retry'),
                  ],
                ),
              ),
            ],
          ),
        ),
        data: (settings) {
          return DelayedReveal(
            delayMs: 40,
            beginOffset: const Offset(0, 0.035),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: GlassCard(
                borderRadius: 24,
                padding: const EdgeInsets.all(16),
                showShadow: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Reorder And Hide',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Drag to change the chip order. Turn off platforms you '
                      'do not want to see in filters.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: isDark
                            ? Colors.white54
                            : const Color(0xFF6C8594),
                      ),
                    ),
                    const SizedBox(height: 10),
                    ReorderableListView.builder(
                      shrinkWrap: true,
                      buildDefaultDragHandles: false,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: settings.orderedSourcePlatforms.length,
                      onReorder: (oldIndex, newIndex) async {
                        final reordered = settings.orderedSourcePlatforms
                            .map((platform) => platform.name)
                            .toList();
                        if (newIndex > oldIndex) {
                          newIndex -= 1;
                        }
                        final moved = reordered.removeAt(oldIndex);
                        reordered.insert(newIndex, moved);
                        await ref
                            .read(settingsProvider.notifier)
                            .updateSourcePlatformOrder(reordered);
                      },
                      itemBuilder: (context, index) {
                        final platform =
                            settings.orderedSourcePlatforms[index];
                        final isVisible = !settings
                            .hiddenSourcePlatformNameSet
                            .contains(platform.name);

                        return Padding(
                          key: ValueKey(platform.name),
                          padding: EdgeInsets.only(
                            bottom: index ==
                                    settings.orderedSourcePlatforms.length - 1
                                ? 0
                                : 10,
                          ),
                          child: _SourcePlatformSettingRow(
                            platform: platform,
                            isVisible: isVisible,
                            theme: theme,
                            onVisibilityChanged: (value) {
                              ref
                                  .read(settingsProvider.notifier)
                                  .setSourcePlatformVisibility(
                                    platform.name,
                                    value,
                                  );
                            },
                            dragHandle: ReorderableDragStartListener(
                              index: index,
                              child: Icon(
                                Icons.drag_indicator_rounded,
                                color: isDark
                                    ? Colors.white38
                                    : const Color(0xFF8AA1AF),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SourcePlatformSettingRow extends StatelessWidget {
  final SourcePlatform platform;
  final bool isVisible;
  final ThemeData theme;
  final ValueChanged<bool> onVisibilityChanged;
  final Widget dragHandle;

  const _SourcePlatformSettingRow({
    required this.platform,
    required this.isVisible,
    required this.theme,
    required this.onVisibilityChanged,
    required this.dragHandle,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = theme.brightness == Brightness.dark;

    return GlassCard(
      borderRadius: 18,
      padding: const EdgeInsets.symmetric(vertical: 8),
      showShadow: false,
      child: Row(
        children: [
          const SizedBox(width: 10),
          dragHandle,
          const SizedBox(width: 8),
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: platform.accentColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              platform.icon,
              size: 18,
              color: platform.accentColor,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  platform.displayName,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: isVisible
                        ? theme.colorScheme.onSurface
                        : theme.colorScheme.onSurface.withValues(alpha: 0.5),
                  ),
                ),
                Text(
                  isVisible ? 'Visible in filters' : 'Hidden from filters',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: isDark
                        ? Colors.white54
                        : const Color(0xFF6C8594),
                  ),
                ),
              ],
            ),
          ),
          GlassSwitch(
            value: isVisible,
            onChanged: onVisibilityChanged,
          ),
          const SizedBox(width: 10),
        ],
      ),
    );
  }
}
