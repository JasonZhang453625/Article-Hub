import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/passage.dart';
import '../../data/services/index_service.dart';
import '../../shared/providers/pipeline_provider.dart';
import '../../shared/providers/passage_providers.dart';
import '../../shared/providers/locale_provider.dart';
import '../../shared/providers/settings_providers.dart';
import '../../shared/widgets/delayed_reveal.dart';
import '../../shared/widgets/glass_controls.dart';
import '../../shared/widgets/glass_surface.dart';
import 'settings_widgets.dart';

class OperationsScreen extends ConsumerStatefulWidget {
  const OperationsScreen({super.key});

  @override
  ConsumerState<OperationsScreen> createState() => _OperationsScreenState();
}

class _OperationsScreenState extends ConsumerState<OperationsScreen> {
  bool _rebuilding = false;
  String? _rebuildResult;
  String? _batchResult;
  String? _regenResult;

  Future<void> _rebuildIndex() async {
    setState(() {
      _rebuilding = true;
      _rebuildResult = null;
    });
    final embedding = ref.read(embeddingServiceProvider);
    if (embedding == null || !embedding.isConfigured) {
      if (mounted) {
        setState(() {
          _rebuilding = false;
          _rebuildResult = ref.read(stringsProvider).configureEmbeddingFirst;
        });
      }
      return;
    }
    final index = ref.read(indexServiceProvider);
    final articles = ref.read(articlesProvider).valueOrNull ?? [];
    final count = await rebuildIndex(
      articles: articles,
      embedding: embedding,
      index: index,
    );
    if (mounted) {
      setState(() {
        _rebuilding = false;
        _rebuildResult =
            '${ref.read(stringsProvider).indexedN} $count articles';
      });
    }
  }

