import '../../shared/providers/user_guide_provider.dart';
import '../guide/user_guide_screen.dart';
import 'package:flutter/material.dart';

import '../../shared/widgets/glass_backdrop.dart';
import '../../shared/widgets/glass_surface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../data/models/passage.dart';
import '../../shared/providers/locale_provider.dart';
import '../../shared/providers/filter_providers.dart';
import '../../shared/providers/home_navigation_provider.dart';
import '../../shared/providers/passage_providers.dart';
import '../../shared/providers/settings_providers.dart';
import '../../shared/utils/url_helpers.dart';
import '../../shared/utils/breakpoints.dart';
import '../../shared/utils/snackbar_helpers.dart';
import '../../config/routes.dart';
import 'widgets/passage_card.dart';
import 'widgets/search_filter_bar.dart';
import 'widgets/empty_state.dart';
import 'widgets/home_header.dart';
import 'widgets/detail_pane.dart';
import '../../shared/widgets/delayed_reveal.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver {
  final _articleScrollController = ScrollController();

  /// URLs already offered this session, so the same clipboard link isn't
  /// suggested repeatedly.
  final Set<String> _handledClipboardUrls = {};
  bool _checkingClipboard = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _maybeDetectClipboardUrl();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _articleScrollController.dispose();
    super.dispose();
  }

  void _returnToAllAndScrollToTop() {
    ref.read(selectedSourceProvider.notifier).state = '';
    ref.read(selectedFilterGroupProvider.notifier).state = '';
    ref.read(selectedFolderIdProvider.notifier).state = '';

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_articleScrollController.hasClients) return;
      final position = _articleScrollController.position;
      if (position.pixels <= position.minScrollExtent) return;
      _articleScrollController.animateTo(
        position.minScrollExtent,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _maybeDetectClipboardUrl();
    }
  }

  Future<void> _maybeDetectClipboardUrl() async {
    if (_checkingClipboard) return;
    if (!ref.read(clipboardDetectionEnabledProvider)) return;
    _checkingClipboard = true;
    try {
      final data = await Clipboard.getData('text/plain');
      final text = data?.text?.trim();
      if (text == null || text.isEmpty) return;

      final cleaned = cleanUrl(text);
      if (!isValidUrl(cleaned)) return;
      if (_handledClipboardUrls.contains(cleaned)) return;

      // Don't suggest links the user has already saved.
      final existing = ref.read(articlesProvider).valueOrNull;
      if (existing != null && existing.any((a) => a.url == cleaned)) {
        _handledClipboardUrls.add(cleaned);
        return;
      }

      _handledClipboardUrls.add(cleaned);
      if (!mounted) return;
      _showClipboardSuggestion(cleaned);
    } catch (_) {
      // Clipboard may be inaccessible (permissions); ignore silently.
    } finally {
      _checkingClipboard = false;
    }
  }

  void _showClipboardSuggestion(String url) {
    final s = ref.read(stringsProvider);
    showAppSnackBar(
      context,
      message: '${s.clipboardLink}: ${extractDomain(url)}',
      clearExisting: true,
      action: SnackBarAction(
        label: s.clipboardSave,
        onPressed: () {
          context.push(AppRoutes.addArticle, extra: url);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final filteredArticles = ref.watch(filteredArticlesProvider);
    final showGuide = ref.watch(showUserGuideProvider);
    final headerVisibilityAsync = ref.watch(homeHeaderVisibilityProvider);
    final showHeader = headerVisibilityAsync.maybeWhen(
      data: (isVisible) => isVisible,
      orElse: () => false,
    );

    ref.listen<int>(homeScrollToTopRequestProvider, (previous, next) {
      if (previous != next) {
        _returnToAllAndScrollToTop();
      }
    });

    return Scaffold(
      floatingActionButton: null,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isMasterDetail = constraints.maxWidth >= desktopBreakpoint;
            final bottomInset = MediaQuery.paddingOf(context).bottom;

            Widget buildListArea() {
              return filteredArticles.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, stack) => Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text('${s.failedToLoad}: $error'),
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
                  if (articles.isEmpty && !showGuide) {
                    return EmptyState(message: s.noArticlesMatch);
                  }
                  return _ArticleListView(
                    articles: articles,
                    isMasterDetail: isMasterDetail,
                    scrollController: _articleScrollController,
                  );
                },
              );
            }

            final listPane = GlassBackdropGroup(
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  GlassBackdropSource(
                    repaintToken: filteredArticles.valueOrNull?.length ?? 0,
                    child: buildListArea(),
                  ),
                  Positioned(
                    left: 16,
                    bottom: 18 + bottomInset,
                    child: GlassButton(
                      key: const ValueKey('home-folders-button'),
                      iconOnly: true,
                      dimension: 52,
                      tooltip: s.foldersTitle,
                      material: GlassMaterial.clear,
                      onPressed: () => context.push(AppRoutes.folders),
                      child: const Icon(Icons.folder_rounded, size: 22),
                    ),
                  ),
                  Positioned(
                    right: 16,
                    bottom: 18 + bottomInset,
                    child: GlassButton(
                      key: const ValueKey('home-add-button'),
                      dimension: 52,
                      material: GlassMaterial.tinted,
                      tintColor: Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xFF00AEEF)
                          : const Color(0xFF10273F),
                      foregroundColor: Colors.white,
                      onPressed: () => context.push(AppRoutes.addArticle),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.add_rounded, size: 22),
                          const SizedBox(width: 6),
                          Text(s.add),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );

            return Column(
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeOutCubic,
                  child: showHeader
                      ? DelayedReveal(
                          key: const ValueKey('home-header'),
                          child: HomeHeader(
                            onClose: () {
                              ref
                                  .read(homeHeaderVisibilityProvider.notifier)
                                  .dismiss();
                            },
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                const DelayedReveal(delayMs: 80, child: SearchFilterBar()),
                Expanded(
                  child: isMasterDetail
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 2, child: listPane),
                            const VerticalDivider(width: 1, thickness: 1),
                            const Expanded(
                              flex: 3,
                              child: ClipRect(child: DetailPane()),
                            ),
                          ],
                        )
                      : listPane,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ArticleListView extends ConsumerWidget {
  final List<Article> articles;
  final bool isMasterDetail;
  final ScrollController scrollController;

  const _ArticleListView({
    required this.articles,
    required this.isMasterDetail,
    required this.scrollController,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showGuide = ref.watch(showUserGuideProvider);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return RefreshIndicator(
      onRefresh: () async {
        ref.read(articlesProvider.notifier).refresh();
      },
      child: ListView.builder(
        controller: scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(top: 2, bottom: 104 + bottomInset),
        itemCount: articles.length + (showGuide ? 1 : 0),
        itemBuilder: (context, index) {
          if (showGuide && index == 0) return const UserGuideCard();
          final article = articles[index - (showGuide ? 1 : 0)];
          final selectedId = isMasterDetail
              ? ref.watch(selectedArticleIdProvider)
              : null;
          return DelayedReveal(
            delayMs: 110 + (index * 42).clamp(0, 260),
            beginOffset: const Offset(0, 0.08),
            child: ArticleCard(
              article: article,
              isSelected: isMasterDetail && selectedId == article.id,
              onTap: () {
                if (isMasterDetail) {
                  if (selectedId == article.id) {
                    ref.read(selectedArticleIdProvider.notifier).state = null;
                  } else {
                    ref.read(selectedArticleIdProvider.notifier).state =
                        article.id;
                  }
                } else {
                  context.push(
                    AppRoutes.summaryWithId(article.id),
                    extra: article,
                  );
                }
              },
              onInfoTap: () {
                context.push(
                  AppRoutes.detailWithId(article.id),
                  extra: article,
                );
              },
            ),
          );
        },
      ),
    );
  }
}
