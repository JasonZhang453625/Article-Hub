# Memora 发布全自动化：GitHub Secrets 配置

## 生成 Actions 部署密钥对

在**本地开发机**生成一对专用 ed25519 密钥（不要覆盖现有 SSH 密钥）：

```bash
ssh-keygen -t ed25519 -f ~/.ssh/memora_actions -C "github-actions-deploy"
```

- 私钥：`~/.ssh/memora_actions` → 存入 GitHub Secrets（`APK_DEPLOY_SSH_KEY`）
- 公钥：`~/.ssh/memora_actions.pub` → 追加到服务器 `memora-deploy` 用户的 `~/.ssh/authorized_keys`

> **安全**：私钥只进 GitHub Secrets，永不提交仓库、永不写进服务器。公钥才进服务器。

## 服务器侧配置（memora-deploy 用户）

```bash
sudo -u memora-deploy mkdir -p ~memora-deploy/.ssh
sudo -u memora-deploy chmod 700 ~memora-deploy/.ssh
echo 'ssh-ed25519 AAAA...your-public-key...' | sudo -u memora-deploy tee -a ~memora-deploy/.ssh/authorized_keys >/dev/null
sudo -u memora-deploy chmod 600 ~memora-deploy/.ssh/authorized_keys
```

## GitHub Secrets 配置

两个仓库（`Article-Hub` 与 `Memora-Landing-Page`）都进入：

`Settings → Environments → production-download`（没有则新建）→ Add secret

| Secret | 值 |
|---|---|
| `APK_DEPLOY_HOST` | `<deploy-host>` |
| `APK_DEPLOY_PORT` | 部署 SSH 端口 |
| `APK_DEPLOY_USER` | `memora-deploy` |
| `APK_DEPLOY_SSH_KEY` | `~/.ssh/memora_actions` **私钥全文**（含 `-----BEGIN OPENSSH PRIVATE KEY-----`） |
| `APK_DEPLOY_KNOWN_HOSTS` | 服务器完整 known_hosts 行（见下方，需人工核验指纹） |

> `KEYSTORE_B64` / `KEY_PROPERTIES_B64` 已配置则保持不动。

## 验证密钥

```bash
# 本地：用 actions 私钥测试连接（已知主机后）
ssh -i ~/.ssh/memora_actions -o BatchMode=yes -o StrictHostKeyChecking=yes -p <端口> <deploy-user>@<deploy-host> 'echo ok'
```

## 演练和正式发布

- 修改工作流、依赖锁或 Android 构建配置会触发 `main` 演练。也可在 Actions 的 Release APK 页面选择 `main` 手动运行。演练并行运行全量测试、未签名 APK 构建和官网构建，使用一次性测试证书验证签名步骤，跳过生产签名、发布和部署。
- CI 使用 `flutter pub get --enforce-lockfile`。升级依赖时需先单独审核和提交对应的 `pubspec.lock`。发布工具默认排除锁文件。Gradle 依赖缓存只由默认分支写入，签名和部署任务不写构建缓存。
- 只有推送 `vMAJOR.MINOR.PATCH` 标签会走正式发布。标签提交必须属于 `main`，构建号为 `MAJOR * 10000 + MINOR * 100 + PATCH`，次版本与补丁范围均为 0 到 99。标签不要移动或复用。
- 签名任务只在构建和测试通过后使用生产密钥。它核对包名、版本及正式证书指纹。批准轮换签名密钥时，需同步审核 `deploy/sign-apk.sh` 的证书指纹和 Android 升级兼容性。
- 官网从独立仓库解析一个固定提交并提前构建。主仓库 `.gitmodules` 记录已有 gitlink 的检出元数据，官网部署版本仍以该次工作流解析出的提交为准。两条官网流程共享服务器上的同步锁。
- 管理员需预装 [服务器发布命令](APK_DISTRIBUTION_SERVER.md)。CI 分别记录准备、传输、验证、激活耗时。单次传输最多 6 分钟，最多 3 次尝试。中断后使用相同签名制品断点续传。
- 工作流条件不提供仓库级强制保护。管理员另行配置受保护分支、版本标签规则、生产环境部署来源与不可变发布。APK 与官网分设部署身份和凭据需同时更新两个仓库的环境配置。

## 发布和恢复

本机使用 `build-pipeline` 技能及 `dart run tools/release_pipeline.dart "type(scope): description"`。可追加 `--version=X.Y.Z` 指定版本。包装脚本为本机忽略文件。干净克隆请阅读 `tools/release.dart`，该脚本会提交、打标签并通过原子推送更新远端分支和标签。

1. 推送失败先核实本地和远端引用。确认远端没有该标签，且本地提交和标签正确后才重试原子推送。
2. 仅传输、激活或网站同步失败，优先在同一运行中重跑失败的作业。签名制品保留 7 天。已公开的附件必须摘要一致，禁止替换。如果需要修改代码、制品失效或旧版本已被后续版本取代，使用新的版本号。
3. 用 `dart run tools/verify_release.dart <version> --wait-ci` 验证，已完成的工作流可直接省略 `--wait-ci`。GitHub API 限流会导致检查无法通过，恢复后单独重跑验证。设备安装和升级另行确认。

[返回文档导航](README.md)
