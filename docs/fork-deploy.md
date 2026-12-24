# Augenste99/nps 发布与部署

## 在 GitHub 构建

正式发布包含各平台 NPS / NPC 命令行包、NPC SDK、飞牛 fnOS 客户端（amd64、arm64）、NPS Skill、`checksums.txt` 和两种多架构 Docker 镜像。暂不构建桌面 GUI、Android、npsctl 或配置示例包。Release 标题仅显示版本标签，正文自动列出上次正式版以来的更新。

先在 [Actions](https://github.com/Augenste99/nps/actions) 启用 Fork 的工作流。推送 `master` 只触发 CI，不直接替换线上程序。

| 目标 | 选择 master 并点击 Run workflow | 结果 |
| --- | --- | --- |
| 首次正式发布或跟进上游正式版 | [Fork sync and release](https://github.com/Augenste99/nps/actions/workflows/release.yml) | 不勾选为试编译。检查通过后再勾选发布运行，上传 GitHub Release、两份 GHCR 版本镜像和 `latest`。 |
| 同一版本继续改代码，只发镜像 | [Docker GHCR (master)](https://github.com/Augenste99/nps/actions/workflows/docker.yml) | 发布 `edge`、`sha-<提交前12位>`，不会覆盖正式版或发布 NPC 下载包。 |

正式发布使用 GitHub 自带令牌，需要仓库允许写入内容和 Packages。若分支或标签受保护，先确认发布流程符合规则。不要推送上游的标签。Fork 版本格式为 `v<上游基线>.<Fork 发布序号>`：例如首次正式版为 `v1.1.61.1`，同一上游基线再次发布为 `v1.1.61.2`；上游更新到 `v1.1.62` 后从 `v1.1.62.1` 开始。发布准备会复用失败重跑时同一提交上已经写入的第四段，不会重复加一。上游合并冲突会停止，不会自动覆盖本地改动。

仅在手动运行 `Fork sync and release` 时检查上游正式版，不定时同步。上游工作流和 `.github/fork` 不自动合入，需人工复核。首次发布后检查两个包的可见性，未登录拉取需要公开包。

**批量部署：** 历史码与普通 Linux 使用原版 Bash 模板，依赖 Fork 的 Releases。路由器请新建「路由器（OpenWrt）」类型的部署码。路由器独立模板 `web/controllers/deploy_router.sh` 按服务端当前发布的 `v{VERSION}` 和设备架构派生对应资产：K3（FanchmWrt `bcm53xx/generic` / `arm_cortex-a9`）下载 `linux_arm_v7_client.tar.gz`，RM2100（FanchmWrt `ramips/mt7621` / `mipsel_24kc`）下载 `linux_mipsle_client.tar.gz`，AX6S（FanchmWrt `mediatek/mt7622` / `aarch64_cortex-a53`）下载 `linux_arm64_client.tar.gz`。原厂 RM2100 2.0.23 继续使用 `/data` 分区和 `linux_mipsle_client.tar.gz`。先尝试 GitHub 直连，失败或校验不通过时依次回退 `gh-proxy.com`、`ghproxy.net`。脚本同时读取对应 Release 的 `checksums.txt`，校验压缩包 SHA-256、包内 `npc` 摘要和四段程序版本；不设置固定 19 MiB 上限，而是按实际包/二进制大小检查 `/tmp` 与目标分区剩余空间并保留 5 MiB。压缩包只暂存在 `/tmp`，`npc` 先流式校验再解压到目标分区的暂存目录；校验程序版本前先删除 `/tmp` 中的压缩包，避免原厂 RM2100 的 121 MiB 内存因 tmpfs 同时持有压缩包和程序触发 `SIGKILL`。请仅通过可信 HTTPS 面板运行部署命令，HTTP 不能保护部署码、下发脚本或配置。

### 路由器命令

支持 RM2100 原厂 2.0.23，以及运行 OpenWrt 或衍生固件的 K3 / RM2100 / AX6S。衍生固件（包括 Kwrt 25.12-SNAPSHOT、FanchmWrt）按板型、目标平台和架构匹配，不限定发行版本；依赖 `sh`、`curl`、`sha256sum`、`jsonfilter`、`procd`。面板只复制一条命令，结尾为 `| sh -s --`。以下参数直接追加在末尾；交互式 `attach` 从当前终端的 `/dev/tty` 读取输入，因此可通过 `curl | sh` 正常交互：

| 参数 | 行为 |
| --- | --- |
| 无或 `install` | 领取并启动一个实例。已有同码实例时不重复领取。 |
| `check` | 验证环境、下载和哈希，不领取。 |
| `add` | 使用同一码再领取一个客户端，消耗一次额度。不同码直接执行原命令即可。 |
| `attach` | 重装已有客户端：交互式按终端依次输入 `server`、`vkey`、`client-id`，VKey 可见。要求部署码有效，按顺序给三个参数可非交互执行。不调用领取接口。 |
| `attach bridge.example.com:8024 existing-vkey 27` | 明确的非交互形式，VKey 会出现在命令历史和进程参数中。该模式只直连 TCP 明文，默认 TLS 关闭，不查询或修改后台客户端。 |
| `uninstall` | 卸载当前部署码唯一匹配的实例；匹配多个时仅列出 ID。 |
| `uninstall 27` | 明确指定本机受管 ID 27，不删除其他实例和面板记录。 |

原厂目录 `/data/nps-router/<ID>`，OpenWrt 目录 `/usr/bin/nps-router/<ID>`。每个目录含程序 `npc`、直连启动参数 `run`、私有凭据 `key`、归属标记 `owner`。服务为 `/etc/init.d/npc-<ID>`。同版本可通过硬链接复用程序，升级时按实际路径独立替换。初装保留至少 5 MiB；内存和可用存储限制可运行的实例数。

**部署码过期、吊销或用尽后，脚本地址返回 HTTP 410，不再提供任何可执行脚本。** 不提供独立的免部署码卸载入口。请在部署码有效时完成安装、卸载或重装；过期后用新的有效码。此前 `npc-rm2100` 服务不会随服务器更新自动迁移；只有旧版时可先追加 `uninstall`，再运行有效的路由器命令。换码重新领取后旧记录仍留在后台。若已领取后本机安装失败，应先核对面板记录。脚本只在服务端通过短期回执确认连接后报告已上线，未确认时检查打印出的 Bridge 公网地址和端口映射。

`attach` 不查询后台客户端，只确认本机 procd 实例运行，最终在线状态看面板。默认只直连 TCP 明文，不自动推断 TLS 或指纹；需要 TLS 的客户端应使用正常领取模式或手动配置专用启动参数。只有有效部署码可以获取并执行 `attach` / `uninstall`，不会创建客户端或更改已有客户端的 VKey。已有同 ID 的本地目录或服务时要求先卸载，拒绝覆盖；卸载不会调用服务端删除接口。

首次安装与远程更新都使用 NPC 内置的 `Augenste99/nps` GitHub Release 资产；Docker `edge` 不提供更新包。更新需要 `/tmp` 解包空间和程序分区上的回滚副本、新文件空间。请逐个实例更新，更新期间不要卸载。原厂小分区可能无法容纳升级暂存文件。

## 新服务器

下面使用 Linux、Docker Compose v2 和独立数据目录。已有服务请先核对原挂载路径，勿直接切换到空目录。正式版使用 `latest` 或实际已发布的版本号；仅有测试镜像时改用 `edge`。

```bash
mkdir -p ~/nps/conf
cd ~/nps
curl -fSL https://raw.githubusercontent.com/Augenste99/nps/master/docker-compose.yml -o docker-compose.yml
export NPS_TAG=latest
docker compose pull nps
docker compose up -d --no-build nps
docker compose logs --tail=80 nps
```

首次启动在本机日志查看初始账号信息，勿公开日志。面板仅映射 `127.0.0.1:8081`，可在个人电脑执行 `ssh -L 18081:127.0.0.1:8081 用户名@服务器地址`，再打开 `http://127.0.0.1:18081`。远程批量部署应使用设备可达且证书可信的 HTTPS 面板，不能用本地回环地址生成远程安装命令。对外端口按需保留，注意端口冲突。

## 更新已有部署

在原 Compose 目录操作，保留原有 `/conf` 挂载、环境变量、端口和证书。旧 Compose 若仍指向上游镜像，请只将 `image` 改为 `ghcr.io/augenste99/nps:${NPS_TAG:-latest}`。以下备份示例仅适用于 `./conf:/conf`。先拉取成功，再停服务备份 SQLite 所在的整个目录。

```bash
export NPS_TAG=edge
docker compose pull nps && docker compose stop nps &&
  tar -czf "conf-$(date +%Y%m%d-%H%M%S).tar.gz" conf &&
  docker compose up -d --no-build nps
docker compose logs --tail=80 nps
```

备份有敏感配置，应限制访问并妥善保存。若停机后备份失败，先用 `docker compose start nps` 启动旧容器。用 `.env` 中的 `NPS_TAG=edge` 或实际版本号可持久指定镜像；终端已有同名环境变量时以终端为准。NPC 容器同理，更新原服务的 `image` 为 `ghcr.io/augenste99/npc:edge` 或正式版本，保留原连接配置。GitHub 发布不会自动重启服务器上的容器。
