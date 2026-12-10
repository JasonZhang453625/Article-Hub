import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memora/features/chat/chat_bubble.dart';
import 'package:memora/features/chat/chat_message.dart';
import 'package:memora/shared/providers/settings_providers.dart';

void main() {
  testWidgets('renders liquid glass rounded code block and LaTeX math', (
    tester,
  ) async {
    const markdown = r'''
Price is $100 and inline math is $E = mc^2$ plus \(a^2 + b^2 = c^2\).

$$\frac{-b \pm \sqrt{b^2 - 4ac}}{2a}$$

\[
\sum_{i=1}^{n} i = \frac{n(n+1)}{2}
\]

```dart
void main() => print('hello');
```
''';

    await tester.pumpWidget(
      ProviderScope(
        overrides: [languageIndexProvider.overrideWith((ref) => 2)],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ChatBubble(
                message: ChatMessage(
                  id: 'm1',
                  role: MessageRole.assistant,
                  text: markdown,
                ),
                articlesById: const {},
                onFeedback: (_) {},
                onCitationClick: (_) {},
                onSuggestionTap: (_) {},
                onRetry: (_) {},
                onSave: (_) async {},
                onBrowseKnowledge: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 4 LaTeX math expressions rendered via Math.tex (not raw source), while $100 remains plain text.
    expect(find.byType(Math), findsNWidgets(4));
    expect(find.textContaining(r'\frac{-b'), findsNothing);
    expect(find.textContaining(r'E = mc^2'), findsNothing);
    expect(find.textContaining(r'$100', findRichText: true), findsOneWidget);

    // Code block uses a clean rounded-rectangle container with neutral
    // surface and no flutter_markdown white outer box.
    final markdownBody = tester.widget<MarkdownBody>(find.byType(MarkdownBody));
    final codeblockDecoration =
        markdownBody.styleSheet?.codeblockDecoration as BoxDecoration?;
    expect(codeblockDecoration?.color, isNull);
    final codeContainer = tester.widget<Container>(
      find.byKey(const ValueKey('chat-code-block')),
    );
    final boxDecoration = codeContainer.decoration as BoxDecoration;
    expect(boxDecoration.borderRadius, BorderRadius.circular(18));
    expect(boxDecoration.color, isNot(Colors.white));
    expect(find.text('DART'), findsOneWidget);
    expect(find.byIcon(Icons.content_copy_rounded), findsOneWidget);
  });
}
