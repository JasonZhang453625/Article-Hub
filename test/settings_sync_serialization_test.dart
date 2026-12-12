import 'package:flutter_test/flutter_test.dart';
import 'package:memora/data/models/settings.dart';

void main() {
  test(
    'settings JSON, sync JSON, and backup JSON emit only backend model selections',
    () {
      final settings = AppSettings(
        hostedAiModel: 'deepseek-v4-flash',
        hostedChatModel: 'deepseek-v4-pro',
        hostedVisionModel: 'sensenova-6.8-flash-lite',
      );

      for (final legacyKey in const [
        'aiBaseUrl',
        'aiApiKey',
        'aiModel',
        'chatAiBaseUrl',
        'chatAiApiKey',
        'chatAiModel',
        'imageAiBaseUrl',
        'imageAiApiKey',
        'imageAiModel',
        'aiProviderMode',
        'embeddingBaseUrl',
        'embeddingApiKey',
        'embeddingModel',
        'tavilyApiKey',
      ]) {
        expect(settings.toJson().containsKey(legacyKey), isFalse);
        expect(settings.toSyncJson().containsKey(legacyKey), isFalse);
        expect(settings.toBackupJson().containsKey(legacyKey), isFalse);
      }

      expect(settings.toSyncJson()['schemaVersion'], 2);
      expect(settings.toSyncJson()['hostedAiModel'], 'deepseek-v4-flash');
      expect(settings.toSyncJson()['hostedChatModel'], 'deepseek-v4-pro');
      expect(
        settings.toSyncJson()['hostedVisionModel'],
        'sensenova-6.8-flash-lite',
      );
    },
  );

  test('legacy BYOK settings JSON is ignored while hosted models migrate', () {
    final settings = AppSettings.fromJson({
      'fontSize': 16,
      'aiBaseUrl': 'https://legacy.example/v1',
      'aiApiKey': 'legacy-secret',
      'aiModel': 'legacy-model',
      'aiProviderMode': 0,
      'hostedAiModel': 'mimo-v2.5-pro',
      'hostedVisionModel': 'sensenova-6.7-flash-lite',
    });

    expect(settings.fontSize, 16.0);
    expect(settings.hostedAiModel, AppSettings.defaultHostedTextModel);
    expect(settings.hostedChatModel, AppSettings.defaultHostedTextModel);
    expect(settings.hostedVisionModel, AppSettings.defaultHostedVisionModel);
  });
}
