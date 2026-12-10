import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:markdown/markdown.dart' as md;

import '../../data/models/passage.dart';
import '../../data/models/chat_attachment.dart';
import '../../shared/providers/locale_provider.dart';
import '../../shared/utils/locale_strings.dart';
import 'chat_message.dart';
import 'chat_citation_chips.dart';
import 'chat_feedback.dart';
import 'chat_no_result.dart';
import 'chat_typing_indicator.dart';

class ChatBubble extends ConsumerWidget {
  final ChatMessage message;
  final Map<String, Article> articlesById;
  final ValueChanged<int> onFeedback;
  final ValueChanged<String> onCitationClick;
  final ValueChanged<String> onSuggestionTap;
  final ValueChanged<ChatMessage> onRetry;
  final Future<void> Function(ChatMessage) onSave;
  final VoidCallback onBrowseKnowledge;

  const ChatBubble({
    super.key,
    required this.message,
    required this.articlesById,
    required this.onFeedback,
    required this.onCitationClick,
    required this.onSuggestionTap,
    required this.onRetry,
    required this.onSave,
    required this.onBrowseKnowledge,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final s = ref.watch(stringsProvider);
    final isUser = message.role == MessageRole.user;

    if (message.isPending &&
        message.text.trim().isEmpty &&
        message.toolEvents.isEmpty) {
      // The in-flight answer is a real (persisted) message now. Show the
      // animated working label while the Agent thinks, before any tool call
      // or visible text has arrived.
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: _WorkingIndicator(
          toolEvents: message.toolEvents,
          thinkingLabel: s.chatWorkingThinking,
          retrievingLabel: s.chatWorkingRetrieving,
          boilingLabel: s.chatWorkingBoiling,
        ),
      );
    }

    if (message.isInterrupted && message.text.trim().isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 20,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      s.aiGenericError,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => onRetry(message),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(s.retry),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (isUser) {
      // User questions animate in as well: a quick fade + slight rise, so
      // sending a message doesn't snap it into place.
      return TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
        builder: (context, value, child) => Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, 10 * (1 - value)),
            child: child,
          ),
        ),
        child: Align(
          alignment: Alignment.centerRight,
          child: Container(
            margin: const EdgeInsets.only(bottom: 25),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.82,
            ),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary,
              borderRadius: BorderRadius.circular(
                18,
              ).copyWith(bottomRight: const Radius.circular(4)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (message.attachments.isNotEmpty) ...[
                  _ChatMessageAttachments(
                    attachments: message.attachments,
                    foregroundColor: theme.colorScheme.onPrimary,
                  ),
                  if (message.text.trim().isNotEmpty)
                    const SizedBox(height: 10),
                ],
                if (message.text.trim().isNotEmpty)
                  SelectableText(
                    message.text,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onPrimary,
                      fontSize: 16,
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    // Assistant answers render full-width (ChatGPT-style) with the text
    // column capped at a comfortable reading width and centered. The
    // AnimatedSize makes a streaming answer unfold like a waterfall — the
    // bubble height grows smoothly as tokens arrive, so text appears from
    // the top downward instead of popping in all at once. The viewport
    // itself never auto-scrolls; only the user's own scrolling moves it.
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (message.isPending && message.text.trim().isEmpty)
          _WorkingIndicator(
            toolEvents: message.toolEvents,
            thinkingLabel: s.chatWorkingThinking,
            retrievingLabel: s.chatWorkingRetrieving,
            boilingLabel: s.chatWorkingBoiling,
          ),
        if (message.toolEvents.isNotEmpty)
          _ToolCallList(events: message.toolEvents, s: s),
        MarkdownBody(
          data: message.text,
          selectable: true,
          extensionSet: md.ExtensionSet.gitHubFlavored,
          blockSyntaxes: const [_LatexBlockSyntax()],
          inlineSyntaxes: [_LatexInlineSyntax()],
          builders: {
            'pre': _CodeBlockBuilder(),
            'latexInline': _LatexInlineBuilder(),
          },
          styleSheet: MarkdownStyleSheet(
            blockSpacing: 18,
            pPadding: const EdgeInsets.only(bottom: 12),
            horizontalRuleDecoration: const BoxDecoration(),
            codeblockPadding: EdgeInsets.zero,
            codeblockDecoration: const BoxDecoration(),
            // Intrinsic columns opt Markdown tables into flutter_markdown's
            // dedicated horizontal viewport. Long AI-generated tables can
            // then scroll sideways without widening the whole conversation.
            tableColumnWidth: const IntrinsicColumnWidth(),
            tableScrollbarThumbVisibility: true,
            tablePadding: const EdgeInsets.only(top: 4, bottom: 10),
            tableBorder: TableBorder.all(
              color: theme.colorScheme.outlineVariant,
            ),
            tableCellsPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 10,
            ),
            tableCellsDecoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
            ),
            tableHead: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurface,
              fontWeight: FontWeight.w700,
              fontSize: 16,
            ),
            tableBody: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface,
              fontSize: 15,
              height: 1.35,
            ),
            p: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurface,
              fontSize: 17,
              height: 1.2,
            ),
            strong: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurface,
              fontWeight: FontWeight.w700,
              fontSize: 17,
              height: 1.2,
            ),
            em: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurface,
              fontStyle: FontStyle.italic,
              fontSize: 17,
              height: 1.2,
            ),
            code: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface,
              backgroundColor: theme.brightness == Brightness.dark
                  ? Colors.white.withValues(alpha: 0.08)
                  : const Color(0xFF10273F).withValues(alpha: 0.06),
              fontFamily: 'monospace',
              fontSize: 14,
            ),
            blockquote: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
              fontSize: 17,
              height: 1.2,
            ),
            blockquoteDecoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: theme.colorScheme.primary.withValues(alpha: 0.4),
                  width: 3,
                ),
              ),
            ),
            listBullet: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurface,
              fontSize: 17,
            ),
            h1: theme.textTheme.titleLarge?.copyWith(
              color: theme.colorScheme.onSurface,
            ),
            h2: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onSurface,
              fontSize: 19,
              height: 1.4,
            ),
            h3: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.onSurface,
              fontSize: 17,
              height: 1.4,
            ),
            a: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.primary,
              decoration: TextDecoration.underline,
              fontSize: 17,
              height: 1.2,
            ),
          ),
        ),
        if (message.isInterrupted) ...[
          const SizedBox(height: 12),
          _InterruptedAnswerNotice(
            message: message,
            onRetry: onRetry,
            label: s.aiGenericError,
            retryLabel: s.retry,
          ),
        ],
        if (message.articleIds.isNotEmpty) ...[
          const SizedBox(height: 12),
          CitationChips(
            articleIds: message.articleIds,
            articlesById: articlesById,
            onCitationClick: onCitationClick,
          ),
        ],
        if (message.webUrls.isNotEmpty) ...[
          const SizedBox(height: 8),
          WebCitationChips(urls: message.webUrls),
        ],
        if (message.isNoResult) ...[
          const SizedBox(height: 12),
          ChatNoResultActions(
            query: message.query ?? '',
            weakArticleIds: message.weakArticleIds,
            articlesById: articlesById,
            onSuggestionTap: onSuggestionTap,
            onBrowseKnowledge: onBrowseKnowledge,
            onCitationClick: onCitationClick,
          ),
        ],
        if (message.isPending && message.text.trim().isNotEmpty) ...[
          const SizedBox(height: 6),
          const ChatTypingIndicator(),
        ] else if (!message.isNoResult &&
            !message.isInterrupted &&
            message.text.trim().isNotEmpty) ...[
          const SizedBox(height: 10),
          ChatFeedbackRow(
            message: message,
            onFeedback: onFeedback,
            onRetry: onRetry,
            onSave: onSave,
            retryLabel: s.retry,
            saveTooltip: s.saveAnswerTooltip,
            saveSavingLabel: s.saveAnswerSaving,
          ),
        ],
      ],
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ClipRect(
            child: AnimatedSize(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}

class _ChatMessageAttachments extends StatelessWidget {
  final List<ChatAttachment> attachments;
  final Color foregroundColor;

  const _ChatMessageAttachments({
    required this.attachments,
    required this.foregroundColor,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: attachments
          .map(
            (attachment) => Container(
              key: ValueKey('chat-message-attachment-${attachment.id}'),
              constraints: const BoxConstraints(maxWidth: 220),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: foregroundColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: foregroundColor.withValues(alpha: 0.24),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    attachment.isImage
                        ? Icons.image_outlined
                        : Icons.description_outlined,
                    size: 18,
                    color: foregroundColor,
                  ),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      attachment.originalFileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(
                        context,
                      ).textTheme.labelMedium?.copyWith(color: foregroundColor),
                    ),
                  ),
                ],
              ),
            ),
          )
          .toList(growable: false),
    );
  }
}

