import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memora/shared/utils/skill_mentions.dart';

void main() {
  test('mentions exclude emails and deduplicate exact names', () {
    expect(
      skillMentionNames('请@office，使用 @writing 和 @Office。 mail@office.com'),
      {'office', 'writing'},
    );
    expect(
      skillMentionNames('mail@office.com https://x/@office @office_extra'),
      isEmpty,
    );
  });
  test(
    'completion replaces the entire token at the cursor and preserves surrounding text',
    () {
      final value = TextEditingValue(
        text: '请 @offce 读取文件',
        selection: const TextSelection.collapsed(offset: 6),
      );
      expect(SkillMentionQuery.atCursor(value)?.query, 'off');
      final completed = insertSkillMention(value, 'office');
      expect(completed.text, '请 @office 读取文件');
      expect(completed.selection.baseOffset, 10);
    },
  );
  test('composition and noncollapsed selections do not open the menu', () {
    expect(
      SkillMentionQuery.atCursor(
        const TextEditingValue(
          text: '@o',
          selection: TextSelection.collapsed(offset: 2),
          composing: TextRange(start: 1, end: 2),
        ),
      ),
      isNull,
    );
    expect(
      SkillMentionQuery.atCursor(
        const TextEditingValue(
          text: '@office',
          selection: TextSelection(baseOffset: 1, extentOffset: 5),
        ),
      ),
      isNull,
    );
  });
}
