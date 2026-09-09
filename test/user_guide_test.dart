import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive/hive.dart';
import 'package:memora/config/routes.dart';
import 'package:memora/data/services/user_guide_store.dart';
import 'package:memora/features/guide/user_guide_screen.dart';
import 'package:memora/shared/providers/article_providers.dart';
import 'package:memora/shared/providers/filter_providers.dart';
import 'package:memora/shared/providers/settings_providers.dart';
import 'package:memora/shared/providers/user_guide_provider.dart';

void main() {
  setUp(() async {
    final directory = await Directory.systemTemp.createTemp('memora-guide-');
    Hive.init(directory.path);
  });
  tearDown(() => Hive.close());

  test(
    'new installation shows guide once; dismissal survives reopening',
    () async {
      await UserGuideStore.initialize(isNewInstall: true);
      expect(await UserGuideStore.isVisible(), isTrue);
      await UserGuideStore.dismiss();
      await Hive.close();
      await UserGuideStore.initialize(isNewInstall: true);
      expect(await UserGuideStore.isVisible(), isFalse);
    },
  );

  test(
    'existing installation does not receive guide even after clearing vault',
    () async {
      await UserGuideStore.initialize(isNewInstall: false);
      expect(await UserGuideStore.isVisible(), isFalse);
      await UserGuideStore.initialize(isNewInstall: true);
      expect(await UserGuideStore.isVisible(), isFalse);
    },
  );

  test(
    'guide is excluded from search, source, folder and tag-filter results',
    () async {
      final container = ProviderContainer(
        overrides: [
          userGuideVisibilityProvider.overrideWith((ref) async => true),
        ],
      );
      addTearDown(container.dispose);
      await container.read(userGuideVisibilityProvider.future);
      expect(container.read(showUserGuideProvider), isTrue);
      for (final provider in [
        searchQueryProvider,
        selectedSourceProvider,
        selectedFolderIdProvider,
        selectedFilterGroupProvider,
      ]) {
        container.read(provider.notifier).state = 'filter';
        expect(container.read(showUserGuideProvider), isFalse);
        container.read(provider.notifier).state = '';
        expect(container.read(showUserGuideProvider), isTrue);
      }
    },
  );

  testWidgets(
    'guide opens, can be dismissed, and remains readable from settings route',
    (tester) async {
      var visible = true;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: UserGuideCard()),
          ),
          GoRoute(
            path: AppRoutes.userGuide,
            builder: (_, _) => const UserGuideScreen(),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            userGuideVisibilityProvider.overrideWith((ref) async => visible),
            dismissUserGuideProvider.overrideWithValue(() async {
              visible = false;
            }),
            languageIndexProvider.overrideWithValue(1),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('user-guide-card')));
      await tester.pumpAndSettle();
      expect(find.textContaining('从第一条收藏开始'), findsOneWidget);
      expect(find.textContaining('登录，开始使用 AI'), findsOneWidget);
      expect(find.textContaining('托管'), findsNothing);
      await tester.tap(find.byIcon(Icons.delete_outline_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '删除'));
      await tester.pumpAndSettle();
      expect(visible, isFalse);
      expect(find.byType(UserGuideCard), findsOneWidget);
      router.push(AppRoutes.userGuide);
      await tester.pumpAndSettle();
      expect(find.textContaining('从第一条收藏开始'), findsOneWidget);
      expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
