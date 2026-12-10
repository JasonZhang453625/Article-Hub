import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/services/hosted_agent_service.dart';
import '../../shared/utils/locale_strings.dart';
import '../../shared/utils/skill_descriptions.dart';
import '../../shared/utils/skill_mentions.dart';

/// Anchors the Skill menu above the composer without moving the message list.
class ChatSkillTextField extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final LocaleStrings s;
  final Future<HostedAgentSkillCatalog> Function()? loadSkills;

  const ChatSkillTextField({
    super.key,
    required this.controller,
    required this.s,
    this.focusNode,
    this.loadSkills,
  });

  @override
  State<ChatSkillTextField> createState() => _ChatSkillTextFieldState();
}

class _ChatSkillTextFieldState extends State<ChatSkillTextField> {
  final _link = LayerLink();
  final _overlay = OverlayPortalController();
  late FocusNode _focus;
  HostedAgentSkillCatalog? _catalog;
  SkillMentionQuery? _mention;
  bool _loading = false;
  bool _failed = false;
  bool _dismissed = false;
  int _generation = 0;
  int _highlighted = 0;
  TextEditingValue? _lastValue;
  final _menuScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _focus = widget.focusNode ?? FocusNode();
    _focus.addListener(_refresh);
    widget.controller.addListener(_refresh);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refresh();
    });
  }

  @override
  void didUpdateWidget(ChatSkillTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_refresh);
      widget.controller.addListener(_refresh);
    }
    if (oldWidget.focusNode != widget.focusNode) {
      _focus.removeListener(_refresh);
      if (oldWidget.focusNode == null) _focus.dispose();
      _focus = widget.focusNode ?? FocusNode();
      _focus.addListener(_refresh);
    }
    if (oldWidget.loadSkills != widget.loadSkills) {
      _generation++;
      _catalog = null;
      _loading = false;
      _failed = false;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refresh();
    });
  }

  @override
  void dispose() {
    _generation++;
    widget.controller.removeListener(_refresh);
    _focus.removeListener(_refresh);
    if (widget.focusNode == null) _focus.dispose();
    _menuScroll.dispose();
    super.dispose();
  }

  List<HostedAgentSkill> get _matches {
    final query = _mention?.query.toLowerCase() ?? '';
    return _catalog?.skills
            .where((skill) => skill.name.toLowerCase().contains(query))
            .toList() ??
        [];
  }

  void _refresh() {
    final value = widget.controller.value;
    if (_lastValue != value) {
      _dismissed = false;
      _highlighted = 0;
      _lastValue = value;
    }
    setState(() => _mention = SkillMentionQuery.atCursor(value));
    final show =
        _focus.hasFocus &&
        _mention != null &&
        widget.loadSkills != null &&
        !_dismissed;
    if (show) {
      if (!_overlay.isShowing) _overlay.show();
      if (_catalog == null && !_loading && !_failed) _load();
    } else if (_overlay.isShowing) {
      _overlay.hide();
    }
  }

  Future<void> _load() async {
    final loader = widget.loadSkills;
    if (loader == null) return;
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final catalog = await loader();
      if (!mounted || generation != _generation) return;
      setState(() {
        _catalog = catalog;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  void _choose(HostedAgentSkill skill) {
    widget.controller.value = insertSkillMention(
      widget.controller.value,
      skill.name,
    );
    _focus.requestFocus();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!_overlay.isShowing || event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      _dismissed = true;
      _overlay.hide();
      return KeyEventResult.handled;
    }
    final matches = _matches;
    if (matches.isEmpty) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
        event.logicalKey == LogicalKeyboardKey.arrowUp) {
      setState(
        () => _highlighted =
            (_highlighted +
                (event.logicalKey == LogicalKeyboardKey.arrowDown ? 1 : -1)) %
            matches.length,
      );
      if (_menuScroll.hasClients) {
        _menuScroll.jumpTo(
          (_highlighted * 64.0).clamp(0, _menuScroll.position.maxScrollExtent),
        );
      }
      return KeyEventResult.handled;
    }
    if ((event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.tab) &&
        !HardwareKeyboard.instance.isShiftPressed) {
      _choose(matches[_highlighted.clamp(0, matches.length - 1)]);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _menu(double width) {
    final theme = Theme.of(context);
    final matches = _matches;
    return Positioned(
      width: width,
      child: CompositedTransformFollower(
        link: _link,
        showWhenUnlinked: false,
        targetAnchor: Alignment.topLeft,
        followerAnchor: Alignment.bottomLeft,
        offset: const Offset(0, -8),
        child: TextFieldTapRegion(
          child: Material(
            key: const ValueKey('chat-skill-mention-menu'),
            elevation: 8,
            color: theme.colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: math.min(
                  240,
                  MediaQuery.sizeOf(context).height * 0.3,
                ),
              ),
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(
                        child: SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    )
                  : _failed
                  ? TextButton(
                      key: const ValueKey('chat-skill-mention-retry'),
                      onPressed: _load,
                      child: Text(
                        '${widget.s.chatSkillsLoadFailed} · ${widget.s.retry}',
                      ),
                    )
                  : matches.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        widget.s.isChinese ? '没有匹配的技能' : 'No matching skills',
                      ),
                    )
                  : ListView.builder(
                      controller: _menuScroll,
                      shrinkWrap: true,
                      padding: EdgeInsets.zero,
                      itemCount: matches.length,
                      itemBuilder: (context, index) {
                        final skill = matches[index];
                        return SizedBox(
                          height: 64,
                          child: ListTile(
                            key: ValueKey('chat-skill-mention-${skill.name}'),
                            selected: index == _highlighted,
                            title: Text(
                              skill.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              localizedSkillDescription(
                                widget.s,
                                name: skill.name,
                                description: skill.description,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall,
                            ),
                            onTap: () => _choose(skill),
                          ),
                        );
                      },
                    ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => OverlayPortal(
      controller: _overlay,
      overlayChildBuilder: (_) => _menu(constraints.maxWidth),
      child: CompositedTransformTarget(
        link: _link,
        child: Focus(
          onKeyEvent: _onKey,
          child: TextField(
            key: const ValueKey('chat-input-field'),
            controller: widget.controller,
            focusNode: _focus,
            minLines: 1,
            maxLines: 5,
            keyboardType: TextInputType.multiline,
            decoration: InputDecoration(
              hintText: widget.s.askHint,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
              errorBorder: InputBorder.none,
              focusedErrorBorder: InputBorder.none,
              filled: false,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 18,
                vertical: 12,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
