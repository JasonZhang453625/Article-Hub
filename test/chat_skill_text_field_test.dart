import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memora/data/services/hosted_agent_service.dart';
import 'package:memora/features/chat/chat_input_bar.dart';
import 'package:memora/shared/utils/locale_strings.dart';

const catalog = HostedAgentSkillCatalog(
  resourceRevision: 2,
  skills: [
    HostedAgentSkill(name: 'office', description: 'Read documents'),
    HostedAgentSkill(name: 'writing', description: 'Write documents'),
  ],
);

void main() {
  testWidgets('menu fits a narrow phone above an open keyboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: ChatInputBar(
              controller: controller,
              loading: false,
              s: LocaleStrings.of(1),
              loadSkills: () async => catalog,
              onSend: () {},
              onOpenTools: () {},
            ),
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), '@');
    await tester.pumpAndSettle();
    final menu = tester.getRect(
      find.byKey(const ValueKey('chat-skill-mention-menu')),
    );
    expect(menu.top, greaterThanOrEqualTo(0));
    expect(menu.right, lessThanOrEqualTo(360));
    expect(menu.bottom, lessThanOrEqualTo(420));
    expect(tester.takeException(), isNull);
  });
  Future<TextEditingController> mount(
    WidgetTester tester,
    Future<HostedAgentSkillCatalog> Function()? loader,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: ChatInputBar(
              controller: controller,
              loading: false,
              s: LocaleStrings.of(1),
              loadSkills: loader,
              onSend: () {},
              onOpenTools: () {},
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    return controller;
  }

  testWidgets('at menu filters and inserts without losing draft or focus', (
    tester,
  ) async {
    final controller = await mount(tester, () async => catalog);
    await tester.enterText(find.byType(TextField), '请 @of');
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('chat-skill-mention-office')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('chat-skill-mention-writing')),
      findsNothing,
    );
    expect(
      tester
          .getBottomLeft(find.byKey(const ValueKey('chat-skill-mention-menu')))
          .dy,
      lessThan(tester.getTopLeft(find.byType(TextField)).dy),
    );
    await tester.tap(find.byKey(const ValueKey('chat-skill-mention-office')));
    await tester.pumpAndSettle();
    expect(controller.text, '请 @office ');
    expect(find.byKey(const ValueKey('chat-skill-mention-menu')), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
      isTrue,
    );
  });

  testWidgets('keyboard selection, escape and email exclusion', (tester) async {
    final controller = await mount(tester, () async => catalog);
    await tester.enterText(find.byType(TextField), '@');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(controller.text, '@writing ');
    await tester.enterText(find.byType(TextField), '@o');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-skill-mention-menu')), findsNothing);
    await tester.enterText(find.byType(TextField), 'mail@office.com');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-skill-mention-menu')), findsNothing);
  });

  testWidgets('late catalog response does not reopen a deleted mention', (
    tester,
  ) async {
    final result = Completer<HostedAgentSkillCatalog>();
    await mount(tester, () => result.future);
    await tester.enterText(find.byType(TextField), '@');
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'plain question');
    result.complete(catalog);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-skill-mention-menu')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no menu when Hosted Skills are unavailable', (tester) async {
    await mount(tester, null);
    await tester.enterText(find.byType(TextField), '@');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-skill-mention-menu')), findsNothing);
  });
}
