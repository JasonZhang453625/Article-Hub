import '../../data/services/user_guide_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../data/models/chat_message_record.dart';
import '../../data/models/chat_thread.dart';
import '../../data/models/passage.dart';
import '../../data/models/memory_document.dart';
import '../../data/models/settings.dart';
import '../../data/models/source_platform.dart';
import '../../data/models/filter_group.dart';
import '../../data/models/folder.dart';
import '../../data/repositories/passage_repository.dart';
import '../../data/repositories/article_repository.dart';
import '../../data/services/attachment_store.dart';
import '../../data/services/index_service.dart';
import '../../data/services/embedding_service.dart';
import '../../data/services/sync_outbox_service.dart';
import '../utils/url_helpers.dart';
import 'ai_providers.dart';
import 'sync_providers.dart';

final hiveInitProvider = FutureProvider<void>((ref) async {
  await Hive.initFlutter();
  // Check before settings/repository providers create their boxes.
  await UserGuideStore.initialize(
    isNewInstall:
        !await Hive.boxExists('app_settings') &&
        !await Hive.boxExists(HiveArticleRepository.boxName),
  );
  if (!Hive.isAdapterRegistered(Article.typeId)) {
    Hive.registerAdapter(ArticleAdapter());
  }
  if (!Hive.isAdapterRegistered(1)) {
    Hive.registerAdapter(SourcePlatformAdapter());
  }
  if (!Hive.isAdapterRegistered(AppSettings.typeId)) {
    Hive.registerAdapter(AppSettingsAdapter());
  }
  if (!Hive.isAdapterRegistered(FilterGroup.typeId)) {
    Hive.registerAdapter(FilterGroupAdapter());
  }
  if (!Hive.isAdapterRegistered(Folder.typeId)) {
    Hive.registerAdapter(FolderAdapter());
  }
  if (!Hive.isAdapterRegistered(IndexRecordAdapter().typeId)) {
    Hive.registerAdapter(IndexRecordAdapter());
  }
  if (!Hive.isAdapterRegistered(ChatThread.typeId)) {
    Hive.registerAdapter(ChatThreadAdapter());
  }
  if (!Hive.isAdapterRegistered(ChatMessageRecord.typeId)) {
    Hive.registerAdapter(ChatMessageRecordAdapter());
  }
});

final articleRepositoryProvider = FutureProvider<ArticleRepository>((
  ref,
) async {
  await ref.watch(hiveInitProvider.future);
  final repo = HiveArticleRepository();
  await repo.init();
  return repo;
});

final articlesProvider =
    StateNotifierProvider<ArticlesNotifier, AsyncValue<List<Article>>>((ref) {
      return ArticlesNotifier(ref);
    });

class ArticlesNotifier extends StateNotifier<AsyncValue<List<Article>>> {
  final Ref _ref;
  List<Article> _cached = [];
  Future<void> _writes = Future.value();

