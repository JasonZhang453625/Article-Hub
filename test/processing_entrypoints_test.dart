import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:memora/data/models/passage.dart';
import 'package:memora/data/models/memory_document.dart';
import 'package:memora/data/models/source_platform.dart';
import 'package:memora/data/models/settings.dart';
import 'package:memora/data/services/auth_service.dart';
import 'package:memora/data/services/hosted_ai_service.dart';
import 'package:memora/data/services/processing_queue.dart';
import 'package:memora/data/services/sync_outbox_service.dart';
import 'package:memora/shared/providers/sync_providers.dart';
import 'package:memora/shared/utils/url_helpers.dart';
import 'package:memora/data/repositories/article_repository.dart';
import 'package:memora/features/settings/operations_screen.dart';
import 'package:memora/features/shell/share_handler.dart';
import 'package:memora/features/shell/share_save_sheet.dart';
import 'package:memora/shared/providers/passage_providers.dart';
import 'package:memora/shared/providers/auth_provider.dart';
import 'package:memora/shared/providers/pipeline_provider.dart';
import 'package:memora/shared/providers/settings_providers.dart';

HostedAiService _gateway() => HostedAiService(
  getSession: () => null,
  refreshSession: () async => null,
  model: AppSettings.defaultHostedTextModel,
  purpose: HostedAiPurpose.summary,
);

class _UiOutbox extends SyncOutboxService {
  @override
  Future<void> enqueue(SyncOutboxRecord record) async {}
}

class _Settings extends SettingsNotifier {
  _Settings(super.ref) {
    state = AsyncValue.data(AppSettings());
  }
}

class _Auth extends AuthService {
  @override
  Future<AuthSession?> loadSession() async => null;
}

class _Repo implements ArticleRepository {
  Article item = Article(
    id: 'demo',
    url: 'https://example.org/doc',
    title: 'demo',
    source: SourcePlatform.web,
    memory: MemoryDocument.ai(
      overview: 'original',
      keyPoints: const [],
      conclusion: 'end',
    ),
  );
  @override
  List<Article> getAll() => [item];
  @override
  Article? getById(String id) => item.id == id ? item : null;
  @override
  Future<void> update(Article a) async {
    item = a;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Repo repo;
  late ProviderContainer c;
  void setupProviders({bool configured = false}) {
    repo = _Repo();
    c = ProviderContainer(
      overrides: [
        syncOutboxProvider.overrideWithValue(_UiOutbox()),
        articleRepositoryProvider.overrideWith((_) async => repo),
        hiveInitProvider.overrideWith((_) => Completer<void>().future),
        authServiceProvider.overrideWithValue(_Auth()),
        settingsProvider.overrideWith((ref) => _Settings(ref)),
        languageIndexProvider.overrideWithValue(1),
        indexCountProvider.overrideWith((ref) => Stream.value(0)),
        summaryAiGatewayProvider.overrideWithValue(
          configured ? _gateway() : null,
        ),
        if (configured)
          processingQueueProvider.overrideWith(
            (ref) => ProcessingQueue(
              getArticles: () => [repo.item],
              save: ref.read(articlesProvider.notifier).saveQueueState,
              canProcess: (_) => false,
              process: (a) async => a,
              prepareRetry: (a) async => a,
            ),
          ),
      ],
    );
  }

  setUp(() => setupProviders());
  tearDown(() => c.dispose());
  testWidgets(
    'confirmed batch queues replacement without clearing published memory',
    (tester) async {
      c.dispose();
      setupProviders(configured: true);
      await tester.binding.setSurfaceSize(const Size(428, 1060));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: const MaterialApp(home: OperationsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.textContaining('全部重新生成');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始'));
      // The pending queue displays an indeterminate progress indicator.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(repo.item.regenerateMemory, isTrue);
      expect(repo.item.memory?.overview, 'original');
      expect(repo.item.processingStatus, ProcessingStatus.pending);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('regenerate all is disabled without a gateway', (tester) async {
    await tester.binding.setSurfaceSize(const Size(428, 1060));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: OperationsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('请先登录账号'), findsOneWidget);
    expect(find.textContaining('全部重新生成'), findsNothing);
    expect(repo.item.hasMemory, true);
    expect(repo.item.processingStatus, ProcessingStatus.completed);
    await tester.pumpWidget(const SizedBox());
  });
  test('share captions preserve URL paths, brackets and signed parameters', () {
    const link = 'https://example.org/学习_(方法)?token=A%2BB%3D&lang=zh!';
    expect(sharedUrl('收藏（$link） 点击阅读'), link);
    expect(sharedUrl('https://example.org/a_(b)'), 'https://example.org/a_(b)');
    expect(sharedUrl('example.org/path'), 'https://example.org/path');
    expect(sharedUrl('没有网址的文本'), isNull);
  });
  for (final text in [
    'https://example.org/doc 打开应用查看',
    '推荐 https://example.org/doc，点击阅读。',
  ]) {
    testWidgets('sharing "$text" keeps only the URL', (tester) async {
      ReceiveSharingIntent.setMockValues(
        initialMedia: [
          SharedMediaFile(
            path: text,
            type: SharedMediaType.text,
            mimeType: 'text/plain',
          ),
        ],
        mediaStream: const Stream.empty(),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: const MaterialApp(
            home: Scaffold(
              body: ShareHandler(
                receiveIntents: true,
                child: SizedBox.expand(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final url = tester
          .widget<ShareSaveSheet>(find.byType(ShareSaveSheet))
          .url;
      expect(url, 'https://example.org/doc');
      Navigator.of(tester.element(find.byType(ShareSaveSheet))).pop();
      await tester.pumpAndSettle();
    });
  }
  test('existing queue writes to refreshed notifier after import', () async {
    final q = c.read(processingQueueProvider);
    await c.read(articleRepositoryProvider.future);
    await Future<void>.delayed(Duration.zero);
    final old = c.read(articlesProvider.notifier);
    c.invalidate(articlesProvider);
    c.invalidate(settingsProvider);
    final current = c.read(articlesProvider.notifier);
    await Future<void>.delayed(Duration.zero);
    expect(identical(old, current), false);
    expect(identical(q, c.read(processingQueueProvider)), true);
    await q.enqueue(repo.item);
    expect(
      c.read(articlesProvider).requireValue.single.processingStatus,
      ProcessingStatus.pending,
    );
  });
}
