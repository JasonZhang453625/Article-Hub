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

## 服务器端脚本安装

服务器 agent 需把主仓库 `deploy/memora-deploy-landing` 装为命令：

```bash
sudo install -m 0755 deploy/memora-deploy-landing /usr/local/bin/memora-deploy-landing
```

此脚本用于相应的独立 Landing 部署流程；使用前核对该仓库工作流和服务器配置。当前 App release.yml 会独立 checkout Landing 仓库，构建后同步 dist 到 /opt/memora-landing，不依赖主仓库 gitlink 对应的提交。

## 发布与验证

配置好的本机工作区使用 `build-pipeline` 技能及 `dart run tools/release_pipeline.dart "type(scope): description"`。包装脚本与技能是机器本地忽略文件；干净 clone 应先阅读受跟踪的 `tools/release.dart`，该工具会修改版本、提交、打标签并可能推送，不能作为只读检查执行。

CI 由新版本的 `vMAJOR.MINOR.PATCH` 标签触发，负责分析、全量测试、签名构建、GitHub Release、国内下载激活及 Landing 部署。不要复用已发布标签。Android build number 为 `MAJOR * 10000 + MINOR * 100 + PATCH`，minor 和 patch 均在 0–99 内。

发布后执行 `dart run tools/verify_release.dart <version> --wait-ci`；下载契约见 [APK 文档](APK_DISTRIBUTION_SERVER.md)。验证通过后另行记录真实设备安装/升级结果。

服务器路由从机器本地 `.codex/access.local.md` 获取；本页只保留占位符。这里只更新说明，不表示环境已配置或发布已执行。

[返回文档导航](README.md)