  // Serialize local writes and their matching outbox changes. Network work
  // (AI, embeddings) must stay outside this critical section.
  Future<T> _write<T>(Future<T> Function() action) {
    final result = _writes.then((_) => action());
    _writes = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  ArticlesNotifier(this._ref) : super(const AsyncValue.loading()) {
    _load();
  }

  Future<void> _load() async {
    final repo = await _ref.read(articleRepositoryProvider.future);
    if (!mounted) return;
    _cached = repo.getAll();
    state = AsyncValue.data(List.unmodifiable(_cached));
  }

  void _emit() {
    if (!mounted) return;
    state = AsyncValue.data(List.unmodifiable(_cached));
  }

  Future<void> add(Article article) => _write(() async {
    final repo = await _ref.read(articleRepositoryProvider.future);
    await repo.add(article);
    await _enqueueArticle(article);
    _cached.add(article);
    _cached.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    _emit();
    if (article.url.startsWith('memora://chat/') && article.hasMemory) {
      _updateIndex(article);
    }
  });

  Future<void> update(Article article) async {
    await _change(article.id, (_) => article);
  }

  Future<Article?> _change(String id, Article? Function(Article) patch) =>
      _write(() async {
        if (!mounted) return null;
        final repo = await _ref.read(articleRepositoryProvider.future);
        final current = repo.getById(id);
        if (!mounted || current == null) return null;
        final next = patch(current);
        if (next == null) return null;
        await repo.update(next);
        await _enqueueArticle(next);
        final idx = _cached.indexWhere((a) => a.id == id);
        if (idx != -1) {
          _cached[idx] = next;
          _cached.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        }
        _emit();
        return next;
      });

  Future<void> updateDetails(Article before, Article edited) async {
    await _change(before.id, (latest) {
      final removed = before.tags.toSet().difference(edited.tags.toSet());
      return latest.copyWith(
        title: before.title == edited.title ? latest.title : edited.title,
        notes: before.notes == edited.notes ? latest.notes : edited.notes,
        isFavorite: before.isFavorite == edited.isFavorite
            ? latest.isFavorite
            : edited.isFavorite,
        tags: {
          ...latest.tags.where((t) => !removed.contains(t)),
          ...edited.tags.where((t) => !before.tags.contains(t)),
        }.toList(),
        folderId:
            (before.folderId == edited.folderId
                ? latest.folderId
                : edited.folderId) ??
            Article.clearValue,
      );
    });
  }

  Future<void> saveQueueState(Article next) async {
    await _change(
      next.id,
      (current) => current.copyWith(
        processingStatus: next.processingStatus,
        processingStage: next.processingStage ?? Article.clearValue,
        processingError: next.processingError ?? Article.clearValue,
        retryCount: next.retryCount,
        regenerateMemory: next.regenerateMemory,
        isFullText: next.isFullText,
        hostedTaskGeneration: next.hostedTaskGeneration ?? Article.clearValue,
        suggestedFolderId: next.suggestedFolderId ?? Article.clearValue,
        lastProcessedAt: next.lastProcessedAt ?? Article.clearValue,
      ),
    );
  }

  /// Progress writes never replace a user edit or recreate a deleted entry.
  /// Keep a successful summary as a recovery checkpoint on first generation.
  /// For regeneration the previous memory remains authoritative until success.
  Future<Article?> saveProgress(Article next, {Article? started}) => _change(
    next.id,
    (current) {
      if (current.url != next.url ||
          current.createdAt.millisecondsSinceEpoch !=
              next.createdAt.millisecondsSinceEpoch ||
          current.regenerateMemory != next.regenerateMemory) {
        return null;
      }
      if (started == null) {
        return current.copyWith(
          processingStatus: next.processingStatus,
          processingStage: next.processingStage ?? Article.clearValue,
          processingError: next.processingError ?? Article.clearValue,
          lastProcessedAt: next.lastProcessedAt ?? Article.clearValue,
          hostedTaskGeneration: next.hostedTaskGeneration ?? Article.clearValue,
          imageUnderstanding:
              next.imageUnderstanding ?? current.imageUnderstanding,
          memory: next.regenerateMemory
              ? current.memory
              : next.memory ?? current.memory,
          summary: !next.regenerateMemory && next.memory != null
              ? Article.clearValue
              : current.summary,
        );
      }
      final assignedFolder = current.folderId == started.folderId
          ? next.folderId
          : current.folderId;
      return next.copyWith(
        title: current.title == started.title ? next.title : current.title,
        notes: current.notes,
        isFavorite: current.isFavorite,
        tags: {
          ...current.tags,
          ...next.tags.where((t) => !started.tags.contains(t)),
        }.toList(),
        folderId: assignedFolder ?? Article.clearValue,
        summaryFeedback: next.regenerateMemory
            ? Article.clearValue
            : current.summaryFeedback,
        regenerateMemory: false,
      );
    },
  );

  Future<void> putCurrentIndex(IndexService index, IndexRecord record) =>
      _write(() async {
        if (!mounted) return;
        final repo = await _ref.read(articleRepositoryProvider.future);
        final current = repo.getById(record.articleId);
        if (!mounted ||
            current == null ||
            !current.hasPublishedMemory ||
            record.fingerprint !=
                contentFingerprint(
                  current.title,
                  current.retrievalText,
                  current.tags,
                )) {
          return;
        }
        await index.put(record);
      });

  Future<void> updateGeneratedSummary(
    String articleId,
    String? generatedTitle,
    MemoryDocument memory,
    List<String> generatedTags,
    String? coverImageUrl,
  ) async {
    final updated = await _change(
      articleId,
      (current) => current.copyWith(
        title: generatedTitle ?? current.title,
        tags: {...current.tags, ...generatedTags}.toList(),
        summary: Article.clearValue,
        memory: memory,
        summaryFeedback: Article.clearValue,
        coverImageUrl: coverImageUrl ?? current.coverImageUrl,
        lastProcessedAt: DateTime.now(),
        isFullText: false,
        regenerateMemory: false,
      ),
    );
    if (updated != null && mounted) _updateIndex(updated);
  }

  void _updateIndex(Article article) {
    final embedding = _ref.read(embeddingServiceProvider);
    final index = _ref.read(indexServiceProvider);
    if (embedding == null) return;
    if (!article.hasMemory) return;

    final input = IndexService.buildEmbeddingInput(article);
    embedding
        .embed(input)
        .then((result) async {
          if (result == null) return;
          await putCurrentIndex(
            index,
            IndexRecord(
              articleId: article.id,
              model: result.model,
              fingerprint: contentFingerprint(
                article.title,
                article.retrievalText,
                article.tags,
              ),
              vector: result.vector,
            ),
          );
        })
        .catchError((e) {
          // Index update is best-effort; don't fail the summary save.
        });
  }

  Future<void> delete(String id) => _write(() async {
    final repo = await _ref.read(articleRepositoryProvider.future);
    await repo.delete(id);
    await AttachmentStore().deleteForArticle(id);
    await _ref
        .read(syncMutationProvider)
        .delete(
          accountId: readInitializedSyncAccountId(_ref),
          collection: SyncCollections.articles,
          itemId: id,
        );
    await _ref.read(indexServiceProvider).delete(id).catchError((_) {});
    _cached.removeWhere((a) => a.id == id);
    _emit();
  });

  Future<int> importAll(Iterable<Article> articles) =>
      _write(() => _importAll(articles));

  Future<int> _importAll(Iterable<Article> articles) async {
    final repo = await _ref.read(articleRepositoryProvider.future);
    final imported = articles.toList(growable: false);
    final count = await repo.importAll(imported);
    for (final article in imported) {
      await _enqueueArticle(article);
      final idx = _cached.indexWhere((a) => a.id == article.id);
      if (idx != -1) {
        _cached[idx] = article;
      } else {
        _cached.add(article);
      }
    }
    _cached.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    _emit();
    return count;
  }

  Future<void> _enqueueArticle(Article article) {
    return _ref
        .read(syncMutationProvider)
        .upsert(
          accountId: readInitializedSyncAccountId(_ref),
          collection: SyncCollections.articles,
          itemId: article.id,
          payload: article.toJson(),
        );
  }

  Future<int> addMany(Iterable<String> urls, {bool fullText = false}) =>
      _write(() async {
        final repo = await _ref.read(articleRepositoryProvider.future);
        final seen = repo.getAll().map((a) => a.url).toSet();
        final uuid = const Uuid();
        final articles = <Article>[];
        for (final url in urls) {
          final cleaned = cleanUrl(url);
          if (!isValidUrl(cleaned) || !seen.add(cleaned)) continue;
          articles.add(
            Article(
              id: uuid.v4(),
              url: cleaned,
              title: extractDomain(cleaned),
              source: SourcePlatform.fromUrl(cleaned),
              processingStatus: ProcessingStatus.pending,
              isFullText: fullText,
            ),
          );
        }
        if (articles.isEmpty) return 0;
        return _importAll(articles);
      });

  Future<void> clearFolder(String folderId) => _write(() async {
    final repo = await _ref.read(articleRepositoryProvider.future);
    // Hive and the notifier may point at the very same mutable objects.
    final ids = repo
        .getAll()
        .where((a) => a.folderId == folderId)
        .map((a) => a.id)
        .toList();
    await repo.unsetFolderBatch(folderId);
    for (final id in ids) {
      final article = repo.getById(id);
      if (article != null) await _enqueueArticle(article);
    }
    _cached = repo.getAll();
    _emit();
  });

  void refresh() {
    _load();
  }
}

final searchQueryProvider = StateProvider<String>((ref) => '');

final selectedSourceProvider = StateProvider<String>((ref) => '');

final selectedFolderIdProvider = StateProvider<String>((ref) => '');

final homeHeaderVisibilityProvider =
    StateNotifierProvider<HomeHeaderVisibilityNotifier, AsyncValue<bool>>((
      ref,
    ) {
      return HomeHeaderVisibilityNotifier(ref);
    });

class HomeHeaderVisibilityNotifier extends StateNotifier<AsyncValue<bool>> {
  static const String _boxName = 'ui_preferences';
  static const String _key = 'show_home_header';

  final Ref _ref;
  Box<dynamic>? _box;

  HomeHeaderVisibilityNotifier(this._ref) : super(const AsyncValue.loading()) {
    _load();
  }

  Future<void> _load() async {
    await _ref.read(hiveInitProvider.future);
    _box ??= await Hive.openBox(_boxName);
    final isVisible = _box!.get(_key, defaultValue: true) as bool;
    state = AsyncValue.data(isVisible);
  }

  Future<void> dismiss() async {
    _box ??= await Hive.openBox(_boxName);
    await _box!.put(_key, false);
    state = const AsyncValue.data(false);
  }
}
