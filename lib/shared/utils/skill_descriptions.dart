import 'locale_strings.dart';

/// Returns a user-facing description for a server-owned Pi Skill.
///
/// The catalog remains authoritative for names and the original English
/// description. Chinese builds translate the small, controlled set of Skills
/// currently exposed by the Memora Agent. Unknown future Skills get a safe
/// Chinese explanation instead of leaking an untranslated backend string.
String localizedSkillDescription(
  LocaleStrings s, {
  required String name,
  required String description,
}) {
  final normalizedDescription = description.trim();
  if (!s.isChinese || _containsChinese(normalizedDescription)) {
    return normalizedDescription;
  }

  switch (name.trim().toLowerCase()) {
    case 'office':
      return '使用专用工具读取和搜索本轮上传的 PDF、Word 与 Excel 文件。按问题定位页码或工作表，再选择性读取。此技能提供工作步骤，不控制工具权限；不包含文档编辑、生成或 OCR，托管模式需要联网。';
    case 'memora-assistant':
      return '结合可用的个人记忆上下文和工具回答记忆海问题，不虚构来源。';
    case 'web-research':
      return '在最新信息或外部证据有助于回答，或用户明确要求搜索时指导网页搜索。是否允许联网由联网开关控制。';
    default:
      return '由当前记忆海智能体提供的“$name”技能，具体能力以服务端配置为准。';
  }
}

bool _containsChinese(String value) =>
    RegExp(r'[\u3400-\u9fff]').hasMatch(value);