class _CodeBlockBuilder extends MarkdownElementBuilder {
  @override
  bool isBlockElement() => true;

  @override
  Widget? visitText(md.Text text, TextStyle? preferredStyle) {
    // flutter_markdown 0.7.x keeps code text flowing through the inline
    // pipeline when a custom `pre` builder is registered. Returning a widget
    // (instead of null) consumes the text node so the inline stack drains and
    // parsing completes; the actual code content is read from the element in
    // visitElementAfterWithContext.
    return const SizedBox.shrink();
  }

  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    if (element.attributes['data-math'] == 'true') {
      return _LatexBlockView(formula: element.textContent.trim());
    }
    md.Element? codeElement;
    for (final child in element.children ?? const <md.Node>[]) {
      if (child is md.Element && child.tag == 'code') {
        codeElement = child;
        break;
      }
    }
    final code = _trimParserNewline(element.textContent);
    return _CodeBlock(
      language: _languageLabel(codeElement?.attributes['class']),
      code: code,
    );
  }

  static String _trimParserNewline(String value) {
    return value.endsWith('\n') ? value.substring(0, value.length - 1) : value;
  }

  static String _languageLabel(String? className) {
    final languageClass = className
        ?.split(' ')
        .map((value) => value.trim())
        .firstWhere((value) => value.startsWith('language-'), orElse: () => '');
    final language = languageClass?.replaceFirst('language-', '') ?? '';
    if (language.isEmpty) return 'TEXT';

    switch (language.toLowerCase()) {
      case 'csharp':
      case 'cs':
        return 'C#';
      case 'cpp':
      case 'c++':
        return 'C++';
      case 'javascript':
      case 'js':
        return 'JavaScript';
      case 'typescript':
      case 'ts':
        return 'TypeScript';
      default:
        return language.toUpperCase();
    }
  }
}

