import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:memora/data/models/settings.dart';
import 'package:memora/data/services/auth_service.dart';
import 'package:memora/data/services/hosted_ai_capabilities.dart';
import 'package:memora/shared/providers/auth_provider.dart';
import 'package:memora/shared/providers/passage_providers.dart';
import 'package:memora/shared/providers/settings_providers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('memora-ai-settings-');
    Hive.init(tempDir.path);
    if (!Hive.isAdapterRegistered(AppSettings.typeId)) {
      Hive.registerAdapter(AppSettingsAdapter());
    }
  });

  tearDown(() async {
    await Hive.close();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  test('hosted model fields persist through the Hive adapter', () async {
    final box = await Hive.openBox<AppSettings>('model-fields');
    final settings = AppSettings(
      hostedAiModel: 'deepseek-v4-flash',
      hostedChatModel: 'deepseek-v4-pro',
      hostedVisionModel: 'sensenova-6.8-flash-lite',
      cloudSyncEnabled: true,
    );

    await box.put('settings', settings);
    await box.close();

    final reopened = await Hive.openBox<AppSettings>('model-fields');
    final restored = reopened.get('settings')!;

    expect(restored.hostedAiModel, 'deepseek-v4-flash');
    expect(restored.hostedChatModel, 'deepseek-v4-pro');
    expect(restored.hostedVisionModel, 'sensenova-6.8-flash-lite');
    expect(restored.cloudSyncEnabled, isTrue);
  });

  test('first load removes legacy BYOK fields from the Hive file', () async {
    Hive.registerAdapter(_LegacyByokSettingsAdapter(), override: true);
    try {
      final legacyBox = await Hive.openBox<dynamic>('app_settings');
      await legacyBox.put('settings', _LegacyByokSettingsRecord());
      await legacyBox.close();
    } finally {
      Hive.registerAdapter(AppSettingsAdapter(), override: true);
    }

    final reopened = await Hive.openBox<AppSettings>('app_settings');
    final file = File(reopened.path!);
    expect(
      String.fromCharCodes(await file.readAsBytes()),
      contains('sk-legacy-secret'),
    );
    final container = ProviderContainer(
      overrides: [hiveInitProvider.overrideWith((ref) async {})],
    );
    addTearDown(container.dispose);
    await _waitFor(() => container.read(settingsProvider).valueOrNull != null);
    await reopened.close();
    expect(
      String.fromCharCodes(await file.readAsBytes()),
      isNot(contains('secret')),
    );
    final migrated = await Hive.openBox<AppSettings>('app_settings');
    final restored = migrated.get('settings')!;
    expect(restored.hasLegacyProviderFields, isFalse);
    expect(restored.firstLaunchMs, 123456789);
    expect(restored.fontSize, 17.5);
    expect(restored.hostedAiModel, 'deepseek-v4-flash');
    expect(restored.hostedChatModel, 'deepseek-v4-pro');
    expect(restored.hostedVisionModel, 'sensenova-6.8-flash-lite');
    expect(restored.cloudSyncEnabled, isTrue);
  });

  test(
    'expired MiMo text selections migrate through the Hive adapter',
    () async {
      final box = await Hive.openBox<AppSettings>('legacy-mimo-model-fields');
      await box.put(
        'settings',
        AppSettings(
          hostedAiModel: 'mimo-v2.5-pro',
          hostedChatModel: 'mimo-v2.5',
        ),
      );
      await box.close();

      final reopened = await Hive.openBox<AppSettings>(
        'legacy-mimo-model-fields',
      );
      final restored = reopened.get('settings')!;
      expect(restored.hostedAiModel, AppSettings.defaultHostedTextModel);
      expect(restored.hostedChatModel, AppSettings.defaultHostedTextModel);
    },
  );

  test(
    'legacy SenseNova 6.7 selection migrates to 6.8 through the Hive adapter',
    () async {
      final box = await Hive.openBox<AppSettings>('legacy-sensenova-vision');
      await box.put(
        'settings',
        AppSettings(hostedVisionModel: 'sensenova-6.7-flash-lite'),
      );
      await box.close();

      final reopened = await Hive.openBox<AppSettings>(
        'legacy-sensenova-vision',
      );
      expect(
        reopened.get('settings')!.hostedVisionModel,
        AppSettings.defaultHostedVisionModel,
      );
    },
  );

  test(
    'signed-in state enables backend AI and preserves selected models across sign-out',
    () async {
      final box = await Hive.openBox<AppSettings>('app_settings');
      await box.put(
        'settings',
        AppSettings(
          hostedAiModel: 'deepseek-v4-flash',
          hostedChatModel: 'deepseek-v4-pro',
          hostedVisionModel: 'mimo-v2.5',
        ),
      );
      final auth = _ControllableAuthController(const AsyncValue.loading());
      final container = ProviderContainer(
        overrides: [
          hiveInitProvider.overrideWith((ref) async {}),
          authControllerProvider.overrideWith((ref) => auth),
        ],
      );
      addTearDown(container.dispose);

      await _waitFor(
        () => container.read(settingsProvider).valueOrNull != null,
      );
      expect(container.read(hostedAiEnabledProvider), isFalse);
      expect(container.read(aiConfiguredProvider), isFalse);

      auth.setSession(_session());
      await Future<void>.delayed(Duration.zero);
      expect(container.read(hostedAiEnabledProvider), isTrue);
      expect(container.read(aiConfiguredProvider), isTrue);

      auth.setSession(null);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(hostedAiEnabledProvider), isFalse);
      expect(container.read(aiConfiguredProvider), isFalse);
      expect(
        container.read(settingsProvider).value!.hostedAiModel,
        'deepseek-v4-flash',
      );
      expect(
        container.read(settingsProvider).value!.hostedChatModel,
        'deepseek-v4-pro',
      );
      expect(
        container.read(settingsProvider).value!.hostedVisionModel,
        'mimo-v2.5',
      );
    },
  );

  test(
    'server-advertised deepseek model persists through hosted setters',
    () async {
      HostedAiCapabilitiesCache.instance.store(
        const HostedAiCapabilities(
          chatModels: [
            'mimo-v2.5',
            'mimo-v2.5-pro',
            'deepseek-v4-flash',
            'deepseek-v4-pro',
          ],
          summaryModels: [
            'mimo-v2.5',
            'mimo-v2.5-pro',
            'deepseek-v4-flash',
            'deepseek-v4-pro',
          ],
          visionModels: ['sensenova-6.8-flash-lite', 'mimo-v2.5'],
        ),
      );
      addTearDown(HostedAiCapabilitiesCache.instance.clear);

      final box = await Hive.openBox<AppSettings>('app_settings');
      await box.put('settings', AppSettings());
      final auth = _ControllableAuthController(AsyncValue.data(_session()));
      final container = ProviderContainer(
        overrides: [
          hiveInitProvider.overrideWith((ref) async {}),
          authControllerProvider.overrideWith((ref) => auth),
        ],
      );
      addTearDown(container.dispose);

      await _waitFor(
        () => container.read(settingsProvider).valueOrNull != null,
      );

      await container
          .read(settingsProvider.notifier)
          .setHostedAiModels(
            chatModel: 'deepseek-v4-flash',
            summaryModel: 'deepseek-v4-flash',
          );
      expect(
        container.read(settingsProvider).value!.hostedChatModel,
        'deepseek-v4-flash',
      );
      expect(
        container.read(settingsProvider).value!.hostedAiModel,
        'deepseek-v4-flash',
      );

      await container
          .read(settingsProvider.notifier)
          .setHostedAiModels(summaryModel: 'deepseek-v4-pro');
      expect(
        container.read(settingsProvider).value!.hostedAiModel,
        'deepseek-v4-pro',
      );
      expect(box.get('settings')!.hostedAiModel, 'deepseek-v4-pro');

      await container
          .read(settingsProvider.notifier)
          .setHostedAiModels(visionModel: 'sensenova-6.7-flash-lite');
      expect(
        container.read(settingsProvider).value!.hostedVisionModel,
        AppSettings.defaultHostedVisionModel,
      );
      expect(
        box.get('settings')!.hostedVisionModel,
        AppSettings.defaultHostedVisionModel,
      );
    },
  );
}

