# 当前实现基线

核对日期：2026-09-07。本地 `pubspec.yaml` 为 `2.2.2+20202`，Dart 约束为 `^3.11.1`，发布 CI 固定 Flutter `3.41.4`。这些是本地代码信息，不是线上版本声明。

## 能力与源码依据

| 能力 | 当前实现与限制 | 源码入口（相对仓库根目录） |
|---|---|---|
| 来源与收集 | 9 类网页来源加 local，共 10 个枚举值；URL、Android 分享、本地文件入口 | `lib/data/models/source_platform.dart` |
| 知识化 | metadata → content → summary → tags → folder；阶段状态持久化，正文缓存不写入 notes | `lib/data/services/processing_pipeline.dart` |
| 队列恢复 | 前台恢复及 Hosted gateway 就绪时唤醒队列；显式重试通过 prepareRetry 处理失败绑定 | `lib/shared/widgets/processing_queue_host.dart`、`lib/data/services/processing_pipeline.dart` |
| 文件夹整理 | Hosted v4 写 suggestedFolderId 待确认；BYOK 可直接归类或创建文件夹 | `lib/data/services/processing_pipeline.dart` |
| 本地检索 | 本地向量索引与关键词降级，默认以记忆卡片为检索单元 | `lib/data/services/retrieval_service.dart` |
| 对话 | BYOK RAG；Hosted durable run、SSE、恢复和设备工具；聊天记录有本地持久化 | `lib/data/services/rag_conversation_service.dart`、`lib/data/services/hosted_agent_service.dart` |
| Hosted 协议 | 聊天请求 v4、memora.chat@2；模型、工具、Skills 与文件能力依赖 /ai/capabilities 校验 | `lib/data/services/hosted_ai_capabilities.dart` |
| 本地导入 | TXT/MD/PDF 和图片入口已有；PDF 使用 pdfrx，Web 有限制，无文本 PDF 会提示失败 | `lib/features/add_passage/add_passage_screen.dart`、`lib/data/services/pdf_content_extractor.dart` |
| 聊天附件 | 支持视觉的聊天模型可接收原图。托管模式按后端工具能力读取 PDF、DOCX、XLSX，未启用托管 PDF 阅读时在设备端提取文字；文本文件在设备端提取 | `lib/data/services/chat_attachment_service.dart`、`lib/data/services/chat_attachment_pipeline.dart` |
| 托管聊天思考 | Admin 按对话模型保存固定思考设置 | 后端 Admin 的对话供应商卡片 |
| 同步 | 邮箱登录、outbox、sync v3、shadow、三方合并与冲突处理；索引仍在本地 | `lib/data/services/sync_service.dart` |
| 备份 | Hive 手写适配器、JSON 备份恢复；完整备份含 provider Key | `lib/data/services/backup_service.dart` |
| 交付 | CI 分析、全量测试、签名 APK、GitHub Release、国内下载激活、Landing 部署 | `.github/workflows/release.yml`、`tools/verify_release.dart` |

## 数据边界

- 核心知识库在设备本地；可选同步经 HTTPS 发送实体，当前不是端到端加密，服务端能够处理同步内容。
- BYOK 向用户配置的供应商发送所需内容；Hosted 经 Memora 后端。Embedding 使用用户配置的服务，缺失时降级为关键词检索。
- Provider Key 不进入账号同步；完整 JSON 备份含 Key，不能直接当作可公开分享的知识包。
- Hosted v4 请求包含私有历史证据或本次文本、文件、图片附件时，请求构造关闭 web_search。其他工具还受能力声明和会话设置限制。
- 聊天记录持久化不等同于跨会话长期记忆；文件选择入口不等同于所有模型、格式和平台均已验收。

## 验证范围与下一步

本轮核对本地源码、测试文件和 CI 配置，未执行 Flutter 测试，也未验证生产后端、Landing 内部实现或真实设备。

相关回归入口包括 `test/processing_queue_host_test.dart`、`test/processing_pipeline_test.dart`、`test/hosted_ai_capabilities_test.dart`、`test/local_file_import_test.dart`、`test/sync_protocol_test.dart`、`test/sync_conflict_service_test.dart`。测试文件存在不表示本轮运行通过。

后续应分别补充 Hosted 登录执行/恢复/取消、进程终止后的队列恢复、双设备同步冲突、附件真机流程以及 APK 安装升级记录。公网 health 不能替代这些验收。

Flutter 是本仓库；Landing 是独立 Git 工作区，主仓库保存 gitlink 且当前没有 `.gitmodules`；后端是生产 `/opt/memora-backend` 中的独立仓库。本地 scratchpad 副本不能替代生产事实。

[返回文档导航](README.md)
