import 'package:flutter/services.dart';

final _nameCharacter = RegExp(r'[A-Za-z0-9-]');
final _wordBeforeMention = RegExp(r'[A-Za-z0-9_@./\\%+\-]');

bool _startsMention(String text, int offset) =>
    offset == 0 || !_wordBeforeMention.hasMatch(text[offset - 1]);

class SkillMentionQuery {
  final int start;
  final int end;
  final String query;

  const SkillMentionQuery(this.start, this.end, this.query);

  static SkillMentionQuery? atCursor(TextEditingValue value) {
    final selection = value.selection;
    if (!selection.isValid ||
        !selection.isCollapsed ||
        selection.end > value.text.length ||
        (value.composing.isValid && !value.composing.isCollapsed)) {
      return null;
    }
    final cursor = selection.end;
    var start = cursor;
    while (start > 0 && _nameCharacter.hasMatch(value.text[start - 1])) {
      start--;
    }
    if (start == 0 || value.text[start - 1] != '@') return null;
    start--;
    if (!_startsMention(value.text, start)) return null;
    var end = cursor;
    while (end < value.text.length &&
        _nameCharacter.hasMatch(value.text[end])) {
      end++;
    }
    return SkillMentionQuery(
      start,
      end,
      value.text.substring(start + 1, cursor),
    );
  }
}

/// Only standalone mention tokens are candidates; email addresses stay text.
Set<String> skillMentionNames(String text) {
  final names = <String>{};
  for (final match in RegExp(r'@([A-Za-z0-9][A-Za-z0-9-]*)').allMatches(text)) {
    if (!_startsMention(text, match.start)) continue;
    if (match.end < text.length &&
        RegExp(r'[A-Za-z0-9_\-]').hasMatch(text[match.end])) {
      continue;
    }
    names.add(match.group(1)!.toLowerCase());
  }
  return names;
}

TextEditingValue insertSkillMention(TextEditingValue value, String name) {
  final mention = SkillMentionQuery.atCursor(value);
  final validSelection =
      value.selection.isValid && value.selection.end <= value.text.length;
  final start =
      mention?.start ??
      (validSelection ? value.selection.start : value.text.length);
  final end =
      mention?.end ??
      (validSelection ? value.selection.end : value.text.length);
  final prefix =
      mention == null &&
          start > 0 &&
          !RegExp(r'\s').hasMatch(value.text[start - 1])
      ? ' '
      : '';
  final insertion = '$prefix@$name ';
  // Keep a single separator when replacing a token in the middle of a draft.
  final tail = value.text.substring(end);
  final text =
      value.text.substring(0, start) +
      insertion +
      (tail.startsWith(' ') ? tail.substring(1) : tail);
  return TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: start + insertion.length),
  );
}
