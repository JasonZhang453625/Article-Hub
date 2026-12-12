import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/routes.dart';
import '../../shared/providers/locale_provider.dart';
import '../../shared/providers/user_guide_provider.dart';
import '../../shared/utils/snackbar_helpers.dart';
import '../../shared/widgets/glass_surface.dart';

String userGuideLabel(bool zh) => zh ? '使用指南' : 'User guide';
String userGuideTitle(bool zh) => zh
    ? '从第一条收藏开始｜记忆海使用指南'
    : 'Start with your first collection | Memora user guide';

const _zhBody = '''
记忆海帮你收藏值得留下的内容，整理成记忆，在需要时找回来。

## 1. 登录，开始使用 AI
点击首页搜索栏左侧的头像，进入账户页登录。登录后可使用云同步和 AI，AI 的可用额度以账户显示为准。有新版本时，头像的位置会显示更新下载按钮，账户仍可从「设置 → 账户」进入。

你也可以先使用本地收藏和阅读；登录后可在「设置 → AI 模型」中切换不同场景使用的模型。

## 2. 添加第一条内容
点击首页的「＋」，粘贴一条文章链接并保存。在 Android 上，也可以从其他应用分享链接到记忆海，或通过添加页导入支持的本地文件。

## 3. 把收藏变成记忆
使用知识化处理，让 AI 整理内容的概览、要点和总结。处理进度可在收件箱查看；如果处理失败，打开错误信息，按提示处理后重试。

完成后，点击记忆卡片阅读整理结果，也可以添加自己的备注，用标签和文件夹整理内容。

## 4. 找回并使用你的记忆
用首页搜索框查找收藏，或按来源、标签筛选和文件夹浏览。在对话页，可以围绕已保存的记忆提问，例如：「我收藏的内容里，有哪些提高阅读效率的方法？」

这篇指南可以从记忆列表中移除，以后仍能在「设置 → 使用指南」阅读。
''';

const _enBody = '''
Memora helps you collect useful content, turn it into memories, and find it when you need it.

## 1. Sign in to use AI
Tap the avatar beside the home search field to open your account and sign in. Signing in gives access to cloud sync and AI, subject to the allowance shown in your account. When an update is available, a download button replaces the avatar. Your account remains accessible in Settings.

You can start with local collection and reading. After signing in, you can choose your preferred models in Settings → AI Models.

## 2. Add your first item
Tap “+” on the home page, paste an article link, and save it. On Android, you can also share links from other apps to Memora or import supported local files from the add page.

## 3. Turn content into a memory
Use AI processing to organize the content into an overview, key points, and a conclusion. Check progress in the Inbox. If processing fails, read the error, resolve the issue, and retry.

Open the finished memory card to read it. Add your own notes and organize content with tags and folders.

## 4. Find and use your memories
Search from the home page or browse by source, tag filters, and folders. In Chat, ask questions about your saved memories, such as “What reading tips are in my collection?”

You can remove this guide from the memory list and read it again in Settings → User guide.
''';

class UserGuideCard extends ConsumerWidget {
  const UserGuideCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final zh = ref.watch(stringsProvider).isChinese;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: GlassCard(
        borderRadius: 22,
        child: Material(
          color: Colors.transparent,
          child: ListTile(
            key: const ValueKey('user-guide-card'),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
            ),
            leading: Icon(
              Icons.menu_book_outlined,
              color: theme.colorScheme.primary,
            ),
            title: Text(
              userGuideTitle(zh),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              zh
                  ? '内置记忆 · 收藏、整理与提问'
                  : 'Built-in memory · Collect, organize, and ask',
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.push(AppRoutes.userGuide),
          ),
        ),
      ),
    );
  }
}

class UserGuideScreen extends ConsumerWidget {
  const UserGuideScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final visible =
        ref.watch(userGuideVisibilityProvider).asData?.value == true;
    return Scaffold(
      appBar: AppBar(
        title: Text(userGuideLabel(s.isChinese)),
        actions: [
          if (visible)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: GlassButton(
                iconOnly: true,
                dimension: 38,
                material: GlassMaterial.clear,
                tooltip: s.delete,
                onPressed: () async {
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text(
                        s.isChinese ? '移除使用指南？' : 'Remove user guide?',
                      ),
                      content: Text(
                        s.isChinese
                            ? '以后仍可在设置中阅读。'
                            : 'You can still read it in Settings.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: Text(s.cancel),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: Text(s.delete),
                        ),
                      ],
                    ),
                  );
                  if (confirmed != true || !context.mounted) return;
                  try {
                    await ref.read(dismissUserGuideProvider)();
                    ref.invalidate(userGuideVisibilityProvider);
                    if (context.mounted) context.pop();
                  } catch (error) {
                    if (context.mounted) {
                      showAppSnackBar(
                        context,
                        message: '${s.saveFailed}: $error',
                      );
                    }
                  }
                },
                child: const Icon(Icons.delete_outline_rounded, size: 19),
              ),
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: GlassCard(
              borderRadius: 24,
              padding: const EdgeInsets.all(20),
              child: MarkdownBody(
                selectable: true,
                data:
                    '# ${userGuideTitle(s.isChinese)}\n\n${s.isChinese ? _zhBody : _enBody}',
              ),
            ),
          ),
        ),
      ),
    );
  }
}
