import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memora/features/chat/chat_tools_sheet.dart';
import 'package:memora/shared/utils/locale_strings.dart';

void main() {
  testWidgets('renders image, file and Skill menu items without web search', (
    tester,
  ) async {
    final actions = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatToolsSheet(
            s: LocaleStrings.of(2),
            onAddImage: () => actions.add('image'),
            onAddFile: () => actions.add('file'),
            onOpenSkills: () => actions.add('skill'),
          ),
        ),
      ),
    );

    for (final entry in const [
      (ValueKey('chat-tools-image-button'), 'image'),
      (ValueKey('chat-tools-file-button'), 'file'),
      (ValueKey('chat-tools-skill-button'), 'skill'),
    ]) {
      await tester.tap(find.byKey(entry.$1));
      await tester.pump();
      expect(actions.last, entry.$2);
    }
    expect(find.text('Tools'), findsOneWidget);
    expect(find.text('Image'), findsOneWidget);
    expect(find.text('File'), findsOneWidget);
    expect(find.text('Skills'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-tools-web-search')), findsNothing);
    expect(find.text('Thinking strength'), findsNothing);
  });
}
