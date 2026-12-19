# NPS 发版规范

本文是 NPS Pro 的正式发版清单。发版提交必须从 `master` 产生，开发分支
（如 `sqlite-dev`、`nps-lite`）在未完成评审和测试前不得直接打正式 tag。

## 版本号规则

- `lib/version/version.go` 的 `VERSION` 是上游正式版基线，必须与上游 tag
  `v{VERSION}` 一致，例如上游为 `v1.1.61` 时源码基线和 `CHANGELOG.md` 对照
  这个三段版本；不要再手写第四个版本段。
- Fork 正式 tag 使用 `v{VERSION}.N`，`N >= 1`。`lib/version/fork_release.go`
  的 `ForkVersion` 由 `.github/fork/prepare.sh` 在发布候选提交中写入完整
  四段版本；源码构建使用 `ProductVersion()`，正式构建和所有版本接口输出
  四段版本。首次发布为 `v1.1.61.1`，同一基线再用 `v1.1.61.2` 发布；
  新增上游基线 `1.1.62` 后从 `v1.1.62.1` 开始。
- 第四段按已有正式 Fork Release 的整数最大值递增；失败重跑时如果 HEAD
  已经写入的正是下一次候选版本且尚未发布，则复用该版本；正式发布后源码
  仍停留在旧第四段时下一次发布会继续递增。
  `prepare.sh` 核对上游标签、源码基线和既有 Fork 标签；发布阶段原子推送
  测试过的提交与对应四段标签。
- 不要复用或移动已发布 tag；回滚请用新的 Fork 发布序号。判新不使用上游
  标签的发布时间顺序，也不使用 GitHub `/releases/latest` 按发布日期或字符串
  排序的结果。

## 发版前必须同步的版本位置

| 位置 | 要求 |
| --- | --- |
| `lib/version/version.go` | `VERSION` 已更新 |
| `cmd/npc/npc-gui/wails.json` | `info.productVersion` 同步 |
| `cmd/npc/npc-gui/frontend/package.json` | `version` 同步 |
| `cmd/npc/npc-gui/build/darwin/Info.plist` | `CFBundleVersion` 与 `CFBundleShortVersionString` 同步 |
| `cmd/npc/npc-gui/build/windows/info.json` | `file_version` 与 `ProductVersion` 同步 |
| `cmd/npc/npc-gui/build/windows/wails.exe.manifest` | 程序集版本同步 |
| `cmd/npc/npc-gui/build/config.yml` | 源版本同步，避免下次生成资产时回退 |
| `gui/npc/AndroidManifest.xml` | `versionName` 同步，`versionCode` 单调递增 |
| `packaging/fnos/manifest` | `version` 同步；打包脚本仍会在构建时覆盖 |
| `cmd/npsctl/main.go` | 从 `lib/version` 读取，禁止另写常量 |
| `CHANGELOG.md` | 顶部存在上游基线 `## [x.y.z]` 段落；Fork 四段版本由发布工作流写入笔记 |
| `README.md` / `README_zh.md` | 标题版本号；「近期更新」只保留最近 3 个版本 |
| `docs/README.md` | 当前版本、文档口径与升级说明导航 |
| `docs/changelog.md` | 顶部新增本版本条目，并移除最老的一条（只保留最近 8 个版本） |
| `docs/changelog/index.md` | 仅里程碑版本变动时需要更新 |
| `docs/upgrade-x.y.z.md` | 新增本版本升级说明 |
| `docs/upgrade/index.md` | 版本索引表新增一行；影响面列写明是否涉及 Bridge、API、NPC 或 SQLite |
| `web/skills/nps/SKILL.md` | 版本号、SPDX 许可证与来源元数据同步 |

功能或行为变化时还要检查：

- `docs/api.md`：`/api/v1` 字段、权限或错误码有变化时。
- `docs/mcp.md`：MCP 工具、认证、会话或客户端配置有变化时。
- `docs/usage-guide.md`：面板菜单、按钮或操作流程有变化时。
- `docs/server/sqlite-storage.md`、`docs/upgrade-sqlite.md`：数据存储、迁移、备份、WAL、导出或回滚行为有变化时。
- `README*.md` 与 `docs/assets/screenshots/`：界面截图需要更新时。
- `web/skills/nps/SKILL.md` 和 `web/skills/nps/scripts/npc-help.sh`：CLI、Skill、NPC
  部署方式有变化时。
- 文档中的 Bridge 端口必须写明来自面板/API 的 `bridgeEndpoints`；只有明确
  说明“默认值”时才可提 `8024` / `8025`。
- MCP 文档必须明确 `type: "http"`、无状态会话、管理员/用户凭据矩阵，以及
  REST 与 MCP 审计都按当前账号范围过滤。

## 本地验证

在干净的发版工作区执行：

```bash
export GOPROXY=https://goproxy.cn,direct
go build ./...
bash scripts/check-release-targets.sh
go test ./...
go test -race ./bridge ./client ./cmd/npc ./cmd/nps \
  ./lib/config ./lib/conn ./lib/durablefile ./lib/file ./lib/fnos ./lib/install \
  ./lib/connectionlog ./lib/jsonlog ./server ./server/connection \
  ./lib/settings ./lib/store ./server/proxy ./server/tool ./server/usage ./web/...
node --test web/tests/*.test.cjs
```

涉及脚本时额外执行 `bash -n scripts/*.sh web/skills/nps/scripts/*.sh`；
有 `shellcheck` 时一并运行。涉及文档站点时执行 `docs` 目录下的构建命令。

## 数据迁移升级矩阵

修改 SQLite、JSON 网关、配置精简、迁移归档、菜单升级或 Docker 入口时，以下场景
必须全部验证，不能用单元测试代替真实启动烟测：

