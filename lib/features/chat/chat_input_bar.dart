import 'dart:math' as math;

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

  /// Opens the tools menu ("+" button).
  final VoidCallback onOpenTools;

  /// Optional key attached around the "+" button so a `GlassMenuRoute` can
  /// anchor directly to it.
  final GlobalKey? toolsAnchorKey;

  /// Optional floating control positioned directly above the composer that
  /// rides along on the same GPU keyboard-avoidance translation (e.g. the
  /// jump-to-bottom button).
  final Widget? topAccessory;

  const ChatInputBar({
    super.key,
    required this.controller,
    required this.loading,
    required this.s,
    required this.onSend,
    required this.onOpenTools,
    this.toolsAnchorKey,
    this.onStop,
    this.loadSkills,
    this.focusNode,
    this.attachments = const [],
    this.onRemoveAttachment,
    this.topAccessory,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    // Keep the composer body cached in its own RepaintBoundary and pre-built
    // outside MediaQuery.viewInsetsOf so keyboard open/dismiss only updates a
    // compositor-layer Transform.translate instead of rebuilding 3 glass
    // shaders or relayouting the message list on every IME frame.
    final composer = RepaintBoundary(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (attachments.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _ChatAttachmentDrafts(
                    attachments: attachments,
                    removeTooltip: s.chatAttachmentRemove,
                    onRemove: onRemoveAttachment,
                  ),
                ),
              ],
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  // AI 对话工具菜单入口：独立圆形液态玻璃按钮。
                  KeyedSubtree(
                    key: toolsAnchorKey,
                    child: GlassButton(
                      key: const ValueKey('chat-tools-button'),
                      iconOnly: true,
                      dimension: 48,
                      material: GlassMaterial.clear,
                      tooltip: s.chatTools,
                      onPressed: onOpenTools,
                      child: SizedBox.square(
                        dimension: 36,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: dark
                                  ? const [
                                      Color(0xF01E2630),
                                      Color(0xD91E2630),
                                      Color(0x001E2630),
                                    ]
                                  : const [
                                      Color(0xF0F7FAFC),
                                      Color(0xD9F7FAFC),
                                      Color(0x00F7FAFC),
                                    ],
                              stops: const [0, 0.46, 1],
                            ),
                          ),
                          child: Center(
                            child: Icon(
                              Icons.add_rounded,
                              key: const ValueKey('chat-tools-plus-icon'),
                              size: 32,
                              color: dark ? Colors.white : const Color(0xFF101821),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GlassSurface(
                      material: GlassMaterial.clear,
                      optics: GlassOptics.input(dark: dark),
                      tintColor: dark ? const Color(0xFF1E2630) : Colors.white,
                      borderRadius: 24,
                      restHeight: 48,
                      canvasOverflow: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: ChatSkillTextField(
                            controller: controller,
                            focusNode: focusNode,
                            s: s,
                            loadSkills: loadSkills,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  GlassButton(
                    key: const ValueKey('chat-send-button'),
                    iconOnly: true,
                    dimension: 48,
                    material: GlassMaterial.tinted,
                    tintColor: theme.colorScheme.primary,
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
    );
    return _KeyboardLiftComposer(
      topAccessory: topAccessory,
      child: composer,
    );
  }
}

/// Translates the cached composer purely on the compositor layer as the OS
/// keyboard opens and dismisses, clamping cleanly above the persistent bottom
/// navigation bar without triggering any layout pass on the message list.
class _KeyboardLiftComposer extends StatelessWidget {
  final Widget? topAccessory;
  final Widget child;

  const _KeyboardLiftComposer({this.topAccessory, required this.child});

  static double restingBottomFor(double paddingBottom) =>
      paddingBottom > 0 ? paddingBottom + 4.0 : 8.0;

  static double liftFor({
    required double viewInsetsBottom,
    required double paddingBottom,
  }) {
    final restingBottom = restingBottomFor(paddingBottom);
    return math.max(0.0, viewInsetsBottom + 8.0 - restingBottom);
  }

  @override
  Widget build(BuildContext context) {
    final paddingBottom = MediaQuery.paddingOf(context).bottom;
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;
    final restingBottom = restingBottomFor(paddingBottom);
    final lift = liftFor(
      viewInsetsBottom: viewInsetsBottom,
      paddingBottom: paddingBottom,
    );
    return Transform.translate(
      offset: Offset(0, -lift),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ?topAccessory,
          Padding(
            padding: EdgeInsets.only(
              left: 16,
              right: 8,
              top: 6,
              bottom: restingBottom,
            ),
            child: child,
          ),
        ],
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
