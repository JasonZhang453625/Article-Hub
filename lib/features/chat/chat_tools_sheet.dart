import 'package:flutter/material.dart';

import '../../data/models/ai_thinking_level.dart';
import '../../shared/utils/locale_strings.dart';
import '../../shared/widgets/glass_controls.dart';
import '../../shared/widgets/glass_surface.dart';

/// Bottom sheet listing chat tools and the backend-provided Skill entry.
class ChatToolsSheet extends StatelessWidget {
  final LocaleStrings s;

  /// Whether the session-level Agent web-search tool is enabled.
  final bool webSearchEnabled;

  /// Whether the selected AI path exposes a web-search tool.
  final bool webSearchAvailable;

  /// Whether Hosted Agent capabilities are currently being refreshed.
  final bool webSearchLoading;

  /// Mode-specific explanation shown when web search is unavailable.
  final String? webSearchUnavailableMessage;

  final AiThinkingLevel thinkingLevel;
  final bool thinkingAvailable;

  final ValueChanged<bool> onToggleWebSearch;
  final ValueChanged<AiThinkingLevel> onThinkingChanged;
  final VoidCallback? onAddImage;
  final VoidCallback? onAddFile;
  final VoidCallback? onOpenSkills;

  const ChatToolsSheet({
    super.key,
    required this.s,
    required this.webSearchEnabled,
    required this.webSearchAvailable,
    this.webSearchLoading = false,
    this.webSearchUnavailableMessage,
    required this.thinkingLevel,
    required this.thinkingAvailable,
    required this.onToggleWebSearch,
    required this.onThinkingChanged,
    this.onAddImage,
    this.onAddFile,
    this.onOpenSkills,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final colorScheme = theme.colorScheme;

    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: dark
              ? const Color(0xFF17202B)
              : const Color(0xFFF6F9FC),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Text(s.chatTools, style: theme.textTheme.titleMedium),
              const SizedBox(height: 16),
              Row(
                children: [
                  _ChatToolActionButton(
                    key: const ValueKey('chat-tools-image-button'),
                    icon: Icons.image_outlined,
                    label: s.chatToolsImage,
                    onTap: onAddImage,
                  ),
                  const SizedBox(width: 10),
                  _ChatToolActionButton(
                    key: const ValueKey('chat-tools-file-button'),
                    icon: Icons.description_outlined,
                    label: s.chatToolsFile,
                    onTap: onAddFile,
                  ),
                  const SizedBox(width: 10),
                  _ChatToolActionButton(
                    key: const ValueKey('chat-tools-skill-button'),
                    icon: Icons.auto_awesome_outlined,
                    label: s.chatToolsSkill,
                    onTap: onOpenSkills,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              GlassCard(
                borderRadius: 18,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                child: GlassSwitchTile(
                  key: const ValueKey('chat-tools-web-search'),
                  secondary: webSearchLoading
                      ? const SizedBox.square(
                          dimension: 22,
                          child: CircularProgressIndicator.adaptive(
                            strokeWidth: 2,
                          ),
                        )
                      : Icon(
                          Icons.public_rounded,
                          color: webSearchEnabled
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                        ),
                  title: Text(
                    s.chatToolsWebSearch,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: webSearchAvailable
                      ? null
                      : Text(
                          webSearchUnavailableMessage ??
                              s.webSearchNotConfigured,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                  value: webSearchEnabled,
                  onChanged: webSearchAvailable ? onToggleWebSearch : null,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Icon(
                    Icons.psychology_alt_rounded,
                    size: 20,
                    color: thinkingAvailable
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    s.chatThinkingStrength,
                    style: theme.textTheme.titleSmall,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              GlassTabs<AiThinkingLevel>(
                key: const ValueKey('chat-thinking-slider'),
                value: thinkingLevel,
                enabled: thinkingAvailable,
                semanticsLabel: s.chatThinkingStrength,
                onChanged: onThinkingChanged,
                options: [
                  GlassTabOption(
                    key: const ValueKey('chat-thinking-level-0'),
                    value: AiThinkingLevel.none,
                    label: s.chatThinkingNone,
                  ),
                  GlassTabOption(
                    key: const ValueKey('chat-thinking-level-1'),
                    value: AiThinkingLevel.low,
                    label: s.chatThinkingLow,
                  ),
                  GlassTabOption(
                    key: const ValueKey('chat-thinking-level-2'),
                    value: AiThinkingLevel.medium,
                    label: s.chatThinkingMedium,
                  ),
                  GlassTabOption(
                    key: const ValueKey('chat-thinking-level-3'),
                    value: AiThinkingLevel.max,
                    label: s.chatThinkingMax,
                  ),
                ],
              ),
              if (!thinkingAvailable) ...[
                const SizedBox(height: 8),
                Text(
                  s.chatThinkingDeepSeekOnly,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ChatToolActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _ChatToolActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: GlassButton(
        dimension: 68,
        borderRadius: 18,
        material: GlassMaterial.clear,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        foregroundColor: dark
            ? const Color(0xFFF5F5F7)
            : const Color(0xFF10273F),
        onPressed: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 22),
            const SizedBox(height: 5),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