- 全新目录启动：只创建精简 `nps.conf`、`nps.db` 和可重建的 `nps.db.lock`，不生成
  `.json-gateway`、迁移报告或迁移归档；二次启动幂等，业务数据库摘要不变。
- `1.1.47`、`1.1.48` 旧 JSON 副本直接升级：正常启动完成归档、校验、迁移和清理；
  核对客户端、用户、隧道、Host、设置数量及引用完整性，再启动一次确认不重复迁移。
- `1.1.49`、`1.1.50`、`1.1.51` SQLite 副本升级：执行 schema 检查和设置兼容，不重复
  导入残留 JSON，不误删历史备份；核对旧账号、规则、证书和配额仍可用。
- 菜单升级：先识别真实服务程序和配置目录，停旧服务、备份、替换、启动并检查
  `/api/v1/` 版本；人为制造启动失败，确认旧程序与旧服务恢复。
- Docker/scratch：挂载完整 `/conf`，分别验证全新卷、旧 JSON 卷、已有 SQLite 卷和容器
  重启幂等；确认备份位于持久卷，日志能通过容器标准输出查看。
- 兼容性：至少使用发布历史中的一个旧 NPC（当前基线为 `1.1.48`）验证 Bridge 登录、
  MAIN/CHAN 数据通道和一条真实 TCP 转发；不把真实 VKey、Token、密码或私钥写入日志。

CLI 冒烟至少覆盖：

- `npsctl version` 与源码版本一致。
- `npsctl clients --limit 5` 输出 `rows` / `total`，不再返回 `data:null`。
- 无 Token 时返回凭据错误；错误 Token 时非零退出。
- `npsctl client get` 缺 id 时先报参数错误。
- `npsctl clients -h`、未知尾随参数、凭据冲突和非法 `--server` 均按预期处理。
- `npsctl mcp` 生成的片段包含 `type`，且不误导为 SSE。
- `bash -n web/skills/nps/scripts/npc-help.sh`，并检查帮助内容没有把默认
  端口写成所有部署的固定端口。

## 发版步骤

1. 确认当前分支为 `master`，工作区只包含本次发版改动。
2. 完成上面的版本位置、文档和本地验证。
3. 提交到 `master`，记录本次 Fork 修改；不要在源码或 tag 中手动指定第四段。
4. 推送 `master`，等 CI 通过。
5. 在 `master` 运行 `Fork sync and release`，先不勾选发布进行试编译。
6. 检查通过后再次运行并勾选发布。无需本地打标签。已发布版本不会被覆盖。
7. 同一版本的本地修改可以运行 `Docker GHCR (master)`。详见[部署说明](fork-deploy.md)。

## 发布资产检查

`Release` 至少应包含：

- `*_client.tar.gz`、`*_server.tar.gz`、`npc_sdk.tar.gz`、
  `config-examples.tar.gz`
- `npsctl_linux_amd64`、`npsctl_linux_arm64`、`npsctl_darwin_*`、
  `npsctl_windows_*.exe` 等各平台二进制
- `nps-skill.tar.gz`
- `android_client.apk`、fnOS `*.fpk`、GUI `*.zip`
- `checksums.txt`（覆盖 tar.gz、apk、zip、fpk 与 `npsctl_*`）

发布后用 `gh release view vX.Y.Z.N --json assets` 核对关键资产，并实际测试：

```bash
curl -fsSL https://github.com/Augenste99/nps/releases/download/v<版本号>/nps-skill.tar.gz | tar -tz
curl -fsSL https://github.com/Augenste99/nps/releases/download/v<版本号>/npsctl_linux_amd64 -o /tmp/npsctl
chmod +x /tmp/npsctl && /tmp/npsctl version
```

Docker 用户还要确认 `nps` / `npc` 的版本标签和 `latest` 指向新版本。

## 发布后文档检查

- GitHub 首页 README 标题显示新版本号。
- `docs/README.md`、`docs/changelog.md` 顶部为新版本；`docs/upgrade/index.md` 已列出该版本。
- Release Notes 包含上游来源、实际修改提交、Go 版本和 GHCR 镜像地址。
- 面板 `GET /api/v1/`（若设置了 `web_base_url`，需在前面添加该路径前缀）与
  `npsctl version` 一致。

## 常见失败

- `Tag ... already exists`：该四段 tag 已存在或不在当前发布候选提交上；
  不要移动旧 tag，下次发布会递增第四段。
- `Product base does not match vX.Y.Z`：`lib/version/version.go` 尚未跟随最新
  上游正式版；解决合并后重新运行 `Fork sync and release`。
- `Invalid fork release version`：`ForkVersion` 不符合 `X.Y.Z.N`，或旧候选
  文件损坏；检查 `lib/version/fork_release.go` 后重新运行发布工作流。
- 资产 404：检查 `build.assets.sh` 是否生成、`upload-artifact` 是否包含、
  `publish_release.files` 是否匹配；裸二进制需单列 `npsctl_*`。
- 跨架构构建失败：先运行 `bash scripts/check-release-targets.sh`。SQLite
  驱动不支持 Linux MIPS server；MIPS NPC 必须保持不依赖 SQLite，不要通过
  复制旧资产或伪造版本号绕过。
- Node.js 20 deprecation 警告目前不阻塞发布，但升级 action 版本时应一并处理。

## 红线

- 不在带有其他开发分支未提交改动的工作区直接切分支发版。
- 不把其他 Agent / 开发分支的未提交文件混入发版提交。
- 不用测试镜像覆盖正式版的版本号或 `latest`。
- 不移动、不删除已发布 tag；需要修复时递增版本重新发布。
