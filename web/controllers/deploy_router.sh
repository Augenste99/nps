#!/bin/sh
# Keep the invocation last: a truncated download must not start installation.
set -eu
main() {
  umask 077
  export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
  claim_url="__CLAIM_URL__"
  package=https://www.52o.xyz/npc/linux_mipsle_client.tar.gz
  pkgsha=59d3f181351d1a7918cdab8c858291910553d0f64a22631f768c2107e136fb8c
  binsha=0ccf9e596b787ddce8a586b0ad63f54794ad5e5e73b6a4eaed155492cb0dc7c3
  fail() { printf '[错误] %s\n' "$*" >&2; exit 1; }
  hash() { sha256sum "$1" | awk 'NR==1 {print $1}'; }
  space() {
    avail=$(df -k "$1" | awk 'END {print $(NF-2)}')
    case "$avail" in ''|*[!0-9]*) fail "无法读取 $1 可用空间" ;; esac
    [ "$avail" -ge "$2" ] || fail "$1 可用 $avail KiB，需要 $2 KiB"
  }
  mode=${1:-install}
  case "$mode" in check|install|uninstall) ;; *) fail '用法：sh -s -- [check|install|uninstall]' ;; esac
  [ "$mode" = uninstall ] || [ -n "$claim_url" ] || fail '此地址仅用于卸载'
  [ "$#" -le 1 ] || fail '参数过多'
  [ "$(id -u)" = 0 ] || fail '请使用 root'
  [ "$(uname -s)" = Linux ] || fail '仅支持 Linux'
  for tool in awk grep sha256sum rm rmdir cat mkdir; do
    command -v "$tool" >/dev/null 2>&1 || fail "缺少 $tool"
  done
  grep -Fxq "DISTRIB_ARCH='mipsel_24kc'" /etc/openwrt_release &&
    grep -Fxq "DISTRIB_TARGET='ramips/mt7621'" /etc/openwrt_release || fail '架构不匹配'
  rom=/usr/share/xiaoqiang/xiaoqiang_version
  if [ -r "$rom" ] && grep -Fq "option HARDWARE 'RM2100'" "$rom"; then
    grep -Fq "option ROM '2.0.23'" "$rom" || fail '仅适配原厂 2.0.23'
    dir=/data
    mp=/data
  elif grep -Fxq 'xiaomi,redmi-router-ac2100' /tmp/sysinfo/board_name &&
       grep -Fxq "DISTRIB_RELEASE='25.12.6'" /etc/openwrt_release; then
    dir=/usr/bin
    mp=/
  else
    fail '仅适配 RM2100 原厂 2.0.23 和 OpenWrt 25.12.6'
  fi
  [ -d "$dir" ] && [ ! -L "$dir" ] && [ -w "$dir" ] || fail '目标目录不可写'
  awk -v m="$mp" '$2 == m { ok = ($3 == "ubifs" || $3 == "overlay") &&
    $4 ~ /(^|,)rw(,|$)/ && $4 !~ /(^|,)noexec(,|$)/ } END { exit !ok }' /proc/mounts ||
    fail '目标分区未正常挂载或不可执行'
  target=$dir/npc
  owner=$target.rm2100-owner
  config=$dir/npc.rm2100.conf
  service=/etc/init.d/npc-rm2100
  lock=/tmp/npc-rm2100.lock
  echo "[信息] NPC 1.1.61 / MIPSLE，目标 $target"
  work=
  stage=
  committed=0
  created_service=0
  created_config=0
  created_binary=0
  created_owner=0
  cleanup() {
    set +e
    if [ "$committed" = 0 ]; then
      if [ "$created_service" = 1 ]; then
        "$service" stop >/dev/null 2>&1
        "$service" disable >/dev/null 2>&1
        rm -f "$service"
      fi
      [ "$created_config" = 0 ] || rm -f "$config"
      [ "$created_binary" = 0 ] || rm -f "$target"
      [ "$created_owner" = 0 ] || rm -f "$owner"
    fi
    if [ -n "$stage" ]; then
      rm -f "$stage/npc" "$stage/owner" "$stage/config"
      rmdir "$stage"
    fi
    if [ -n "$work" ]; then
      rm -f "$work/package" "$work/response" "$work/service"
      rmdir "$work"
    fi
    rmdir "$lock"
  }
  mkdir "$lock" || fail '另一个安装或卸载任务正在执行'
  trap cleanup EXIT
  trap 'exit 1' HUP INT TERM
  for path in "$target" "$owner" "$config" "$service"; do
    [ ! -L "$path" ] || fail "拒绝操作符号链接 $path"
  done
  if [ -e "$target" ] || [ -e "$owner" ] || [ -e "$config" ] || [ -e "$service" ]; then
    [ -f "$owner" ] && [ -f "$target" ] && [ -f "$service" ] && [ -f "$config" ] ||
      fail '已有文件不属于完整的本次安装，已保留'
    [ "$(cat "$owner")" = "$binsha $(hash "$service") $(hash "$config")" ] &&
      [ "$(hash "$target")" = "$binsha" ] || fail '文件已修改或归属不明，未覆盖或删除'
    if [ "$mode" = uninstall ]; then
      "$service" disable || fail '取消开机启动失败，保留文件'
      "$service" stop || fail '停止服务失败，保留文件'
      rm -f "$service" "$config" "$target" "$owner"
      echo '[完成] 已卸载本机 NPC 服务和程序，面板客户端记录保留'
    else
      echo '[信息] 已安装，未重复领取配置'
    fi
    exit 0
  fi
  if [ "$mode" = uninstall ]; then
    echo '[信息] 未发现本脚本安装的 NPC'
    exit 0
  fi
  for tool in curl tar wc mktemp df chmod ln jsonfilter; do
    command -v "$tool" >/dev/null 2>&1 || fail "缺少 $tool"
  done
  [ -x /sbin/procd ] && [ -f /etc/rc.common ] && [ -w /etc/init.d ] && [ -w /etc/rc.d ] ||
    fail 'procd 服务目录不可用'
  for entry in /etc/rc.d/[SK][0-9][0-9]npc-rm2100; do
    [ ! -e "$entry" ] && [ ! -L "$entry" ] || fail '已有同名启动项'
  done
  space "$dir" 24449
  space /tmp 9216
  work=$(mktemp -d /tmp/rm2100-online.XXXXXX) || fail '临时目录创建失败'
  echo '[信息] 下载并验证 MIPSLE 安装包'
  curl --proto '=https' --proto-redir '=https' -fsSL --connect-timeout 12 \
    --max-time 180 --max-filesize 6547728 -o "$work/package" "$package" || fail '下载失败'
  [ "$(hash "$work/package")" = "$pkgsha" ] || fail '压缩包 SHA-256 不匹配'
  if [ "$mode" = check ]; then
    payload=$(tar -xzOf "$work/package" npc | sha256sum | awk '{print $1}')
    [ "$payload" = "$binsha" ] || fail '程序 SHA-256 不匹配'
    echo '[通过] 下载、空间和程序校验通过，未安装'
    exit 0
  fi
  stage=$(mktemp -d "$dir/.rm2100-npc.XXXXXX") || fail '无法创建安装目录'
  tar -xzOf "$work/package" npc > "$stage/npc" || fail '解压失败'
  [ "$(wc -c < "$stage/npc")" -eq 19792065 ] &&
    [ "$(hash "$stage/npc")" = "$binsha" ] || fail '二进制校验失败'
  chmod 0755 "$stage/npc"
  version=$("$stage/npc" -version) || fail '程序运行失败'
  printf '%s\n' "$version" | grep -Fx 'Version: 1.1.61' || fail '程序版本不匹配'
  space "$dir" 5120
  ln "$stage/npc" "$target" || fail '无法安装，未覆盖现有文件'
  created_binary=1
  name=$(cat /proc/sys/kernel/hostname 2>/dev/null || echo RM2100)
  echo '[信息] 向 NPS 领取配置并注册 npc-rm2100 服务'
  # Claim is not idempotent. Do not retry or follow redirects.
  curl -gfsS --connect-timeout 10 --max-time 30 --max-filesize 16384 \
    --data-urlencode "hostname=$name" --data 'os=linux&arch=mipsle' \
    -o "$work/response" "$claim_url" || fail '领取失败，请在面板核对部署码和使用次数'
  field() { jsonfilter -i "$work/response" -e "@.$1" 2>/dev/null || :; }
  [ "$(field status)" = 1 ] || fail '部署码不可用'
  address=$(field server)
  key=$(field vkey)
  client=$(field client_id)
  tls=$(field tls)
  sni=$(field tls_server_name)
  pin=$(field tls_fingerprint)
  case "$client" in ''|*[!0-9]*) fail '客户端编号无效' ;; esac
  case "$address" in *:*) ;; *) fail 'Bridge 地址无效' ;; esac
  case "$address$pin$sni" in *[!a-zA-Z0-9._:%\[\]-]*) fail '连接参数无效' ;; esac
  case "$key" in ''|*[!a-zA-Z0-9_-]*) fail '客户端密钥格式无效' ;; esac
  case "$tls" in true|false) ;; *) fail 'TLS 配置无效' ;; esac
  {
    printf '[common]\nserver_addr=%s\nconn_type=tcp\nvkey=%s\nauto_reconnection=true\ndisable_remote_update=true\n' "$address" "$key"
    printf 'tls_enable=%s\ntls_server_name=%s\ntls_fingerprint=%s\n' "$tls" "$sni" "$pin"
  } > "$stage/config"
  ln "$stage/config" "$config" || fail '无法写入配置'
  created_config=1
  cat > "$work/service" <<EOF
#!/bin/sh /etc/rc.common
USE_PROCD=1
START=90
STOP=10
start_service() {
  procd_open_instance
  procd_set_param command "$target" -config="$config" -log=stdout -log_level=3
  procd_set_param respawn
  procd_set_param stdout 1
  procd_set_param stderr 1
  procd_close_instance
}
EOF
  (set -C; cat "$work/service" > "$service") || fail '服务文件已存在或不可写'
  created_service=1
  chmod 0700 "$service"
  printf '%s %s %s\n' "$binsha" "$(hash "$service")" "$(hash "$config")" > "$stage/owner"
  ln "$stage/owner" "$owner" || fail '无法创建安装标记'
  created_owner=1
  "$service" enable && "$service" start || fail '服务注册失败，已请求回滚，请检查面板客户端记录'
  committed=1
  echo "[完成] 客户端 ID $client，已请求启动 npc-rm2100，请在 NPS 面板确认在线状态"
}
main "$@"
