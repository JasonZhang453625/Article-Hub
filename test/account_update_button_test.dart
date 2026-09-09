import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:memora/config/routes.dart';
import 'package:memora/data/models/app_update_manifest.dart';
import 'package:memora/data/services/app_update_platform.dart';
import 'package:memora/data/services/app_update_service.dart';
import 'package:memora/shared/providers/app_update_provider.dart';
import 'package:memora/shared/providers/auth_provider.dart';
import 'package:memora/shared/providers/settings_providers.dart';
import 'package:memora/shared/widgets/account_update_button.dart';

final _loggedIn = StateProvider<bool>((ref) => false);
final _email = StateProvider<String?>((ref) => null);

void main() {
  testWidgets('account route, auth changes, update priority and fixed width', (
    tester,
  ) async {
    final controller = _Controller();
    final container = ProviderContainer(
      overrides: [
        appUpdateControllerProvider.overrideWith((ref) => controller),
        isLoggedInProvider.overrideWith((ref) => ref.watch(_loggedIn)),
        currentEmailProvider.overrideWith((ref) => ref.watch(_email)),
        languageIndexProvider.overrideWithValue(1),
      ],
    );
    addTearDown(container.dispose);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: AccountUpdateButton()),
        ),
        GoRoute(
          path: AppRoutes.settingsAccount,
          builder: (_, _) => const Scaffold(body: Text('account destination')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    expect(find.byIcon(Icons.person_rounded), findsOneWidget);
    final size = tester.getSize(find.byType(AccountUpdateButton));
    await tester.tap(find.byKey(const ValueKey('account-button')));
    await tester.pumpAndSettle();
    expect(find.text('account destination'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    container.read(_loggedIn.notifier).state = true;
    container.read(_email.notifier).state = 'alice@example.com';
    await tester.pump();
    expect(find.text('A'), findsOneWidget);
    for (final phase in [
      AppUpdatePhase.checking,
      AppUpdatePhase.failed,
      AppUpdatePhase.upToDate,
    ]) {
      controller.setState(AppUpdateState(phase: phase));
      await tester.pump();
      expect(find.byKey(const ValueKey('account-button')), findsOneWidget);
    }
    final check = AppUpdateCheck(
      currentVersion: '2.2.1',
      currentVersionCode: 20201,
      manifest: AppUpdateManifest.fromJson({
        'version': '2.2.2',
        'versionCode': 20202,
        'size': 100,
        'sha256': 'a' * 64,
        'serverUrl': 'https://example.com/app.apk',
        'githubUrl': 'https://example.com/fallback.apk',
      }),
    );
    for (final phase in [
      AppUpdatePhase.available,
      AppUpdatePhase.downloading,
      AppUpdatePhase.awaitingInstallPermission,
      AppUpdatePhase.failed,
    ]) {
      controller.setState(AppUpdateState(phase: phase, check: check));
      await tester.pump();
      expect(find.byKey(const ValueKey('app-update-button')), findsOneWidget);
      expect(find.byKey(const ValueKey('account-button')), findsNothing);
      expect(tester.getSize(find.byType(AccountUpdateButton)), size);
    }
    controller.setState(const AppUpdateState(phase: AppUpdatePhase.upToDate));
    container.read(_loggedIn.notifier).state = false;
    container.read(_email.notifier).state = '';
    await tester.pump();
    expect(find.byIcon(Icons.person_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _Controller extends AppUpdateController {
  _Controller() : super(checker: _Checker(), platform: _Platform());
  void setState(AppUpdateState value) => state = value;
}

class _Checker implements AppUpdateChecker {
  @override
  Future<AppUpdateCheck> check() => throw UnimplementedError();
}

class _Platform implements AppUpdatePlatform {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