  Future<void> _processBatch() async {
    final articles = ref.read(articlesProvider).valueOrNull ?? [];
    final toProcess = articles.where((a) => !a.hasMemory).toList();
    if (toProcess.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ref.read(stringsProvider).knowledgeBatchTitle),
        content: Text(
          '${toProcess.length} ${ref.read(stringsProvider).nWithoutSummary}.\n\n'
          '${ref.read(stringsProvider).batchProcessConfirm}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(ref.read(stringsProvider).cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _batchResult = null);
    final queued = toProcess.map((article) {
      return article.copyWith(
        processingStatus: ProcessingStatus.pending,
        processingStage: Article.clearValue,
        processingError: Article.clearValue,
        retryCount: 0,
      );
    });
    await ref.read(processingQueueProvider).enqueueAll(queued);
    if (mounted) {
      setState(
        () => _batchResult =
            '${ref.read(stringsProvider).queued} ${toProcess.length}',
      );
    }
  }

  bool _canRegenerate(Article article) =>
      !article.isFullText &&
      article.processingStatus != ProcessingStatus.processing &&
      article.processingStatus != ProcessingStatus.pending &&
      article.hasPublishedMemory;

  Future<void> _regenerateAiMemories() async {
    final articles = ref.read(articlesProvider).valueOrNull ?? [];
    final toProcess = articles.where(_canRegenerate).toList();
    if (toProcess.isEmpty) return;
    final s = ref.read(stringsProvider);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.regenerateAiMemoriesTitle),
        content: Text(
          '${toProcess.length} ${s.nAiMemories}.\n\n${s.regenerateAiMemoriesConfirm}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(s.start),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    if (!mounted || ref.read(summaryAiGatewayProvider)?.isConfigured != true) {
      return;
    }
    setState(() => _regenResult = null);
    final queued = toProcess.map((article) {
      return article.copyWith(
        regenerateMemory: true,
        hostedTaskGeneration: Article.clearValue,
        suggestedFolderId: Article.clearValue,
        processingStatus: ProcessingStatus.pending,
        processingStage: Article.clearValue,
        processingError: Article.clearValue,
        isFullText: false,
      );
    });
    await ref.read(processingQueueProvider).enqueueAll(queued);
    if (mounted) {
      setState(() => _regenResult = '${s.queued} ${toProcess.length}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final mutedColor = isDark ? Colors.white54 : const Color(0xFF6C8594);
    final articles = ref.watch(articlesProvider).valueOrNull ?? [];
    final pendingBatchCount = articles.where((a) => !a.hasMemory).length;
    final canRegenerate =
        ref.watch(summaryAiGatewayProvider)?.isConfigured == true;
    final aiMemoryCount = articles.where(_canRegenerate).length;
    final queuedCount = articles
        .where(
          (a) =>
              a.processingStatus == ProcessingStatus.pending ||
              a.processingStatus == ProcessingStatus.processing,
        )
        .length;
    final queueBusy = queuedCount > 0;
    final countAsync = ref.watch(indexCountProvider);
    final indexedCount = countAsync.valueOrNull;
    final settings = ref.watch(settingsProvider).valueOrNull;

    return Scaffold(
      appBar: AppBar(title: Text(s.operations)),
      body: DelayedReveal(
        delayMs: 40,
        beginOffset: const Offset(0, 0.035),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Summary style
                  SectionLabel(label: s.summaryStyle, theme: theme),
                  const SizedBox(height: 8),
                  GlassCard(
                    borderRadius: 24,
                    padding: const EdgeInsets.all(16),
                    showShadow: false,
                    child: SizedBox(
                      width: double.infinity,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.summaryStyle,
                            style: theme.textTheme.titleMedium,
                          ),
                          const SizedBox(height: 10),
                          GlassTabs<int>(
                            value: settings?.summaryVerbosityIndex ?? 0,
                            semanticsLabel: s.summaryStyle,
                            onChanged: (v) => ref
                                .read(settingsProvider.notifier)
                                .setSummaryVerbosity(v),
                            options: [
                              GlassTabOption(
                                value: 0,
                                icon: Icons.short_text_rounded,
                                label: s.brief,
                              ),
                              GlassTabOption(
                                value: 1,
                                icon: Icons.notes_rounded,
                                label: s.detailed,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  // Batch knowledge-ify
                  SectionLabel(label: s.knowledgeSectionLabel, theme: theme),
                  const SizedBox(height: 8),
                  GlassCard(
                    borderRadius: 24,
                    padding: const EdgeInsets.all(16),
                    showShadow: false,
                    child: SizedBox(
                      width: double.infinity,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.batch_prediction_rounded,
                                size: 20,
                                color: theme.colorScheme.primary,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                s.knowledgeBatchTitle,
                                style: theme.textTheme.titleMedium,
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            s.knowledgeifyDesc,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: mutedColor,
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (queueBusy)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                children: [
                                  const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    '$queuedCount ${s.queued}',
                                    style: theme.textTheme.bodyMedium,
                                  ),
                                ],
                              ),
                            )
                          else if (_batchResult != null)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.check_circle_rounded,
                                    size: 18,
                                    color: theme.colorScheme.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    _batchResult!,
                                    style: theme.textTheme.bodyMedium,
                                  ),
                                ],
                              ),
                            )
                          else ...[
                            Text(
                              '$pendingBatchCount ${s.nWithoutSummary}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: mutedColor,
                              ),
                            ),
                            const SizedBox(height: 10),
                            SizedBox(
                              width: double.infinity,
                              child: GlassButton(
                                dimension: 46,
                                material: GlassMaterial.tinted,
                                tintColor: theme.colorScheme.primary,
                                foregroundColor: Colors.white,
                                onPressed: pendingBatchCount == 0 || queueBusy
                                    ? null
                                    : _processBatch,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.auto_awesome_rounded,
                                      size: 18,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      pendingBatchCount == 0
                                          ? s.allProcessed
                                          : '${s.processAll} ($pendingBatchCount)',
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 14),
                  // Regenerate all AI memories
                  GlassCard(
                    borderRadius: 24,
                    padding: const EdgeInsets.all(16),
                    showShadow: false,
                    child: SizedBox(
                      width: double.infinity,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.refresh_rounded,
                                size: 20,
                                color: theme.colorScheme.primary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  s.regenerateAiMemoriesTitle,
                                  style: theme.textTheme.titleMedium,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            s.regenerateAiMemoriesDesc,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: mutedColor,
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (queueBusy)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                children: [
                                  const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    '$queuedCount ${s.queued}',
                                    style: theme.textTheme.bodyMedium,
                                  ),
                                ],
                              ),
                            )
                          else if (_regenResult != null)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.check_circle_rounded,
                                    size: 18,
                                    color: theme.colorScheme.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    _regenResult!,
                                    style: theme.textTheme.bodyMedium,
                                  ),
                                ],
                              ),
                            )
                          else ...[
                            Text(
                              '$aiMemoryCount ${s.nAiMemories}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: mutedColor,
                              ),
                            ),
                            const SizedBox(height: 10),
                            SizedBox(
                              width: double.infinity,
                              child: GlassButton(
                                dimension: 46,
                                material: GlassMaterial.tinted,
                                tintColor: theme.colorScheme.primary,
                                foregroundColor: Colors.white,
                                onPressed:
                                    !canRegenerate ||
                                        aiMemoryCount == 0 ||
                                        queueBusy
                                    ? null
                                    : _regenerateAiMemories,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.auto_awesome_rounded,
                                      size: 18,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      aiMemoryCount == 0
                                          ? s.noAiMemoriesToRegen
                                          : !canRegenerate
                                          ? s.configureAiFirstBtn
                                          : '${s.regenerateAiMemoriesAction} ($aiMemoryCount)',
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 16),
                  // Index rebuild
                  SectionLabel(label: s.indexManagement, theme: theme),
                  const SizedBox(height: 8),
                  GlassCard(
                    borderRadius: 24,
                    padding: const EdgeInsets.all(16),
                    showShadow: false,
                    child: SizedBox(
                      width: double.infinity,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.indexManagement,
                            style: theme.textTheme.titleMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            indexedCount != null
                                ? '$indexedCount ${s.nArticlesIndexed}'
                                : s.loadingIndexStatus,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: mutedColor,
                            ),
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: GlassButton(
                              dimension: 46,
                              material: GlassMaterial.tinted,
                              tintColor: theme.colorScheme.primary,
                              foregroundColor: Colors.white,
                              onPressed: _rebuilding ? null : _rebuildIndex,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (_rebuilding)
                                    const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  else
                                    const Icon(Icons.build_rounded, size: 18),
                                  const SizedBox(width: 8),
                                  Text(
                                    _rebuilding ? s.rebuilding : s.rebuildIndex,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (_rebuildResult != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              _rebuildResult!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.primary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
