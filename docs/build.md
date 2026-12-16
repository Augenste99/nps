# 构建发布

本项目包含服务端 `nps`、命令行客户端 `npc`、GUI 客户端、Docker 镜像和飞牛 fnOS NPC 客户端包。

## 环境要求

- Go 1.26.0（以根目录 `go.mod` 和 `cmd/npc/npc-gui/go.mod` 为准）
- Node.js 20+
- Yarn 1.22.22（GUI 前端）
- Wails v3.0.0-beta.12（GUI 客户端，需与 `cmd/npc/npc-gui/go.mod` 一致）
- Docker Buildx（Docker 多架构镜像）
- Python 3（飞牛 FPK 构建脚本）

## 本地构建

服务端：

```bash
go build ./cmd/nps
```

客户端：

```bash
go build ./cmd/npc
```

Makefile：

```bash
make build
make test
make lint
make ci
```

## 交叉编译

Linux amd64 服务端：

```bash
CGO_ENABLED=0 GOOS=linux GOARCH=amd64 \
  go build -ldflags "-s -w" ./cmd/nps
```

Windows amd64 客户端：

```bash
CGO_ENABLED=0 GOOS=windows GOARCH=amd64 \
  go build -ldflags "-s -w" ./cmd/npc
```

从 v1.1.50 起，SQLite 驱动只在 NPS 服务端入口注册，NPC 不再编译
`modernc.org/sqlite`。正式服务端架构为 Linux `amd64/386/armv5/armv6/armv7/arm64`、
FreeBSD `386/amd64/arm`、macOS `amd64/arm64` 和 Windows
`386/amd64/arm64`。Linux MIPS server 因 SQLite 驱动不支持而退出正式发布
矩阵；Linux MIPS `mips/mipsle/mips64/mips64le` NPC 继续发布，已部署的旧
MIPS 客户端仍可通过原 Bridge 协议连接新服务端。

提交前可执行 `bash scripts/check-release-targets.sh`，它会检查 NPC 没有重新
引入 SQLite 依赖，并使用与 Release 相同的主要架构组合交叉编译 `nps` 和
`npc`。

## GUI 客户端

前端依赖：

```bash
cd cmd/npc/npc-gui/frontend
corepack enable
corepack prepare yarn@1.22.22 --activate
yarn install --frozen-lockfile
yarn build
```

Wails 3 构建（Windows/macOS）：

```bash
cd cmd/npc/npc-gui
go install github.com/wailsapp/wails/v3/cmd/wails3@v3.0.0-beta.12
wails3 build --tags npcgui
```

`wails.json` 已配置为使用 Yarn。不要混用 npm 生成 `package-lock.json`。

Linux GUI 使用 Wails 3 的 GTK4/WebKitGTK 6 默认构建链，需要安装以下开发依赖：

```bash
sudo apt-get install build-essential libgtk-4-dev libwebkitgtk-6.0-dev \
  libsoup-3.0-dev libjavascriptcoregtk-6.0-dev \
  libayatana-appindicator3-dev librsvg2-dev patchelf pkg-config
cd cmd/npc/npc-gui
GOOS=linux GOARCH=amd64 wails3 build --tags npcgui
```

Linux GUI 构建需要 `CGO_ENABLED=1`。上表对应的是当前发布工作流使用的
GTK4/WebKitGTK 6 组合；不要同时安装或传入旧版 GTK3/WebKitGTK 4.1 构建参数。

## Docker 镜像

服务端：

```bash
docker build -f Dockerfile.nps -t nps .
```

客户端：

```bash
docker build -f Dockerfile.npc -t npc .
```

## GitHub Actions 发布

`.github/workflows/release.yml` 包含：

- 跨平台 `nps` / `npc` 二进制打包
- `config-examples.tar.gz` 配置示例包（不含运行数据、证书和私钥）
- Android APK 打包
- Docker 多架构镜像构建与推送
- NPC 飞牛 fnOS 原生 FPK（仅客户端；不含 NPS 服务端包）
- Windows/macOS/Linux GUI 客户端打包
- Release 附件上传

`.github/workflows/ci.yml` 在推送 `master` 或创建面向 `master` 的 Pull Request 时执行服务端/客户端构建、核心 Go 包测试，以及 GUI 前端的冻结依赖安装和构建，也可以手动触发。CI 只负责验证代码，不推送镜像、不创建 Release。文档站使用 `docs/package-lock.json` 与 `npm ci` 构建，确保 Pages 部署可复现；`.github/workflows/docs.yml` 只在推送 `v*` 正式标签时部署（另保留从标签手动重跑的入口）。

普通提交不发布镜像。`Docker GHCR (master)` 手动构建 `edge` 和 `sha-<提交前12位>`；
`Fork sync and release` 负责上游正式版、版本号镜像和 `latest`。发布构建固定使用 Go 1.26.10，
不用手动推标签或配置 Docker Hub 密码。更新器只比较 GitHub 正式版本号。详见[本 Fork 部署步骤](fork-deploy.md)。

### 飞牛 FPK

FPK 只打包 NPC 客户端，使用官方 `fnpack` 1.2.3 和固定 SHA-256 校验。构建脚本从 `conf/npc.conf` 释放完整模板，再把对应架构的静态 `npc` 放入 FPK；模板不会覆盖设备 `etc` 目录中的现有配置。

```bash
python3 tools/build-fnos.py --fnpack /path/to/fnpack-1.2.3-linux-amd64 --arch amd64
python3 tools/build-fnos.py --fnpack /path/to/fnpack-1.2.3-linux-amd64 --arch arm64
```

产物在 `dist/fnos/`，包含 FPK 和外层 SHA-256。流水线只发布这两个 NPC 包；飞牛和 Docker 均通过应用中心或镜像更新，不接受 NPS 服务端下发远程自更新。没有飞牛真机时，CI 只能验证包结构和脚本，不能替代安装、升级和原生向导验收。

GUI 构建由 Wails 3 调用 `wails.json` 中配置的 Yarn 前端流程：

```bash
wails3 build --tags npcgui
```

注意：`package.json` 和 `wails.json` 必须是无 BOM 的 UTF-8，否则 Yarn 或 Wails 在 CI 中可能报 `Invalid package.json` 或 JSON 解析失败。
