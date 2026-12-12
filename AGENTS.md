# 记忆海项目协作说明

## 项目与文档入口

记忆海（Memora）以本地知识库为核心，账号同步与托管 AI 为可选能力。Android 是主要交付平台，其他平台的插件支持和验收范围需按功能确认。

| 组件 | 源码与职责 | 对外入口 |
|---|---|---|
| Flutter 客户端 | 本仓库；收集、知识化、Hive 存储、检索、对话、账号与同步客户端 | Android 应用 |
| 官网 | `landing-page/` 中的独立 Astro 仓库 | `https://memora.wang` |
| 后端 | 生产 `/opt/memora-backend` 中的独立 TypeScript/Fastify 仓库；认证、同步、托管 AI、配额与管理后台 | `https://api.memora.wang`，接口文档 `/docs`，管理后台 `/admin` |
| 发布链路 | `.github/workflows/release.yml`、`tools/`、`deploy/`；构建签名 APK、发布双源下载并部署官网 | GitHub Release 与国内下载源 |

`landing-page/` 在主仓库中是 gitlink，当前没有 `.gitmodules`，应在其目录内操作独立仓库。发布 CI 会单独检出 `JasonZhang453625/Memora-Landing-Page`，不能把主仓库中的指针当作实际部署版本。

- [文档导航](docs/README.md)：按用途查找文档。
- [当前实现基线](docs/CURRENT_STATUS.md)：能力、源码入口与验证范围。
- [产品需求](docs/PRD.md)与[路线图](docs/ROADMAP.md)：区分需求、历史规划和已实现能力。
- [同步交接说明](docs/SERVER_AUTH_SYNC_AGENT_PROMPT.md)与[客户端工具契约](docs/MEMORA_PI_CLIENT_TOOLS.md)：接口修改时结合当前源码核对。

## 工作方式

- 根据任务范围定位相关代码，优先做有证据支持的最小修改，避免附带重构、额外规则或无依据的重试逻辑。
- 修改前后检查相关仓库的 Git 状态，保留已有的无关修改。提交时只暂存本次文件；不要用整库暂存、重置或批量覆盖混入其他工作。
- 删除文件或目录时不要直接硬删（如 `Remove-Item -Recurse`、`rm -rf`）；先移入隔离区（例如 `scratchpad/_trash/`）或系统回收站，确认无误后再清理。
- 只检查本次涉及的组件，不要求每次任务都连接服务器、检查数据库或执行完整发布流程。
- 按改动选择验证：文档检查链接和差异；行为修复补必要的回归测试；涉及界面、设备或网络恢复时验证对应流程。已有检查通过后，不无故重复或扩大测试。
- 报告说明实际修改、检查结果和未验证范围。源码或测试通过、部署可达、真实账号或设备验收是不同证据；`/health` 成功不能证明 Agent、下载或双设备同步正常。

## 常用命令

```powershell
flutter pub get                         # 安装依赖
flutter run                             # 在设备或模拟器运行
flutter run -d edge                     # 浏览器调试，部分插件功能受限
flutter test test/processing_queue_test.dart  # 定向测试示例
flutter analyze                         # 静态分析
flutter test                            # 全量测试
flutter build apk --debug               # 本地调试包
```

测试集中在 `test/`，按本次修改查找相关测试文件，不在本文维护固定测试数量或完整清单。官网在 `landing-page/` 内使用 `npm ci`、`npm run dev`、`npm run build`。

## 客户端结构与关键行为

- 状态管理使用 Riverpod，路由使用 `go_router`；功能界面位于 `lib/features/`，模型、仓库和服务位于 `lib/data/`，共享状态与组件位于 `lib/shared/`。
- `lib/config/backend_config.dart` 默认使用 `https://api.memora.wang`，可通过 `--dart-define=MEMORA_API_BASE_URL=...` 覆盖。
- 来源枚举在 `lib/data/models/source_platform.dart`，目前为 9 类网页来源加本地来源；来源识别不代表每个平台都能稳定提取正文。
- AI 能力统一经由 Memora 后端托管提供，客户端不再支持本地 BYOK 或第三方 API Key 配置；用户仅在「设置 → AI 模型」中选择后端提供的对话、摘要与识图模型。当前托管聊天请求为协议 v4、`memora.chat@2`，使用持久化 `/ai/runs` 与 SSE 恢复。模型、工具和附件能力以 `/ai/capabilities` 及客户端校验为准，优先于模型名称推断。
- 同步协议为 v3，与聊天协议版本分开。本地修改进入持久化发送队列（outbox），通过服务端版本和客户端基线副本（shadow）处理冲突。同步经 HTTPS 传输，当前不是端到端加密。
- 客户端不再存储第三方 Provider API Key（`SyncPayloadPolicy` 保留对历史遗留密钥字段的防御性过滤）；向量索引是本地可重建数据，不进入核心备份。

