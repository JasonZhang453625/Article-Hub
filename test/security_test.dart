import 'package:flutter_test/flutter_test.dart';
import 'package:memora/data/models/passage.dart';
import 'package:memora/data/models/settings.dart';
import 'package:memora/data/models/source_platform.dart';
import 'package:memora/data/services/backup_data.dart';

/// Phase 2.4 security tests:
/// - Settings JSON and full backups never emit BYOK provider API keys.
/// - Importing older backups that still contain legacy API key fields must not
///   crash and must discard those keys on re-export.
/// - Vector data (from IndexRecord) must never enter the backup.
void main() {
  group('Security: settings serialization boundaries', () {
    test('AppSettings and BackupData never serialize legacy API keys', () {
      final backup = BackupData.create(
        articles: [
          Article(
            id: 'a1',
            url: 'https://example.com',
            title: 'Test',
            source: SourcePlatform.web,
          ),
        ],
        filterGroups: const [],
        folders: const [],
        settings: AppSettings(
          hostedAiModel: 'deepseek-v4-flash',
          hostedChatModel: 'deepseek-v4-pro',
          hostedVisionModel: 'sensenova-6.8-flash-lite',
        ),
      );

      final jsonString = backup.toJsonString();
      for (final legacyKey in const [
        '"aiApiKey"',
        '"chatAiApiKey"',
        '"imageAiApiKey"',
        '"embeddingApiKey"',
        '"tavilyApiKey"',
        '"aiProviderMode"',
      ]) {
        expect(jsonString.contains(legacyKey), isFalse);
      }
      expect(jsonString.contains('deepseek-v4-flash'), isTrue);
    });

    test('importing a legacy backup with API key fields discards secrets', () {
      const jsonStr = '''
      {
        "schemaVersion": 2,
        "exportedAt": "2026-06-16T00:00:00.000",
        "articles": [{"id": "a1", "url": "https://x.com", "title": "T", "source": 2}],
        "filterGroups": [],
        "settings": {
          "aiApiKey": "sk-imported-ai",
          "embeddingApiKey": "sk-imported-embedding",
          "tavilyApiKey": "tvly-imported",
          "fontSize": 16,
          "hostedChatModel": "deepseek-v4-flash"
        }
      }
      ''';
      final backup = BackupData.fromJsonString(jsonStr);
      expect(backup.settings, isNotNull);
      expect(backup.settings!.fontSize, 16.0);
      expect(backup.settings!.hostedChatModel, 'deepseek-v4-flash');

      final reExported = backup.toJsonString();
      expect(reExported.contains('sk-imported-ai'), isFalse);
      expect(reExported.contains('sk-imported-embedding'), isFalse);
      expect(reExported.contains('tvly-imported'), isFalse);
    });
  });

  group('Security: vector index data excluded from backup', () {
    test('Article.toJson() has no vector or embedding fields', () {
      final article = Article(
        id: 'v1',
        url: 'https://example.com',
        title: 'Test Vector Exclusion',
        source: SourcePlatform.web,
        summary: 'A summary for embedding.',
        tags: ['ai', 'test'],
        processingStatus: ProcessingStatus.completed,
      );
      final json = article.toJson();
      expect(json.containsKey('vector'), isFalse);
      expect(json.containsKey('embedding'), isFalse);
      expect(json.containsKey('indexRecord'), isFalse);
      expect(json.containsKey('fingerprint'), isFalse);
    });

    test('BackupData does not include any index/vector section', () {
      final backup = BackupData.create(
        articles: [
          Article(
            id: 'v2',
            url: 'https://example.com',
            title: 'Indexed Article',
            source: SourcePlatform.web,
            summary: 'This article has been indexed.',
          ),
        ],
        filterGroups: const [],
        folders: const [],
        settings: null,
      );
      final json = backup.toJson();
      expect(json.containsKey('vectorIndex'), isFalse);
      expect(json.containsKey('indexRecords'), isFalse);
      expect(json.containsKey('embeddings'), isFalse);

      final jsonString = backup.toJsonString();
      expect(jsonString.contains('vector'), isFalse);
      expect(jsonString.contains('embedding'), isFalse);
    });
  });
}