Future<void> _waitFor(bool Function() condition) async {
  for (var i = 0; i < 100; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  fail('Timed out waiting for provider state');
}

class _NeverAuthService extends AuthService {
  final Completer<AuthSession?> _session = Completer<AuthSession?>();

  @override
  Future<AuthSession?> loadSession() => _session.future;
}

class _ControllableAuthController extends AuthController {
  _ControllableAuthController(AsyncValue<AuthSession?> initial)
    : super(_NeverAuthService()) {
    state = initial;
  }

  void setSession(AuthSession? session) {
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

class _LegacyByokSettingsRecord {}

class _LegacyByokSettingsAdapter
    extends TypeAdapter<_LegacyByokSettingsRecord> {
  @override
  final int typeId = AppSettings.typeId;

  @override
  _LegacyByokSettingsRecord read(BinaryReader reader) =>
      _LegacyByokSettingsRecord();

  @override
  void write(BinaryWriter writer, _LegacyByokSettingsRecord obj) {
    writer
      ..writeByte(15)
      ..writeByte(19)
      ..write(123456789)
      ..writeByte(0)
      ..write(17.5)
      ..writeByte(6)
      ..write('https://legacy.example/v1')
      ..writeByte(7)
      ..write('sk-legacy-secret')
      ..writeByte(8)
      ..write('gpt-4o-mini')
      ..writeByte(11)
      ..write('sk-embed-secret')
      ..writeByte(22)
      ..write('tvly-secret')
      ..writeByte(23)
      ..write(0)
      ..writeByte(24)
      ..write('deepseek-v4-flash')
      ..writeByte(26)
      ..write('sk-chat-secret')
      ..writeByte(29)
      ..write('sk-image-secret')
      ..writeByte(30)
      ..write('mimo-v2.5')
      ..writeByte(31)
      ..write('deepseek-v4-pro')
      ..writeByte(32)
      ..write('sensenova-6.7-flash-lite')
      ..writeByte(33)
      ..write(true);
  }
}