class _CodeBlock extends StatefulWidget {
  final String language;
  final String code;

  const _CodeBlock({required this.language, required this.code});

  @override
  State<_CodeBlock> createState() => _CodeBlockState();
}

class _CodeBlockState extends State<_CodeBlock> {
  var _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final colorScheme = theme.colorScheme;
    final surfaceColor = dark
        ? const Color(0xFF171E26)
        : const Color(0xFFF2F5F8);
    final headerColor = dark
        ? Colors.white.withValues(alpha: 0.045)
        : Colors.black.withValues(alpha: 0.032);
    final borderColor = dark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.075);
    final codeStyle = theme.textTheme.bodyMedium?.copyWith(
      color: colorScheme.onSurface,
      fontFamily: 'monospace',
      fontSize: 13.5,
      height: 1.55,
    );

    return Padding(
      // Reserve clean vertical margin inside flutter_markdown's pre container
      // so the rounded-rectangle code block renders cleanly with zero white box.
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 14),
      child: Container(
        key: const ValueKey('chat-code-block'),
        decoration: BoxDecoration(
          color: surfaceColor,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: borderColor, width: 0.9),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.20 : 0.04),
              blurRadius: 12,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: headerColor,
              padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
              child: Row(
                children: [
                  Text(
                    widget.language,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const Spacer(),
                  Tooltip(
                    message: _copied ? '已复制' : '复制代码',
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: _copy,
                        borderRadius: BorderRadius.circular(10),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            child: Icon(
                              _copied
                                  ? Icons.check_rounded
                                  : Icons.content_copy_rounded,
                              key: ValueKey(_copied),
                              size: 16,
                              color: _copied
                                  ? colorScheme.primary
                                  : colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Scrollbar(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                child: Text(widget.code, style: codeStyle, softWrap: false),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LatexBlockSyntax extends md.BlockSyntax {
  const _LatexBlockSyntax();

  static final _openingPattern = RegExp(r'^\s*(\$\$|\\\[)(.*)$');

  @override
  RegExp get pattern => _openingPattern;

  @override
  bool canParse(md.BlockParser parser) =>
      _openingPattern.hasMatch(parser.current.content);

  @override
  md.Node? parse(md.BlockParser parser) {
    final match = _openingPattern.firstMatch(parser.current.content);
    if (match == null) return null;

    final delimiter = match.group(1)!;
    final closeToken = delimiter == r'$$' ? r'$$' : r'\]';
    final rest = match.group(2) ?? '';
    parser.advance();

    // Single-line display math: $$ ... $$ or \[ ... \]
    final sameLineEnd = rest.lastIndexOf(closeToken);
    if (sameLineEnd >= 0) {
      final formula = rest.substring(0, sameLineEnd).trim();
      return md.Element('pre', [md.Text(formula)])
        ..attributes['data-math'] = 'true';
    }

    final buffer = StringBuffer();
    if (rest.trim().isNotEmpty) buffer.writeln(rest);

    while (!parser.isDone) {
      final line = parser.current.content;
      final endIdx = line.indexOf(closeToken);
      if (endIdx >= 0) {
        final before = line.substring(0, endIdx);
        if (before.trim().isNotEmpty) buffer.writeln(before);
        parser.advance();
        break;
      }
      buffer.writeln(line);
      parser.advance();
    }

    return md.Element('pre', [md.Text(buffer.toString().trim())])
      ..attributes['data-math'] = 'true';
  }
}

class _LatexInlineSyntax extends md.InlineSyntax {
  _LatexInlineSyntax()
      : super(
          r'\\\((.+?)\\\)|\$(?!\s)((?:[^\$\\\n]|\\.)+?)(?<!\s)\$',
        );

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final raw = (match.group(1) ?? match.group(2) ?? '').trim();
    if (raw.isEmpty) return false;
    // Skip currency-like numbers such as $100 or $12.50 unless LaTeX commands appear.
    if (match.group(2) != null &&
        RegExp(r'^\d+(?:[.,]\d+)?$').hasMatch(raw)) {
      return false;
    }
    parser.addNode(md.Element.text('latexInline', raw));
    return true;
  }
}

class _LatexBlockView extends StatelessWidget {
  final String formula;

  const _LatexBlockView({required this.formula});

  @override
  Widget build(BuildContext context) {
    if (formula.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final textStyle = theme.textTheme.bodyLarge?.copyWith(
      color: theme.colorScheme.onSurface,
      fontSize: 17,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Math.tex(
            formula,
            mathStyle: MathStyle.display,
            textStyle: textStyle,
            onErrorFallback: (_) => SelectableText(
              formula,
              style: textStyle?.copyWith(fontFamily: 'monospace', fontSize: 14),
            ),
          ),
        ),
      ),
    );
  }
}

class _LatexInlineBuilder extends MarkdownElementBuilder {
  @override
  Widget? visitText(md.Text text, TextStyle? preferredStyle) =>
      const SizedBox.shrink();

  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final formula = element.textContent.trim();
    if (formula.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final textStyle = (preferredStyle ?? parentStyle ?? theme.textTheme.bodyLarge)
        ?.copyWith(color: theme.colorScheme.onSurface);

    return Math.tex(
      formula,
      mathStyle: MathStyle.text,
      textStyle: textStyle,
      onErrorFallback: (_) => Text(
        '\$$formula\$',
        style: textStyle?.copyWith(fontFamily: 'monospace', fontSize: 14),
      ),
    );
  }
}

class _InterruptedAnswerNotice extends StatelessWidget {
  final ChatMessage message;
  final ValueChanged<ChatMessage> onRetry;
  final String label;
  final String retryLabel;

  const _InterruptedAnswerNotice({
    required this.message,
    required this.onRetry,
    required this.label,
    required this.retryLabel,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          TextButton.icon(
            onPressed: () => onRetry(message),
            icon: const Icon(Icons.refresh_rounded, size: 17),
            label: Text(retryLabel),
          ),
        ],
      ),
    );
  }
}

class _WorkingIndicator extends StatefulWidget {
  final List<String> toolEvents;
  final String thinkingLabel;
  final String retrievingLabel;
  final String boilingLabel;

  const _WorkingIndicator({
    required this.toolEvents,
    required this.thinkingLabel,
    required this.retrievingLabel,
    required this.boilingLabel,
  });

  @override
  State<_WorkingIndicator> createState() => _WorkingIndicatorState();
}

class _WorkingIndicatorState extends State<_WorkingIndicator> {
  static const _stepDuration = Duration(milliseconds: 260);
  static const _chineseThinkingLabels = <String>[
    '思考中',
    '分析中',
    '梳理中',
    '推理中',
    '探索中',
    '构思中',
    '核对中',
    '组织中',
  ];
  static const _englishThinkingLabels = <String>[
    'Thinking',
    'Analyzing',
    'Reasoning',
    'Exploring',
    'Planning',
    'Reviewing',
  ];

  Timer? _timer;
  int _labelIndex = 0;
  int _step = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(_stepDuration, (_) => _advanceAnimation());
  }

  @override
  void didUpdateWidget(covariant _WorkingIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.toolEvents != widget.toolEvents ||
        oldWidget.thinkingLabel != widget.thinkingLabel) {
      _labelIndex = 0;
      _step = 0;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _advanceAnimation() {
    if (!mounted) return;
    final labels = _labels;
    final label = labels[_labelIndex % labels.length];
    final characterCount = label.runes.length;
    final stepCount = characterCount + 3;
    setState(() {
      _step++;
      if (_step >= stepCount) {
        _step = 0;
        _labelIndex = (_labelIndex + 1) % labels.length;
      }
    });
  }

  List<String> get _labels {
    if (widget.toolEvents.isNotEmpty) {
      final hasCompletedTool = widget.toolEvents.any(
        (raw) => raw.contains('"state":"completed"'),
      );
      return [
        _withoutTrailingDots(
          hasCompletedTool ? widget.boilingLabel : widget.retrievingLabel,
        ),
      ];
    }

    final isChinese = RegExp(r'[\u3400-\u9fff]').hasMatch(widget.thinkingLabel);
    return isChinese ? _chineseThinkingLabels : _englishThinkingLabels;
  }

  String _withoutTrailingDots(String value) =>
      value.trim().replaceFirst(RegExp(r'[\s.\u2026]+$'), '');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final labels = _labels;
    final label = labels[_labelIndex % labels.length];
    final characters = label.runes
        .map((rune) => String.fromCharCode(rune))
        .toList(growable: false);
    final dotCount = (_step - characters.length + 1).clamp(0, 3);
    final mutedColor = colorScheme.onSurfaceVariant.withValues(alpha: 0.48);
    final activeColor = colorScheme.onSurface;
    final textStyle = theme.textTheme.bodySmall;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 10),
          Semantics(
            label: label,
            excludeSemantics: true,
            child: Text.rich(
              key: const ValueKey('chat-working-status-text'),
              TextSpan(
                children: [
                  for (var index = 0; index < characters.length; index++)
                    TextSpan(
                      text: characters[index],
                      style: textStyle?.copyWith(
                        color: _step == index ? activeColor : mutedColor,
                        fontWeight: _step == index
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  for (var index = 0; index < 3; index++)
                    TextSpan(
                      text: '.',
                      style: textStyle?.copyWith(
                        color: index < dotCount
                            ? activeColor
                            : Colors.transparent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ToolCallList extends StatelessWidget {
  final List<String> events;
  final LocaleStrings s;

  const _ToolCallList({required this.events, required this.s});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final rows = <Widget>[];
    for (final raw in events) {
      Map<String, dynamic> event;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is! Map<String, dynamic>) continue;
        event = decoded;
      } catch (_) {
        continue;
      }
      final tool = (event['tool'] ?? '').toString().trim();
      final state = (event['state'] ?? '').toString();
      if (tool.isEmpty || state.isEmpty) continue;

      final String line;
      final IconData icon;
      switch (state) {
        case 'started':
          icon = Icons.build_circle_outlined;
          final query = (event['query'] ?? '').toString().trim();
          line = tool == 'web_search'
              ? query.isEmpty
                    ? '🔎 ${s.chatToolSearching}'
                    : '🔎 ${s.chatToolSearching}: $query'
              : '🛠️ ${s.chatToolCalling}: $tool';
          break;
        case 'completed':
          icon = Icons.check_circle_outline;
          final sourceCount = event['sourceCount'];
          final sources = sourceCount is num && sourceCount > 0
              ? ' (${sourceCount.toInt()} ${s.chatToolSources})'
              : '';
          line = '✓ ${s.chatToolCompleted}: $tool$sources';
          break;
        case 'failed':
          icon = Icons.error_outline;
          line = '⚠️ ${s.chatToolFailed}: $tool';
          break;
        default:
          icon = Icons.settings_outlined;
          line = tool;
      }
      rows.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  icon,
                  size: 16,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  line,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (rows.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: rows,
      ),
    );
  }
}
