// Uses synthetic data, a fresh temporary Hive directory and offline providers.
import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:memora/data/models/folder.dart';
import 'package:memora/data/models/memory_document.dart';
import 'package:memora/data/models/passage.dart';
import 'package:memora/data/models/settings.dart';
import 'package:memora/data/models/source_platform.dart';
import 'package:memora/data/repositories/passage_repository.dart';
import 'package:memora/data/services/attachment_store.dart';
import 'package:memora/data/services/backup_data.dart';
import 'package:memora/data/services/embedding_service.dart';
import 'package:memora/data/services/hosted_ai_service.dart';
import 'package:memora/data/services/hosted_task_run_service.dart';
import 'package:memora/data/services/http_client.dart';
import 'package:memora/data/services/index_service.dart';
import 'package:memora/data/services/metadata_service.dart';
import 'package:memora/data/services/processing_pipeline.dart';
import 'package:memora/data/services/processing_queue.dart';
import 'package:memora/data/services/retrieval_service.dart';
import 'package:memora/data/services/sync_outbox_service.dart';
import 'package:memora/shared/providers/passage_providers.dart';
import 'package:memora/shared/providers/settings_providers.dart';
import 'package:memora/shared/providers/sync_providers.dart';
import 'package:memora/shared/utils/url_helpers.dart';

class _PausedHostedTaskGateway implements HostedTaskGateway {
  final start = Completer<void>();
  int classificationCalls = 0;
  final finish = Completer<void>();

  @override
  Future<HostedTaskRunResult> run({
    required HostedTaskProfile profile,
    required String idempotencyKey,
    required Map<String, dynamic> input,
    HostedTaskOperationContext? operation,
  }) async {
    switch (profile) {
      case HostedTaskProfile.summaryChunk:
        if (!start.isCompleted) start.complete();
        await finish.future;
        return HostedTaskRunResult(
          runId: 'run-chunk',
          profile: profile,
          profileVersion: 1,
          resultSchemaVersion: 1,
          result: const {'summaryMarkdown': 'Chunk summary'},
        );
      case HostedTaskProfile.summaryFinal:
        return HostedTaskRunResult(
          runId: 'run-final',
          profile: profile,
          profileVersion: 1,
          resultSchemaVersion: 1,
          result: const {
            'title': 'Generated',
            'overview': 'Sample result',
            'keyPoints': [
              {'topic': 'Key', 'content': 'Point'},
            ],
            'conclusion': 'End',
          },
        );
      case HostedTaskProfile.memoryTags:
        return HostedTaskRunResult(
          runId: 'run-tags',
          profile: profile,
          profileVersion: 1,
          resultSchemaVersion: 1,
          result: const {
            'tags': ['generated'],
          },
        );
      case HostedTaskProfile.memoryFolder:
        classificationCalls++;
        return HostedTaskRunResult(
          runId: 'run-folder',
          profile: profile,
          profileVersion: 1,
          resultSchemaVersion: 1,
          result: const {'folderId': 'automatic'},
        );
      case HostedTaskProfile.retrievalRewrite:
        return HostedTaskRunResult(
          runId: 'run-rewrite',
          profile: profile,
          profileVersion: 1,
          resultSchemaVersion: 1,
          result: const {'query': 'sample'},
        );
    }
  }
}

class _FixedEmbedding extends EmbeddingService {
  _FixedEmbedding() : super(baseUrl: '', apiKey: '', model: 'fixture');
  @override
  bool get isConfigured => true;
  @override
  Future<EmbeddingResult?> embed(String text) async =>
      EmbeddingResult(vector: const [1, 0], model: model);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late ProviderContainer c;
  late HiveArticleRepository repo;
  late ArticlesNotifier articles;
  late SyncOutboxService outbox;
  late _PausedHostedTaskGateway ai;
  late HostedAiService hostedAi;
  late ProcessingPipeline pipeline;
  const channel = MethodChannel('plugins.flutter.io/path_provider');

