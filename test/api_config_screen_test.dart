import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:memora/data/models/settings.dart';
import 'package:memora/data/services/auth_service.dart';
import 'package:memora/data/services/hosted_ai_capabilities.dart';
import 'package:memora/features/settings/api_config_screen.dart';
import 'package:memora/shared/providers/auth_provider.dart';
import 'package:memora/shared/providers/passage_providers.dart';
import 'package:memora/shared/providers/settings_providers.dart';
import 'package:memora/shared/widgets/animated_dropdown.dart';
import 'package:memora/shared/widgets/glass_controls.dart';

void main() {
  Future<ProviderContainer> pumpScreen(
    WidgetTester tester, {
    required AuthSession? session,
    required AppSettings settings,
    VoidCallback? onCapabilitiesFetch,
  }) async {
    final auth = _TestAuthController(session);
    late final ProviderContainer container;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hiveInitProvider.overrideWith((ref) => Completer<void>().future),
          authControllerProvider.overrideWith((ref) => auth),
          hostedAiCapabilitiesProvider.overrideWith((ref) async {
            onCapabilitiesFetch?.call();
            return const HostedAiCapabilities(
              chatModels: ['deepseek-v4.1-flash', 'mimo-v2.6-flash'],
              summaryModels: ['deepseek-v4.1-flash', 'mimo-v2.6-flash'],
              visionModels: ['mimo-v2.6-flash'],
            );
          }),
          languageIndexProvider.overrideWith((ref) => 2),
          settingsProvider.overrideWith((ref) {
            return _UiSettingsNotifier(ref, settings);
          }),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) {
              container = ProviderScope.containerOf(context);
              return const ApiConfigScreen();
            },
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump();
    return container;
  }

  testWidgets(
    'shows only backend model selectors with no mode toggle or BYOK inputs',
    (tester) async {
      await pumpScreen(tester, session: null, settings: AppSettings());

      expect(find.text('AI Models'), findsOneWidget);
      expect(find.byKey(const ValueKey('hosted-ai-switch')), findsNothing);
      expect(find.byType(GlassSwitchTile), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(FilledButton), findsNothing);
      expect(find.byKey(const ValueKey('hosted-chat-card')), findsOneWidget);
      expect(find.byKey(const ValueKey('hosted-summary-card')), findsOneWidget);
      expect(find.byKey(const ValueKey('hosted-vision-card')), findsOneWidget);
      expect(find.byType(AnimatedDropdownButton<String>), findsNWidgets(3));
    },
  );

  testWidgets('signed-in user refreshes backend capabilities and selects models', (
    tester,
  ) async {
    var capabilitiesFetches = 0;
    final container = await pumpScreen(
      tester,
      session: _session(),
      settings: AppSettings(),
      onCapabilitiesFetch: () => capabilitiesFetches++,
    );

    expect(capabilitiesFetches, greaterThanOrEqualTo(1));
    expect(find.byKey(const ValueKey('hosted-chat-card')), findsOneWidget);
    expect(find.byKey(const ValueKey('hosted-summary-card')), findsOneWidget);
    expect(find.byKey(const ValueKey('hosted-vision-card')), findsOneWidget);
    expect(find.text('deepseek-v4.1-flash'), findsNWidgets(2));
    expect(find.text('mimo-v2.6-flash'), findsOneWidget);

    await container
        .read(settingsProvider.notifier)
        .setHostedAiModels(chatModel: 'mimo-v2.6-flash');
    await tester.pump(const Duration(milliseconds: 100));

    expect(
      container.read(settingsProvider).valueOrNull?.hostedChatModel,
      'mimo-v2.6-flash',
    );
  });
}

class _UiSettingsNotifier extends SettingsNotifier {
  _UiSettingsNotifier(super.ref, AppSettings settings) {
    state = AsyncValue.data(settings);
  }

  @override
  Future<void> setHostedAiModels({
    String? summaryModel,
    String? chatModel,
    String? visionModel,
  }) async {
    final current = state.value!;
    state = AsyncValue.data(
      current.copyWith(
        hostedAiModel: summaryModel,
        hostedChatModel: chatModel,
        hostedVisionModel: visionModel,
      ),
    );
  }
}

class _NeverAuthService extends AuthService {
  final Completer<AuthSession?> _session = Completer<AuthSession?>();

  @override
  Future<AuthSession?> loadSession() => _session.future;
}

class _TestAuthController extends AuthController {
  _TestAuthController(AuthSession? session) : super(_NeverAuthService()) {
    state = AsyncValue.data(session);
  }
}

AuthSession _session() {
  return const AuthSession(
    accessToken: 'test-access-token',
    refreshToken: 'test-refresh-token',
    refreshTokenExpiresAt: null,
    user: AuthUser(
      id: 'user-1',
      email: 'user@example.com',
      displayName: null,
      status: 'active',
      plan: 'free',
      storageUsedBytes: '0',
    ),
    device: AuthDevice(
      id: 'device-1',
      userId: 'user-1',
      deviceName: 'Test device',
      platform: 'test',
      appVersion: '1.0.0',
    ),
  );
}
