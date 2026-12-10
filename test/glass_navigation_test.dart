import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:memora/data/models/passage.dart';
import 'package:memora/data/models/source_platform.dart';
import 'package:memora/features/shell/app_shell.dart';
import 'package:memora/features/shell/glass_bottom_navigation.dart';
import 'package:memora/shared/providers/connectivity_provider.dart';
import 'package:memora/shared/providers/home_navigation_provider.dart';
import 'package:memora/shared/providers/passage_providers.dart';
import 'package:memora/shared/providers/settings_providers.dart';

void main() {
  testWidgets('shell preserves tabs, inbox count, and knowledge double tap', (
    tester,
  ) async {
    final (router, container) = await _pumpShell(tester);
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    expect(find.byType(Badge), findsWidgets);
    expect(find.text('1'), findsWidgets);

    final nav = find.byType(NavigationBar);
    final knowledge = find.descendant(of: nav, matching: find.text('Memory'));
    await tester.tap(knowledge);
    await tester.pump(const Duration(milliseconds: 120));
    await tester.tap(knowledge);
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/knowledge');
    expect(container.read(homeScrollToTopRequestProvider), 1);

    await tester.tap(find.descendant(of: nav, matching: find.text('Progress')));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/inbox');
  });

  testWidgets('hides the inbox and restores navigation after keyboard closes', (
    tester,
  ) async {
    final (router, _) = await _pumpShell(tester, hideInbox: true);
    expect(find.byType(NavigationDestination), findsNWidgets(3));
    expect(find.byType(Badge), findsNothing);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/settings');

    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(find.byType(GlassBottomNavigation), findsNothing);
    expect(find.byKey(const ValueKey('/settings')), findsOneWidget);

    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      2,
    );
  });

  testWidgets(
    'selection has no animation with reduced motion and labels fit at large size',
    (tester) async {
      await _pumpShell(tester, reducedMotion: true, textScale: 2);
      final selection = find.byKey(GlassBottomNavigation.selectionKey);
      final before = tester.widget<AnimatedPositionedDirectional>(selection);
      expect(before.duration, Duration.zero);
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Progress'),
        ),
      );
      await tester.pumpAndSettle();
      final after = tester.widget<AnimatedPositionedDirectional>(selection);
      expect(after.start, greaterThan(before.start!));
      expect(tester.takeException(), isNull);
    },
  );
}

Future<(GoRouter, ProviderContainer)> _pumpShell(
  WidgetTester tester, {
  bool hideInbox = false,
  bool reducedMotion = false,
  double textScale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(360, 780);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = GoRouter(
    initialLocation: '/chat',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => AppShell(navigationShell: shell),
        branches: [
          for (final path in ['/chat', '/knowledge', '/inbox', '/settings'])
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: path,
                  builder: (_, _) => SizedBox.expand(key: ValueKey(path)),
                ),
              ],
            ),
        ],
      ),
    ],
  );
  final container = ProviderContainer(
    overrides: [
      hiveInitProvider.overrideWith((ref) => Completer<void>().future),
      languageIndexProvider.overrideWith((ref) => 2),
      hideInboxTabProvider.overrideWith((ref) => hideInbox),
      connectivityProvider.overrideWith((ref) => Stream.value(true)),
      pendingArticlesProvider.overrideWith(
        (ref) => AsyncData([
          Article(
            id: 'pending',
            url: 'https://example.com',
            title: 'Pending article',
            source: SourcePlatform.web,
            processingStatus: ProcessingStatus.pending,
          ),
        ]),
      ),
    ],
  );
  addTearDown(container.dispose);
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: reducedMotion,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (router, container);
}
