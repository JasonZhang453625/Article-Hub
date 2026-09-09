import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memora/data/services/hosted_agent_service.dart';
import 'package:memora/features/chat/chat_skills_sheet.dart';
import 'package:memora/shared/utils/locale_strings.dart';

void main() {
  testWidgets('only title and skill rows; selecting a row returns that skill', (
    tester,
  ) async {
    HostedAgentSkill? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                selected = await showModalBottomSheet<HostedAgentSkill>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => ChatSkillsSheet(
                    s: LocaleStrings.of(1),
                    loadCatalog: () async => const HostedAgentSkillCatalog(
                      resourceRevision: 2,
                      skills: [
                        HostedAgentSkill(
                          name: 'office',
                          description: 'Read documents',
                        ),
                        HostedAgentSkill(
                          name: 'writing',
                          description: 'Writing workflow',
                        ),
                      ],
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('技能'), findsOneWidget);
    expect(find.byType(Checkbox), findsNothing);
    for (final label in ['全选', '清空', '应用', '取消', '智能体版本 2']) {
      expect(find.text(label), findsNothing);
    }
    expect(find.byKey(const ValueKey('chat-skill-office')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-skill-writing')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chat-skill-office')));
    await tester.pumpAndSettle();
    expect(selected?.name, 'office');
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed catalog can be retried', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatSkillsSheet(
            s: LocaleStrings.of(1),
            loadCatalog: () async {
              if (++calls == 1) throw Exception('offline');
              return const HostedAgentSkillCatalog(
                resourceRevision: 2,
                skills: [],
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-skills-retry')));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text(LocaleStrings.of(1).chatSkillsEmpty), findsOneWidget);
  });
}
