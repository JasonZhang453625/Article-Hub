import 'package:flutter/material.dart';

import '../../data/services/hosted_agent_service.dart';
import '../../shared/utils/locale_strings.dart';
import '../../shared/utils/skill_descriptions.dart';

/// A Skill picker. Tapping a row inserts a mention in the current draft.
class ChatSkillsSheet extends StatefulWidget {
  final LocaleStrings s;
  final Future<HostedAgentSkillCatalog> Function() loadCatalog;

  const ChatSkillsSheet({
    super.key,
    required this.s,
    required this.loadCatalog,
  });

  @override
  State<ChatSkillsSheet> createState() => _ChatSkillsSheetState();
}

class _ChatSkillsSheetState extends State<ChatSkillsSheet> {
  late Future<HostedAgentSkillCatalog> _catalog;

  @override
  void initState() {
    super.initState();
    _catalog = widget.loadCatalog();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.65,
        ),
        child: Material(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.s.chatSkillsTitle,
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                Flexible(
                  child: FutureBuilder<HostedAgentSkillCatalog>(
                    future: _catalog,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(
                            child: CircularProgressIndicator.adaptive(),
                          ),
                        );
                      }
                      if (snapshot.hasError || snapshot.data == null) {
                        return TextButton(
                          key: const ValueKey('chat-skills-retry'),
                          onPressed: () => setState(() {
                            _catalog = widget.loadCatalog();
                          }),
                          child: Text(
                            '${widget.s.chatSkillsLoadFailed} · ${widget.s.retry}',
                          ),
                        );
                      }
                      final skills = snapshot.data!.skills;
                      if (skills.isEmpty) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Text(widget.s.chatSkillsEmpty),
                        );
                      }
                      return ListView.separated(
                        shrinkWrap: true,
                        padding: EdgeInsets.zero,
                        itemCount: skills.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final skill = skills[index];
                          return Material(
                            color: theme.colorScheme.surfaceContainerHighest
                                .withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(14),
                            child: ListTile(
                              key: ValueKey('chat-skill-${skill.name}'),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              title: Text(
                                skill.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                localizedSkillDescription(
                                  widget.s,
                                  name: skill.name,
                                  description: skill.description,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () => Navigator.of(context).pop(skill),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
