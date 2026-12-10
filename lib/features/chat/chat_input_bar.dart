import 'package:flutter/material.dart';
import '../../data/services/hosted_agent_service.dart';
import 'chat_skill_text_field.dart';

import '../../data/services/chat_attachment_service.dart';
import '../../shared/utils/locale_strings.dart' show LocaleStrings;
import '../../shared/widgets/glass_surface.dart';

class ChatInputBar extends StatelessWidget {
  final TextEditingController controller;
  final Future<HostedAgentSkillCatalog> Function()? loadSkills;
  final bool loading;
  final LocaleStrings s;
  final VoidCallback onSend;
  final VoidCallback? onStop;
  final FocusNode? focusNode;
  final List<ChatAttachmentDraft> attachments;
  final ValueChanged<ChatAttachmentDraft>? onRemoveAttachment;

  /// Opens the tools bottom sheet ("+" button).
  final VoidCallback onOpenTools;

  const ChatInputBar({
    super.key,
    required this.controller,
    required this.loading,
    required this.s,
    required this.onSend,
    required this.onOpenTools,
    this.onStop,
    this.loadSkills,
    this.focusNode,
    this.attachments = const [],
    this.onRemoveAttachment,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Container(
      padding: EdgeInsets.only(
        left: 16,
        right: 8,
        top: 8,
        // Scaffold's resize-to-avoid-inset already lifts this bar above the
        // keyboard; keep only safe-area clearance (home indicator).
        bottom: MediaQuery.of(context).padding.bottom + 8,
      ),
      color: theme.scaffoldBackgroundColor,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: GlassSurface(
            material: GlassMaterial.clear,
            optics: GlassOptics.input(dark: dark),
            tintColor: dark ? const Color(0xFF1E2630) : Colors.white,
            borderRadius: 28,
            restHeight: 56,
            canvasOverflow: const EdgeInsets.fromLTRB(14, 10, 14, 22),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (attachments.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: _ChatAttachmentDrafts(
                        attachments: attachments,
                        removeTooltip: s.chatAttachmentRemove,
                        onRemove: onRemoveAttachment,
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Row(
                    children: [
                      // AI 对话工具页入口：左侧加号打开工具面板。
                      Transform.translate(
                        key: const ValueKey('chat-tools-button-offset'),
                        offset: const Offset(-2, 0),
                        child: GlassButton(
                          key: const ValueKey('chat-tools-button'),
                          iconOnly: true,
                          dimension: 48,
                          material: GlassMaterial.clear,
                          tooltip: s.chatTools,
                          onPressed: onOpenTools,
                          child: const Icon(
                            Icons.add_rounded,
                            key: ValueKey('chat-tools-plus-icon'),
                            size: 22,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: ChatSkillTextField(
                          controller: controller,
                          focusNode: focusNode,
                          s: s,
                          loadSkills: loadSkills,
                        ),
                      ),
                      const SizedBox(width: 6),
                      GlassButton(
                        key: const ValueKey('chat-send-button'),
                        iconOnly: true,
                        dimension: 48,
                        material: GlassMaterial.tinted,
                        tintColor: dark
                            ? const Color(0xFF00AEEF)
                            : const Color(0xFF10273F),
                        foregroundColor: Colors.white,
                        tooltip: loading
                            ? (onStop != null ? s.cancel : null)
                            : s.chatSend,
                        onPressed: loading ? onStop : onSend,
                        child: GlassSwap(
                          child: loading && onStop != null
                              ? const Icon(
                                  Icons.stop_rounded,
                                  key: ValueKey('chat-stop-icon'),
                                  size: 22,
                                )
                              : loading
                              ? const SizedBox(
                                  key: ValueKey('chat-loading-indicator'),
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(
                                  Icons.send_rounded,
                                  key: ValueKey('chat-send-icon'),
                                  size: 20,
                                ),
                        ),
                      ),
                    ],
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

class _ChatAttachmentDrafts extends StatelessWidget {
  final List<ChatAttachmentDraft> attachments;
  final String removeTooltip;
  final ValueChanged<ChatAttachmentDraft>? onRemove;

  const _ChatAttachmentDrafts({
    required this.attachments,
    required this.removeTooltip,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      key: const ValueKey('chat-attachment-drafts'),
      height: 64,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: attachments.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final draft = attachments[index];
          final attachment = draft.attachment;
          return Container(
            key: ValueKey('chat-attachment-draft-${attachment.id}'),
            width: attachment.isImage ? 64 : 176,
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.7),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                Positioned.fill(
                  child: attachment.isImage
                      ? Image.memory(
                          draft.previewBytes,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const Center(
                            child: Icon(Icons.broken_image_outlined),
                          ),
                        )
                      : Padding(
                          padding: const EdgeInsets.fromLTRB(10, 8, 28, 8),
                          child: Row(
                            children: [
                              Icon(
                                Icons.description_outlined,
                                size: 22,
                                color: colorScheme.primary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  attachment.originalFileName,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
                Positioned(
                  right: 2,
                  top: 2,
                  child: Tooltip(
                    message: removeTooltip,
                    child: InkWell(
                      key: ValueKey('chat-attachment-remove-${attachment.id}'),
                      customBorder: const CircleBorder(),
                      onTap: onRemove == null ? null : () => onRemove!(draft),
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: colorScheme.surface.withValues(alpha: 0.9),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.close_rounded, size: 16),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