### 存储兼容

Hive 使用手写 `TypeAdapter`。已有类型编号和字段编号保持稳定；新增字段同时更新 `read()`、`write()` 和字段计数，读取时兼容旧数据缺失字段并提供适当默认值，不为适配器引入代码生成。

| 类型 | 类型编号 | 说明 |
|---|---|---|
| `Article` | 0 | 模型定义在 `lib/data/models/passage.dart`，保留历史文件名 |
| `SourcePlatform` | 1 | 使用 `toStoredValue()` / `fromStoredValue()` 的显式整数映射，不能用 `.index` 代替 |
| `AppSettings` | 2 | 应用设置 |
| `FilterGroup` | 3 | 筛选组 |
| `Folder` | 4 | 文件夹 |
| `IndexRecord` | 6 | 定义在 `lib/data/services/index_service.dart`，索引箱名为 `vector_index` |

这不是全部适配器清单。新增类型时检查现有注册，避免编号冲突。

文章箱名为 `passages`，常量在 `HiveArticleRepository.boxName`（`lib/data/repositories/passage_repository.dart`）；业务代码通过仓库访问。`Article.copyWith` 用 `Article.clearValue` 区分“不修改”和“清空”，清空可空字段时传入该值。

### 路由与处理恢复

- 记忆、阅读和详情路由都有 `:id` 路径参数，也可通过 `state.extra` 传入 `Article`；`ArticleResolver` 负责对象解析和按 ID 查询回退。
- 知识化依次处理元数据、正文、记忆、标签和文件夹，阶段状态写入 Hive。进程中断后可恢复已持久化状态，但未完成请求或内存缓存不会保留；正文缓存丢失后可能重新提取。
- `_contentCache` 仅作临时正文缓存，不把抓取正文写入用户备注 `notes`。
- `ProcessingQueueHost` 在前台恢复和托管能力就绪时唤醒队列；重试应保留队列串行调度，并通过 `ProcessingPipeline.prepareRetry()` 处理失败的托管任务绑定。
- 托管 v4 文件夹任务写入 `suggestedFolderId` 待用户确认。

## 后端与跨组件修改

服务器连接信息保存在本机忽略文件 `.codex/access.local.md`，需要远程操作时读取。使用其中的 SSH 目标与身份，探测采用 `BatchMode=yes`，保留严格主机密钥校验；连接信息和密钥不写入项目文档。

后端变更先核对相关源码、Git 状态和运行版本，按需使用隔离副本开发。部署前读取当前部署脚本及相关 Compose 配置，只更新本次涉及的服务，保留生产配置、证书、数据库卷、备份和其他未提交修改。部署需在用户授权范围内执行，已有授权无需重复询问。

数据库结构变更使用 Prisma 迁移；涉及生产数据时准备与变更相称的备份和回滚方案。不要用手工改生产表替代结构迁移。

接口变更同步更新受影响的客户端、后端和测试；若新客户端依赖后端新能力，先部署兼容的后端。验证范围按修改选择，后端测试与构建不能替代真实账号和设备验收。

## 发布

明确要求生产发布时，使用本机 `build-pipeline` 技能：

```powershell
dart run tools/release_pipeline.dart "type(scope): 修改说明"
```

该脚本及 `.agents/skills/build-pipeline/` 为本机忽略文件。干净克隆中以受跟踪的 `tools/release.dart`、工作流和[发布说明](docs/RELEASE_AUTOMATION_SETUP.md)为准；发布脚本会修改版本、提交、打标签并可能推送，不是只读检查。

正式 APK 由 CI 运行分析、全量测试和签名构建，再发布 GitHub Release、激活国内下载并部署官网。本地调试包不能替代正式发布。

版本格式为 `主版本.次版本.补丁版本+构建号`，构建号计算为 `主版本 * 10000 + 次版本 * 100 + 补丁版本`，次版本与补丁版本在 `0..99` 内。已发布标签不删除、不移动、不复用，修复使用新版本。

发布后使用 `dart run tools/verify_release.dart <版本号> --wait-ci` 核对发布链路，设备安装与升级另行验收。下载契约变化时一并核对工作流、`deploy/memora-publish-apk`、验证脚本及官网入口，详见 [APK 下载契约](docs/APK_DISTRIBUTION_SERVER.md)。

## 凭据

密钥、密码、令牌、连接串和带凭据的完整命令不得进入代码、文档、日志、聊天或记忆。使用已配置的认证方式，不打印凭据；发现泄露时撤销或轮换，不继续保存传播。
