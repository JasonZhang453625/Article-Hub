import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:memora/data/models/settings.dart';
import 'package:memora/data/services/auth_service.dart';
import 'package:memora/data/services/hosted_ai_capabilities.dart';
import 'package:memora/features/settings/api_config_screen.dart';
import 'package:memora/shared/widgets/animated_dropdown.dart';
import 'package:memora/shared/widgets/glass_controls.dart';
import 'package:memora/shared/providers/auth_provider.dart';
import 'package:memora/shared/providers/passage_providers.dart';
import 'package:memora/shared/providers/settings_providers.dart';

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
    await tester.pump(const Duration(milliseconds: 250));
    return container;
  }

  testWidgets(
    'signed-out hosted switch is off, disabled, and shows BYOK cards',
    (tester) async {
      await pumpScreen(
        tester,
        session: null,
        settings: AppSettings(aiProviderMode: 1),
      );

      final tile = tester.widget<GlassSwitchTile>(
        find.byKey(const ValueKey('hosted-ai-switch')),
      );
      expect(tile.value, isFalse);
      expect(tile.onChanged, isNull);
      expect(find.text('Sign in to use Memora AI.'), findsOneWidget);
      expect(find.text('AI Chat'), findsOneWidget);
      expect(find.text('AI Memory'), findsOneWidget);
      expect(find.text('Image Understanding'), findsOneWidget);
      expect(find.byKey(const ValueKey('hosted-chat-card')), findsNothing);
      expect(
        find.byKey(const ValueKey('embedding-config-card')),
        findsNothing,
      );
      expect(find.byType(FilledButton), findsNothing);
    },
  );

  testWidgets('signed-in user can enable hosted mode and see three selectors', (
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
    final fetchesBeforeToggle = capabilitiesFetches;

    var tile = tester.widget<GlassSwitchTile>(
      find.byKey(const ValueKey('hosted-ai-switch')),
    );
    expect(tile.value, isFalse);
    expect(tile.onChanged, isNotNull);

    await tester.tap(find.byKey(const ValueKey('hosted-ai-switch')));
    await tester.pump(const Duration(milliseconds: 250));

    expect(capabilitiesFetches, greaterThan(fetchesBeforeToggle));
    tile = tester.widget<GlassSwitchTile>(
      find.byKey(const ValueKey('hosted-ai-switch')),
    );
    expect(tile.value, isTrue);
    expect(container.read(settingsProvider).valueOrNull?.aiProviderMode, 1);
    expect(find.byKey(const ValueKey('hosted-chat-card')), findsOneWidget);
    expect(find.byKey(const ValueKey('hosted-summary-card')), findsOneWidget);
    expect(find.byKey(const ValueKey('hosted-vision-card')), findsOneWidget);
    expect(find.byType(AnimatedDropdownButton<String>), findsNWidgets(3));
    expect(find.byKey(const ValueKey('embedding-config-card')), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('BYOK text edits auto-save without a save button', (
    tester,
  ) async {
    final container = await pumpScreen(
      tester,
      session: null,
      settings: AppSettings(aiModel: 'old-model'),
    );

    final modelFields = find.widgetWithText(TextField, 'old-model');
    expect(modelFields, findsOneWidget);
    await tester.enterText(modelFields, 'deepseek-v4.1-flash');
    await tester.pump(const Duration(milliseconds: 450));

    expect(
      container.read(settingsProvider).valueOrNull?.aiModel,
      'deepseek-v4.1-flash',
    );
  });
}

class _UiSettingsNotifier extends SettingsNotifier {
  _UiSettingsNotifier(super.ref, AppSettings settings) {
    state = AsyncValue.data(settings);
  }

  @override
  Future<void> setAiProviderMode(
    int mode, {
    String? hostedModel,
    String? hostedChatModel,
    String? hostedVisionModel,
  }) async {
    final current = state.value!;
    state = AsyncValue.data(
      current.copyWith(
        aiProviderMode: mode == 1 ? 1 : 0,
        hostedAiModel: hostedModel,
        hostedChatModel: hostedChatModel,
        hostedVisionModel: hostedVisionModel,
      ),
    );
  }

  @override
  Future<void> setAiConfig({
    String? baseUrl,
    String? apiKey,
    String? model,
  }) async {
    final current = state.value!;
    state = AsyncValue.data(
      current.copyWith(aiBaseUrl: baseUrl, aiApiKey: apiKey, aiModel: model),
    );
  }

  @override
  Future<void> setChatAiConfig({
    String? baseUrl,
    String? apiKey,
    String? model,
  }) async {
    final current = state.value!;
    state = AsyncValue.data(
      current.copyWith(
        chatAiBaseUrl: baseUrl,
        chatAiApiKey: apiKey,
        chatAiModel: model,
      ),
    );
  }

  @override
  Future<void> setImageAiConfig({
    String? baseUrl,
    String? apiKey,
    String? model,
  }) async {
    final current = state.value!;
    state = AsyncValue.data(
      current.copyWith(
        imageAiBaseUrl: baseUrl,
        imageAiApiKey: apiKey,
        imageAiModel: model,
      ),
    );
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
