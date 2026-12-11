import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:memora/features/chat/chat_settings_sheet.dart';
import 'package:memora/shared/utils/locale_strings.dart';
import 'package:memora/shared/widgets/glass_menu.dart';

void main() {
  final s = LocaleStrings.of(2);

  testWidgets(
    'chat settings menu opens from anchor and dismisses on barrier tap',
    (tester) async {
      int? savedLength;
      int? savedSource;
      final anchorKey = GlobalKey();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Builder(
                  builder: (context) => FilledButton(
                    key: anchorKey,
                    onPressed: () {
                      final box =
                          anchorKey.currentContext!.findRenderObject()
                              as RenderBox;
                      final rect = box.localToGlobal(Offset.zero) & box.size;
                      Navigator.of(context).push(
                        GlassMenuRoute<void>(
                          anchorRect: rect,
                          side: GlassMenuSide.bottom,
                          align: GlassMenuAlign.end,
                          builder: (_) => ChatSettingsSheet(
                            s: s,
                            answerLength: 0,
                            knowledgeSource: 0,
                            onChanged: (a, k) async {
                              savedLength = a;
                              savedSource = k;
                            },
                            webSearchEnabled: false,
                            webSearchAvailable: true,
                            onToggleWebSearch: (_) {},
                          ),
                        ),
                      );
                    },
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('chat-settings-sheet')), findsOneWidget);
      expect(find.text(s.chatDetailed), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('chat-settings-length-detailed')),
      );
      await tester.pumpAndSettle();
      expect(savedLength, 1);
      expect(savedSource, 0);

      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('chat-settings-sheet')), findsNothing);
    },
  );

  testWidgets(
    'web search switch lives in chat settings menu and toggles live',
    (tester) async {
      var enabled = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => ChatSettingsSheet(
                s: s,
                answerLength: 0,
                knowledgeSource: 0,
                onChanged: (_, _) async {},
                webSearchEnabled: enabled,
                webSearchAvailable: true,
                onToggleWebSearch: (value) => setState(() => enabled = value),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey('chat-tools-web-search')));
      await tester.pump();

      expect(enabled, isTrue);
      expect(
        tester
            .widget<GlassMenuSwitchItem>(
              find.byKey(const ValueKey('chat-tools-web-search')),
            )
            .value,
        isTrue,
      );
    },
  );

  testWidgets('hosted capability loading never shows the BYOK Tavily hint', (
    tester,
  ) async {
    final zh = LocaleStrings.of(1);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatSettingsSheet(
            s: zh,
            answerLength: 0,
            knowledgeSource: 0,
            onChanged: (_, _) async {},
            webSearchEnabled: false,
            webSearchAvailable: false,
            webSearchLoading: true,
            webSearchUnavailableMessage: zh.chatHostedToolsLoading,
            onToggleWebSearch: (_) {},
          ),
        ),
      ),
    );

    expect(find.text(zh.chatHostedToolsLoading), findsOneWidget);
    expect(find.text(zh.webSearchNotConfigured), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });
}
