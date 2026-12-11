import 'package:flutter/material.dart';

import '../../shared/utils/locale_strings.dart';
import '../../shared/widgets/glass_menu.dart';

/// Liquid Glass Menu listing chat attachment & Skill actions, matching
/// `GlassMenu` in `liquidglass.onemorethink.dev/docs`.
class ChatToolsSheet extends StatelessWidget {
  final LocaleStrings s;
  final VoidCallback? onAddImage;
  final VoidCallback? onAddFile;
  final VoidCallback? onOpenSkills;

  const ChatToolsSheet({
    super.key,
    required this.s,
    this.onAddImage,
    this.onAddFile,
    this.onOpenSkills,
  });

  @override
  Widget build(BuildContext context) {
    return GlassMenuSurface(
      key: const ValueKey('chat-tools-menu'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GlassMenuLabel(s.chatTools),
          GlassMenuItem(
            key: const ValueKey('chat-tools-image-button'),
            icon: Icons.image_outlined,
            label: s.chatToolsImage,
            onTap: onAddImage,
          ),
          GlassMenuItem(
            key: const ValueKey('chat-tools-file-button'),
            icon: Icons.description_outlined,
            label: s.chatToolsFile,
            onTap: onAddFile,
          ),
          GlassMenuItem(
            key: const ValueKey('chat-tools-skill-button'),
            icon: Icons.auto_awesome_outlined,
            label: s.chatToolsSkill,
            onTap: onOpenSkills,
          ),
        ],
      ),
    );
  }
}
