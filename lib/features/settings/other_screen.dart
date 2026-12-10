import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/routes.dart';
import '../../shared/providers/passage_providers.dart';
import '../../shared/providers/locale_provider.dart';
import '../../shared/providers/settings_providers.dart';
import '../../shared/providers/pipeline_provider.dart';
import '../../shared/utils/snackbar_helpers.dart';
import '../../shared/widgets/delayed_reveal.dart';
import '../../shared/widgets/glass_controls.dart';
import '../../shared/widgets/glass_surface.dart';
import 'settings_widgets.dart';

class OtherScreen extends ConsumerWidget {
  const OtherScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cardColor = theme.colorScheme.surface;
    final outlineColor = theme.colorScheme.outline;
    final mutedColor = isDark ? Colors.white54 : const Color(0xFF6C8594);

    return Scaffold(
      appBar: AppBar(title: Text(s.settingsOther)),
      body: DelayedReveal(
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
                  SectionLabel(label: s.sourcePlatforms, theme: theme),
                  const SizedBox(height: 8),
                  NavTile(
                    icon: Icons.dynamic_feed_rounded,
                    title: s.reorderAndHide,
                    subtitle: s.reorderDesc,
                    cardColor: cardColor,
                    outlineColor: outlineColor,
                    isDark: isDark,
                    theme: theme,
                    onTap: () => context.push(AppRoutes.sourcePlatforms),
                  ),
                  const SizedBox(height: 16),
                  SectionLabel(label: s.data, theme: theme),
                  const SizedBox(height: 8),
                  GlassCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.backupRestore, style: theme.textTheme.titleMedium),
                        const SizedBox(height: 4),
                        Text(
                          s.backupDesc,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: mutedColor,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: GlassButton(
                                dimension: 44,
                                material: GlassMaterial.tinted,
                                tintColor: isDark
                                    ? const Color(0xFF00AEEF)
                                    : const Color(0xFF10273F),
                                foregroundColor: Colors.white,
                                onPressed: () => ref
                                    .read(backupServiceProvider)
                                    .exportBackup()
                                    .then((_) {}),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.file_upload_outlined,
                                      size: 18,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(s.export),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: GlassButton(
                                dimension: 44,
                                material: GlassMaterial.clear,
                                onPressed: () async {
                                  final backup = ref.read(backupServiceProvider);
                                  final result = await backup.importBackup();
                                  if (result != null) {
                                    ref.invalidate(articlesProvider);
                                    ref.invalidate(settingsProvider);
                                    if (!context.mounted) return;
                                    showAppSnackBar(
                                      context,
                                      message:
                                          '${s.imported} ${result.articles} ${s.nWithoutSummary}',
                                    );
                                  }
                                },
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.file_download_outlined,
                                      size: 18,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(s.import),
                                  ],
                                ),
                              ),
                            ),
                          ],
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
                      vertical: 8,
                    ),
                    child: GlassSwitchTile(
                      title: Text(
                        s.detectClipboard,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        s.detectClipboardDesc,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: mutedColor,
                        ),
                      ),
                      value: ref.watch(clipboardDetectionEnabledProvider),
                      onChanged: (v) => ref
                          .read(settingsProvider.notifier)
                          .setClipboardDetectionEnabled(v),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
