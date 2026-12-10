import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/routes.dart';
import '../../data/models/passage.dart';
import '../../shared/providers/pipeline_provider.dart';
import '../../shared/providers/locale_provider.dart';
import '../../shared/providers/passage_providers.dart';
import '../../shared/utils/locale_strings.dart';
import '../../shared/utils/processing_error_messages.dart';
import '../../shared/utils/snackbar_helpers.dart';
import '../../shared/widgets/glass_surface.dart';
import 'diagnostics_strings.dart';

class InboxScreen extends ConsumerStatefulWidget {
  const InboxScreen({super.key});

  @override
  ConsumerState<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends ConsumerState<InboxScreen> {
  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final pendingAsync = ref.watch(pendingArticlesProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(s.tabInbox),
        actions: [
          IconButton(
            icon: const Icon(Icons.bug_report_outlined),
            tooltip: s.diagnosticsTitle,
            onPressed: () => context.push(AppRoutes.diagnostics),
          ),
        ],
      ),
      body: pendingAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(s.failedToLoad),
              ),
              const SizedBox(height: 8),
              GlassButton(
                material: GlassMaterial.tinted,
                onPressed: () => ref.invalidate(articlesProvider),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.refresh_rounded, size: 18),
                    const SizedBox(width: 8),
                    Text(s.retry),
                  ],
                ),
              ),
            ],
          ),
        ),
        data: (articles) {
          if (articles.isEmpty) {
            return const _EmptyInbox();
          }

          final processing = articles
              .where((a) => a.processingStatus == ProcessingStatus.processing)
              .toList();
          final pending = articles
              .where((a) => a.processingStatus == ProcessingStatus.pending)
              .toList();
          final failed = articles
              .where((a) => a.processingStatus == ProcessingStatus.failed)
              .toList();

          return ListView(
            padding: EdgeInsets.only(
              top: 8,
              bottom: 8 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              if (processing.isNotEmpty) ...[
                _SectionHeader(s.processing, processing.length),
                for (final article in processing)
                  _InboxTile(
                    article: article,
                    subtitle: _stageLabel(article.processingStage, s),
                    showRetry: false,
                  ),
              ],
              if (pending.isNotEmpty) ...[
                _SectionHeader(s.waiting, pending.length),
                for (final article in pending)
                  _InboxTile(
                    article: article,
                    subtitle: s.queued,
                    showRetry: false,
                  ),
              ],
              if (failed.isNotEmpty) ...[
                _SectionHeader(s.failedSection, failed.length),
                for (final article in failed)
                  _InboxTile(
                    article: article,
                    subtitle: localizedProcessingError(
                      s,
                      article.processingError,
                      fallbackStage: article.processingStage,
                    ),
                    showRetry: true,
                  ),
              ],
            ],
          );
        },
      ),
    );
  }

  String _stageLabel(ProcessingStage? stage, LocaleStrings s) {
    switch (stage) {
      case ProcessingStage.metadata:
        return s.fetchingMetadata;
      case ProcessingStage.content:
        return s.extractingContent;
      case ProcessingStage.summary:
        return s.generatingSummary;
      case ProcessingStage.tags:
        return s.generatingTags;
      case ProcessingStage.folderSuggestion:
        return s.suggestingFolder;
      case ProcessingStage.indexing:
        return s.indexing;
      case ProcessingStage.imageUnderstanding:
        return s.understandingImages;
      default:
        return s.processing;
    }
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final int count;
  const _SectionHeader(this.title, this.count);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Row(
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text(
              '$count',
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ),
        ],
      ),
    );
  }
}

class _InboxTile extends ConsumerWidget {
  final Article article;
  final String subtitle;
  final bool showRetry;

  const _InboxTile({
    required this.article,
    required this.subtitle,
    required this.showRetry,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final colorScheme = Theme.of(context).colorScheme;

    return ListTile(
      onTap: showRetry ? () => _showErrorDetails(context, s) : null,
      leading: Icon(
        _statusIcon(article.processingStatus),
        color: _statusColor(article.processingStatus, colorScheme),
      ),
      title: Text(article.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        subtitle,
        maxLines: showRetry ? null : 2,
        overflow: showRetry ? TextOverflow.visible : TextOverflow.ellipsis,
        style: TextStyle(
          color: article.processingStatus == ProcessingStatus.failed
              ? colorScheme.error
              : null,
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (article.retryCount > 0)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Text(
                'x${article.retryCount}',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          if (showRetry)
            GlassButton(
              iconOnly: true,
              dimension: 40,
              material: GlassMaterial.clear,
              pull: false,
              tooltip: s.retry,
              onPressed: () async {
                try {
                  await ref.read(processingQueueProvider).retry(article);
                } catch (e) {
                  if (!context.mounted) return;
                  showAppSnackBar(context, message: '${s.saveFailed}: $e');
                }
              },
              child: const Icon(Icons.refresh_rounded, size: 20),
            ),
          IconButton(
            icon: const Icon(Icons.delete_outline_rounded),
            tooltip: s.delete,
            onPressed: () async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: Text(s.deleteArticleQ),
                  content: Text('${s.removeFromInbox} "${article.title}"'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: Text(s.cancel),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(s.delete),
                    ),
                  ],
                ),
              );
              if (confirmed == true) {
                try {
                  await ref.read(articlesProvider.notifier).delete(article.id);
                } catch (e) {
                  if (!context.mounted) return;
                  showAppSnackBar(context, message: '${s.saveFailed}: $e');
                }
              }
            },
          ),
        ],
      ),
    );
  }

  void _showErrorDetails(BuildContext context, LocaleStrings s) {
    final raw = (article.processingError ?? '').trim();
    final stage = article.processingStage?.name ?? '-';
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.errorDetailsTitle,
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                article.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Text(
                '${s.errorDetailsStage}: $stage    ${s.errorDetailsRetries}: ${article.retryCount}',
              ),
              const SizedBox(height: 8),
              Text(
                s.errorDetailsRaw,
                style: Theme.of(ctx).textTheme.labelMedium,
              ),
              const SizedBox(height: 4),
              Flexible(
                child: SingleChildScrollView(
                  child: SelectableText(
                    raw.isEmpty ? '-' : raw,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: Text(s.diagnosticsCopy),
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(
                          text:
                              'article=${article.id} stage=$stage retries=${article.retryCount}\n$raw',
                        ),
                      );
                      if (!ctx.mounted) return;
                      showAppSnackBar(ctx, message: s.diagnosticsCopied);
                    },
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      context.push(AppRoutes.diagnostics);
                    },
                    child: Text(s.errorDetailsOpenLog),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  IconData _statusIcon(ProcessingStatus status) {
    switch (status) {
      case ProcessingStatus.pending:
        return Icons.schedule_rounded;
      case ProcessingStatus.processing:
        return Icons.sync_rounded;
      case ProcessingStatus.failed:
        return Icons.error_outline_rounded;
      default:
        return Icons.article_outlined;
    }
  }

  Color _statusColor(ProcessingStatus status, ColorScheme scheme) {
    switch (status) {
      case ProcessingStatus.pending:
        return scheme.onSurfaceVariant;
      case ProcessingStatus.processing:
        return scheme.primary;
      case ProcessingStatus.failed:
        return scheme.error;
      default:
        return scheme.onSurface;
    }
  }
}

class _EmptyInbox extends ConsumerWidget {
  const _EmptyInbox();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.inbox_rounded,
            size: 64,
            color: Theme.of(context).colorScheme.onSurfaceVariant.withAlpha(80),
          ),
          const SizedBox(height: 16),
          Text(s.inboxEmpty, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(
            s.inboxEmptyDesc,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