  Article sample(String id) => Article(
    id: id,
    url: 'https://example.org/$id',
    title: 'Sample',
    source: SourcePlatform.web,
    processingStatus: ProcessingStatus.pending,
  );
  Future<List<SyncOutboxRecord>> mutations(String id) => outbox.forEntity(
    accountId: 'offline',
    collection: SyncCollections.articles,
    itemId: id,
  );
  setUpAll(() {
    Hive.registerAdapter(ArticleAdapter());
    Hive.registerAdapter(SourcePlatformAdapter());
    Hive.registerAdapter(FolderAdapter());
  });
  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('memora-lifecycle-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => tmp.path);
    Hive.init(tmp.path);
    repo = HiveArticleRepository();
    await repo.init();
    c = ProviderContainer(
      overrides: [
        hiveInitProvider.overrideWith((ref) async {}),
        articleRepositoryProvider.overrideWith((ref) async => repo),
        memorySortNewestFirstProvider.overrideWithValue(true),
      ],
    );
    articles = c.read(articlesProvider.notifier);
    await c.read(articleRepositoryProvider.future);
    await Future<void>.delayed(Duration.zero);
    outbox = c.read(syncOutboxProvider);
    ai = _PausedHostedTaskGateway();
    hostedAi = HostedAiService(
      getSession: () => null,
      refreshSession: () async => null,
      model: AppSettings.defaultHostedTextModel,
      purpose: HostedAiPurpose.summary,
      taskGateway: ai,
    );
    pipeline = ProcessingPipeline(
      articles: articles,
      getSettings: () => AppSettings(),
      getFolders: () => [Folder(id: 'automatic', name: 'Auto')],
      aiGateway: hostedAi,
      metadata: MetadataService(
        http: AppHttpClient(
          client: MockClient((_) async => http.Response('offline', 404)),
        ),
      ),
    );
  });
  tearDown(() async {
    pipeline.dispose();
    c.dispose();
    await Hive.close();
    await tmp.delete(recursive: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });
  test('deletion during AI processing remains durable after refresh', () async {
    final a = sample('race-delete');
    await articles.add(a);
    final processing = pipeline.processFile(a, 'sample body');
    await ai.start.future;
    await articles.delete(a.id);
    expect(repo.getById(a.id), isNull);
    expect((await mutations(a.id)).single.operation, SyncOperation.delete);
    ai.finish.complete();
    await processing;
    expect(ai.classificationCalls, 0);
    expect(c.read(articlesProvider).requireValue, isEmpty);
    expect(repo.getById(a.id), isNull);
    expect((await mutations(a.id)).single.operation, SyncOperation.delete);
    articles.refresh();
    await Future<void>.delayed(Duration.zero);
    expect(c.read(articlesProvider).requireValue, isEmpty);
  });
  test('manual edits survive delayed AI results', () async {
    final a = sample('race-edit').copyWith(notes: 'first', tags: ['remove-me']);
    await articles.add(a);
    final processing = pipeline.processFile(a, 'sample body');
    await ai.start.future;
    await articles.update(
      repo
          .getById(a.id)!
          .copyWith(
            title: 'My title',
            notes: 'second',
            tags: ['my-tag'],
            isFavorite: true,
            folderId: 'my-folder',
          ),
    );
    expect(repo.getById(a.id)?.notes, 'second');
    ai.finish.complete();
    await processing;
    final stored = repo.getById(a.id)!;
    expect(stored.title, 'My title');
    expect(stored.tags, ['my-tag', 'generated']);
    expect(
      [stored.notes, stored.isFavorite, stored.folderId],
      ['second', true, 'my-folder'],
    );
  });
  test('regeneration preserves old memory in Hive and outbox on 404', () async {
    final a = sample('gone').copyWith(
      memory: MemoryDocument.ai(
        overview: 'only copy',
        keyPoints: const [],
        conclusion: 'End',
      ),
      processingStatus: ProcessingStatus.completed,
    );
    await articles.add(a);
    var ready = false;
    final q = ProcessingQueue(
      getArticles: () => c.read(articlesProvider).requireValue,
      save: articles.saveQueueState,
      process: pipeline.resume,
      canProcess: (_) => ready,
      prepareRetry: pipeline.prepareRetry,
    );
    await q.enqueue(a.copyWith(regenerateMemory: true));
    await q.whenIdle;
    expect(repo.getById(a.id)!.hasMemory, isTrue);
    await Hive.box<Article>(HiveArticleRepository.boxName).close();
    await repo.init();
    final restored = repo.getById(a.id)!;
    expect(restored.hasPublishedMemory, isTrue);
    expect(Article.fromJson(restored.toJson()).regenerateMemory, isTrue);
    articles.refresh();
    await Future<void>.delayed(Duration.zero);
    expect((await mutations(a.id)).single.payload!['memory'], isNotNull);
    ready = true;
    q.resume();
    await q.whenIdle;
    final failed = repo.getById(a.id)!;
    expect(failed.processingStatus, ProcessingStatus.failed);
    expect(failed.processingError, startsWith('metadata:'));
    expect(failed.memory?.overview, 'only copy');
    expect(failed.hasPublishedMemory, isTrue);
    expect(c.read(knowledgeBaseArticlesProvider).requireValue.single.id, a.id);
    expect(c.read(pendingArticlesProvider).requireValue.single.id, a.id);
  });
  for (final ext in ['txt', 'md']) {
    test('$ext resumes from app-owned copy with original text', () async {
      final file = await File(
        '${tmp.path}/source.$ext',
      ).writeAsString('# demo\nThis is a real local text file');
      final path = await AttachmentStore().saveForArticle(
        articleId: ext,
        sourcePath: file.path,
      );
      final a = sample(ext).copyWith(
        source: SourcePlatform.local,
        url: file.uri.toString(),
        isFullText: true,
        localFilePath: path,
        localMimeType: ext == 'md' ? 'text/markdown' : 'text/plain',
      );
      await articles.add(a);
      expect(await AttachmentStore().resolve(path), isNotNull);
      final result = await pipeline.resume(a);
      expect(result?.processingStatus, ProcessingStatus.completed);
      expect(result?.memory?.body, await file.readAsString());
      expect(result?.memory?.format, ext == 'md' ? 'markdown' : 'plain');
    });
  }
  test('batch import queues unique links in the selected mode', () async {
    final urls = parseUrlList('https://example.org/a https://example.org/b');
    expect(await articles.addMany([...urls, urls.first], fullText: true), 2);
    expect(
      repo.getAll().every(
        (a) => a.isFullText && a.processingStatus == ProcessingStatus.pending,
      ),
      isTrue,
    );
    var runs = 0;
    final q = ProcessingQueue(
      getArticles: () => c.read(articlesProvider).requireValue,
      save: articles.saveQueueState,
      canProcess: (_) => true,
      prepareRetry: pipeline.prepareRetry,
      process: (a) async {
        runs++;
        return pipeline.resume(a);
      },
    );
    q.resume();
    await q.whenIdle;
    expect(runs, 2);
    expect(await articles.addMany(urls), 0);
    expect(repo.getAll().length, 2);
  });
  test('hosted pipeline merges tags and keeps an explicitly chosen folder', () async {
    final a = sample(
      'ownership',
    ).copyWith(tags: ['my-tag'], folderId: 'manual');
    await articles.add(a);
    final p = ProcessingPipeline(
      articles: articles,
      getSettings: () => AppSettings(),
      getFolders: () => [
        Folder(id: 'manual', name: 'Personal'),
        Folder(id: 'automatic', name: 'Auto'),
      ],
      aiGateway: hostedAi,
    );
    ai.finish.complete();
    await p.processFile(a, 'body');
    final stored = repo.getById(a.id)!;
    expect(stored.tags, ['my-tag', 'generated']);
    expect(stored.folderId, 'manual');
    expect(stored.suggestedFolderId, 'automatic');
    p.dispose();
  });
  test('clearing a folder also clears the pending outbox payload', () async {
    final folders = c.read(foldersProvider.notifier);
    await folders.add(Folder(id: 'f', name: 'Inbox'));
    final a = sample('filed').copyWith(folderId: 'f');
    await articles.add(a);
    expect(
      (await mutations(a.id)).single.payload!['userState']['folderId'],
      'f',
    );
    await folders.delete('f');
    expect(repo.getById(a.id)!.folderId, isNull);
    expect(c.read(articlesProvider).requireValue.single.folderId, isNull);
    expect(
      (await mutations(a.id)).single.payload!['userState']['folderId'],
      isNull,
    );
    expect(
      (await outbox.pending(accountId: 'offline')).any(
        (x) =>
            x.collection == SyncCollections.folders &&
            x.operation == SyncOperation.delete,
      ),
      true,
    );
  });
  test('pending full text survives JSON backup and outbox', () async {
    final a = sample('fulltext').copyWith(isFullText: true);
    await articles.add(a);
    final backup = BackupData.create(
      articles: [a],
      filterGroups: [],
      folders: [],
      settings: null,
    );
    expect(
      BackupData.fromJsonString(
        backup.toJsonString(),
      ).articles.single.isFullText,
      true,
    );
    expect(
      Article.fromJson((await mutations(a.id)).single.payload!).isFullText,
      true,
    );
    final done = a.copyWith(memory: MemoryDocument.fullText(body: 'body'));
    expect(Article.fromJson(done.toJson()).isFullText, true);
  });
  test(
    'local search includes memory text, tool search excludes private notes',
    () async {
      final a = sample('recall').copyWith(
        notes: '答辩第二页',
        processingStatus: ProcessingStatus.completed,
        isFullText: true,
        memory: MemoryDocument.fullText(body: '样本筛选会改变信用利差的估计结果。'),
      );
      await articles.add(a);
      int listHits(String q) {
        c.read(searchQueryProvider.notifier).state = q;
        return c.read(knowledgeBaseArticlesProvider).requireValue.length;
      }

      final service = RetrievalService(
        embedding: EmbeddingService(baseUrl: '', apiKey: '', model: ''),
        index: IndexService(),
      );
      Future<int> localHits(String q) async =>
          (await service.retrieveLocalOnly(q, [a])).articles.length;
      expect([listHits('信用利差'), listHits('答辩第二页')], [1, 1]);
      expect(
        [
          await localHits('信用利差'),
          await localHits('答辩第二页'),
          await localHits('信用利差受什么影响？'),
        ],
        [1, 0, 1],
      );
      expect(
        (await service.retrieve('信用利差受什么影响？', [a])).articles,
        hasLength(1),
      );
    },
  );
  test('replacing a record via import excludes stale vectors', () async {
    final old = sample('same').copyWith(
      memory: MemoryDocument.fullText(body: 'planets'),
      processingStatus: ProcessingStatus.completed,
    );
    await articles.add(old);
    final index = IndexService();
    await index.put(
      IndexRecord(
        articleId: old.id,
        model: 'fixture',
        vector: [1, 0],
        fingerprint: contentFingerprint(old.title, old.retrievalText, old.tags),
      ),
    );
    final replacement = old.copyWith(
      memory: MemoryDocument.fullText(body: 'bread'),
    );
    final service = RetrievalService(
      embedding: _FixedEmbedding(),
      index: index,
    );
    final before = await service.retrieve('space', repo.getAll());
    expect(before.articles.single.id, old.id);
    await articles.importAll([replacement]);
    final result = await service.retrieve('planets', repo.getAll());
    expect(result.method, RetrievalMethod.none);
    expect(result.articles, isEmpty);
  });

  test(
    'successful regeneration swaps memory only on completion and resets feedback',
    () async {
      final a = sample('regen').copyWith(
        memory: MemoryDocument.legacyMarkdown(body: 'Old text'),
        regenerateMemory: true,
        summaryFeedback: 1,
      );
      await articles.add(a);
      final task = pipeline.processFile(a, 'New body');
      await ai.start.future;
      expect(repo.getById(a.id)!.retrievalText, contains('Old text'));
      ai.finish.complete();
      await task;
      final saved = repo.getById(a.id)!;
      expect(saved.memory?.overview, 'Sample result');
      expect(saved.summaryFeedback, isNull);
      expect(saved.regenerateMemory, isFalse);
      await articles.updateDetails(a, a.copyWith(notes: 'late edit'));
      expect(repo.getById(a.id)!.memory?.overview, 'Sample result');
      expect(repo.getById(a.id)!.notes, 'late edit');
    },
  );
  test(
    'empty local attachment marks failure once and queue advances',
    () async {
      final a = sample('empty').copyWith(
        localFilePath: await AttachmentStore().saveBytesForArticle(
          articleId: 'empty',
          fileName: 'empty.txt',
          bytes: [32],
        ),
        localMimeType: 'text/plain',
        isFullText: true,
      );
      await articles.add(a);
      var calls = 0;
      final queue = ProcessingQueue(
        getArticles: repo.getAll,
        save: articles.saveQueueState,
        prepareRetry: pipeline.prepareRetry,
        canProcess: (_) => calls < 3,
        process: (item) {
          calls++;
          return pipeline.resume(item);
        },
      );
      queue.resume();
      await queue.whenIdle;
      expect(calls, 1);
      expect(repo.getById(a.id)?.processingStatus, ProcessingStatus.failed);
    },
  );
}
