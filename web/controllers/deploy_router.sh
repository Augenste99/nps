#!/bin/sh
# Keep the invocation last: a truncated download must not start installation.
set -eu
main() {
  umask 077
  export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
  claim_url="__CLAIM_URL__"
  ref="__DEPLOY_REF__"
  repo="__REPO__"
  release="__VERSION__"
  build_go=1.26.10
  router_arch=
  device_model=
  device_hint=
  distro_arch=
  distro_target=
  distro_release=
  asset=
  release_base=
  expected=
  fail() { printf '[错误] %s\n' "$*" >&2; exit 1; }
  hash() { sha256sum "$1" | awk 'NR==1 {print $1}'; }
  mib() { awk -v n="$1" 'BEGIN {printf "%.2f MiB", n/1024}'; }
  valid_id() { case "$1" in ''|0*|*[!0-9]*) return 1 ;; esac; [ "${#1}" -le 10 ]; }
  valid_port() {
    case "$1" in ''|0*|*[!0-9]*) return 1 ;; esac
    [ "${#1}" -le 5 ] && [ "$1" -ge 1 ] && [ "$1" -le 65535 ]
  }
  server_host=
  server_port=
  valid_server() {
    server_port=${1##*:}
    server_host=${1%:*}
    valid_port "$server_port" || return 1
    case "$server_host" in
      \[*\]) server_host=${server_host#\[}
        case "$server_host" in *\]*) ;; *) return 1 ;; esac
        server_host=${server_host%\]}
        case "$server_host" in *\]*) return 1 ;; esac
        printf '%s' "$server_host" | grep -Eq '^[0-9a-fA-F:]+$' || return 1 ;;
      ''|*:*|*[!a-zA-Z0-9._-]*) return 1 ;;
    esac
  }
  exists() { [ -e "$1" ] || [ -L "$1" ]; }
  regular() { [ -f "$1" ] && [ ! -L "$1" ]; }
  space() {
    avail=$(df -k "$1" | awk 'END {print $(NF-2)}')
    case "$avail" in ''|*[!0-9]*) fail "无法读取 $1 可用空间" ;; esac
    echo "  $1 可用 $(mib "$avail")，最低要求 $(mib "$2")"
    [ "$avail" -ge "$2" ] || fail "$1 空间不足"
  }
  mode=${1:-install}
  requested=${2:-}
  case "$mode" in check|install|add|uninstall|attach) ;; *) fail '用法：sh -s -- [check|install|add|uninstall [ID]|attach]' ;; esac
  if [ "$mode" != attach ] && [ "$mode" != uninstall ]; then
    [ -n "$claim_url" ] || fail '此地址仅用于卸载'
  fi
  if [ "$#" -gt 1 ]; then
    if [ "$mode" = uninstall ]; then
      [ "$#" = 2 ] && valid_id "$requested" || fail '卸载时请指定数字客户端 ID'
    elif [ "$mode" = attach ]; then
      [ "$#" = 4 ] || fail 'attach 需要按顺序提供 server vkey client-id，或交互输入'
    else
      fail '参数数量不正确'
    fi
  fi
  [ "$(id -u)" = 0 ] || fail '请使用 root'
  [ "$(uname -s)" = Linux ] || fail '仅支持 Linux'
  for tool in awk grep sha256sum rm rmdir cat mkdir; do
    command -v "$tool" >/dev/null 2>&1 || fail "缺少 $tool"
  done
  [ -r /etc/openwrt_release ] || fail '缺少 /etc/openwrt_release'
  distro_arch=$(awk -F"'" '/^DISTRIB_ARCH=/{print $2; exit}' /etc/openwrt_release 2>/dev/null || true)
  distro_target=$(awk -F"'" '/^DISTRIB_TARGET=/{print $2; exit}' /etc/openwrt_release 2>/dev/null || true)
  distro_release=$(awk -F"'" '/^DISTRIB_RELEASE=/{print $2; exit}' /etc/openwrt_release 2>/dev/null || true)
  case "$distro_arch" in
    mipsel_24kc|mipsel_74kc|mipsel_1004kc) router_arch=mipsle ;;
    mips_24kc|mips_4kec|mips_4kec_r2|mips_34kc|mips_74kc|mips_1004kc) router_arch=mips ;;
    mips64el_*|mips64le_*|mips64le) router_arch=mips64le ;;
    mips64_*|mips64) router_arch=mips64 ;;
    aarch64_*|arm64_*|aarch64|arm64) router_arch=arm64 ;;
    arm_cortex-a9|arm_cortex-a9_vfpv3-d16|arm_cortex-a9_vfpv3|arm_cortex-a9_neon|arm_cortex-a15_neon-vfpv4|arm_cortex-a7_neon-vfpv4|arm_cortex-a7_vfpv4|arm_cortex-a7) router_arch=arm_v7 ;;
    arm_926ejs|arm_xscale) router_arch=arm_v5 ;;
  esac
  rom=/usr/share/xiaoqiang/xiaoqiang_version
  if [ -r "$rom" ] && grep -Fq "option HARDWARE 'RM2100'" "$rom"; then
    grep -Fq "option ROM '2.0.23'" "$rom" || fail '仅适配原厂 2.0.23'
    device_model='Redmi RM2100'
    device_hint='MT7621 / mipsel_24kc / softfloat'
    router_arch=mipsle
    dir=/data
    mp=/data
    firmware='小米原厂 2.0.23'
  elif [ "${distro_release%%-*}" = 25.12.6 ]; then
    firmware="FanchmWrt $distro_release"
    board=$(cat /tmp/sysinfo/board_name 2>/dev/null || true)
    case "$distro_target:$board" in
      ramips/mt7621:xiaomi,redmi-router-ac2100|ramips/mt7621:xiaomi,mi-router-ac2100)
        device_model='Redmi RM2100'
        device_hint='MT7621 / mipsel_24kc / softfloat'
        router_arch=mipsle ;;
      mediatek/mt7622:xiaomi,redmi-router-ax6s|mediatek/mt7622:xiaomi,router-ax3200)
        device_model='Redmi AX6S'
        device_hint='MT7622 / aarch64_cortex-a53'
        router_arch=arm64 ;;
      bcm53xx/generic:phicomm,k3|bcm53xx/generic:phicomm,k3-v1|bcm53xx/generic:phicomm,k3-v2)
        device_model='PHICOMM K3'
        device_hint='BCM4709 / arm_cortex-a9_vfpv3-d16'
        router_arch=arm_v7 ;;
      *)
        fail "未适配的设备：$board / $distro_target / $distro_arch" ;;
    esac
    if [ -d /usr/bin ] && [ ! -L /usr/bin ] && [ -w /usr/bin ]; then
      dir=/usr/bin
      mp=/
    elif [ -d /data ] && [ ! -L /data ] && [ -w /data ]; then
      dir=/data
      mp=/data
    else
      fail '没有可写的安装分区'
    fi
  elif [ "$distro_target" = ramips/mt7621 ] &&
       grep -Eqx 'xiaomi,(redmi|mi)-router-ac2100' /tmp/sysinfo/board_name; then
    device_model='Redmi RM2100'
    device_hint='MT7621 / mipsel_24kc / softfloat'
    router_arch=mipsle
    firmware="OpenWrt $distro_release"
  else
    fail '仅适配 RM2100 原厂 2.0.23、FanchmWrt 25.12.6（K3 / RM2100 / AX6S）'
  fi
  [ -n "$router_arch" ] || fail "不支持的设备架构：$distro_target / $distro_arch"
  asset="linux_${router_arch}_client.tar.gz"
  release_base="https://github.com/$repo/releases/download/v$release"
  [ -d "$dir" ] && [ ! -L "$dir" ] && [ -w "$dir" ] || fail '目标目录不可写'
  awk -v m="$mp" '$2 == m { ok = ($3 == "ubifs" || $3 == "overlay") &&
    $4 ~ /(^|,)rw(,|$)/ && $4 !~ /(^|,)noexec(,|$)/ } END { exit !ok }' /proc/mounts ||
    fail '目标分区未正常挂载或不可执行'
  home=$dir/nps-router
  [ ! -L "$home" ] || fail '安装目录是符号链接'
  name=$(cat /proc/sys/kernel/hostname 2>/dev/null || echo "$device_model")
  echo "[1/6] $device_model | $firmware | 主机 $name"
  echo "  Linux $(uname -r) | $device_hint | ${distro_target:-unknown} | PID 1: $(cat /proc/1/comm 2>/dev/null || echo unknown)"
  echo "  $(tr --help 2>&1 | head -n 1) | $(curl --version 2>/dev/null | awk 'NR==1 {print $1,$2}')"
  if [ "$mode" != uninstall ] && [ "${claim_url#http://}" != "$claim_url" ]; then
    echo '[警告] 当前面板为 HTTP，脚本和传输参数未加密。请仅在可信测试网络使用。'
  fi
  awk '/^MemTotal:/ {printf "  总内存 %.1f MiB\n",$2/1024}' /proc/meminfo 2>/dev/null || :
  echo "  程序目录 $home/<ID>/npc | 服务 /etc/init.d/npc-<ID>"
  echo '  直连模式，无 npc.conf；每个实例的凭据单独保存。'
  lock=/tmp/npc-router.lock
  work=
  stage=
  committed=0
  created_service=0
  created_instance=0
  created_home=0
  cleanup() {
    set +e
    if [ "$committed" = 0 ]; then
      if [ "$created_service" = 1 ]; then
        "$service" stop >/dev/null 2>&1
        "$service" disable >/dev/null 2>&1
        rm -f "$service"
      fi
      if [ "$created_instance" = 1 ]; then
        rm -f "$instance/npc" "$instance/owner" "$instance/key" "$instance/run"
        rmdir "$instance"
      fi
      [ "$created_home" = 0 ] || rmdir "$home"
    fi
    if [ -n "$stage" ]; then
      rm -f "$stage/npc"
      rmdir "$stage"
    fi
    if [ -n "$work" ]; then
      rm -f "$work/package" "$work/checksums" "$work/entries" "$work/npc-check" "$work/response" "$work/service"
      rmdir "$work"
    fi
    rmdir "$lock"
  }
  mkdir "$lock" || fail '另一个安装或卸载任务正在执行'
  trap cleanup EXIT
  trap 'exit 1' HUP INT TERM
  paths() {
    instance=$home/$1
    target=$instance/npc
    service=/etc/init.d/npc-$1
  }
  # Match by deployment fingerprint, not by remark or process name.
  ids=
  matches=
  shared=
  for folder in "$home"/*; do
    id=${folder##*/}
    valid_id "$id" || continue
    [ -d "$folder" ] && [ ! -L "$folder" ] && regular "$folder/owner" || continue
    read -r signature origin service_hash run_hash < "$folder/owner" || continue
    [ "$signature" = "nps-router-v2:$id" ] || continue
    ids="$ids $id"
    if [ "$ref" = "$origin" ] || [ -z "$ref" ]; then matches="$matches $id"; fi
  done
  if [ "$mode" = uninstall ]; then
    if [ -z "$requested" ]; then
      set -- $matches
      if [ "$#" -gt 1 ]; then fail "匹配多个实例：$matches，请追加 uninstall 客户端ID"; fi
      requested=${1:-}
    fi
    if [ -z "$requested" ]; then
      # Compatibility with the previous single-instance template.
      service=/etc/init.d/npc-rm2100
      old=$dir/npc
      marker=$old.rm2100-owner
      conf=$old.rm2100.conf
      if ! exists "$marker"; then echo "[信息] 无匹配实例；已安装 ID：${ids:-无}"; exit 0; fi
      [ -z "$ids" ] || fail "另有旧版，请先指定要卸载的 ID：$ids"
      for f in "$old" "$marker" "$conf" "$service"; do regular "$f" || fail '旧版文件不完整，已保留'; done
      read -r old_bin old_service old_conf < "$marker"
      [ "$old_bin" = "$(hash "$old")" ] && [ "$old_service" = "$(hash "$service")" ] ||
        fail '旧版程序或服务已被修改，已保留'
      "$service" disable && "$service" stop || fail '旧版服务停止失败'
      rm -f "$old" "$marker" "$conf" "$service"
      echo '[完成] 旧版 npc-rm2100 已卸载'
      exit 0
    fi
    case " $ids " in *" $requested "*) ;; *) fail "未找到受管实例 $requested，已安装：${ids:-无}" ;; esac
    paths "$requested"
    read -r signature origin service_hash run_hash < "$instance/owner"
    for f in "$service" "$instance/run" "$instance/key" "$target"; do regular "$f" || fail "文件异常，保留 $f"; done
    [ "$service_hash" = "$(hash "$service")" ] && [ "$run_hash" = "$(hash "$instance/run")" ] ||
      fail '启动脚本已修改，无法确认归属'
    "$service" disable && "$service" stop || fail '停止服务失败，已保留文件'
    rm -f "$service" "$instance/key" "$instance/run" "$target" "$target.update-lock" "$target.update-result.json" "$instance/owner"
    rmdir "$instance" || echo "[警告] 保留未知文件：$instance"
    rmdir "$home" 2>/dev/null || :
    echo "[完成] 仅卸载 npc-$requested，面板记录保留"
    exit 0
  fi
  attach=0
  if [ "$mode" = attach ]; then
    attach=1
    if [ "$#" -eq 1 ]; then
      # `curl | sh` owns fd 0 for the script; read the operator from the terminal.
      exec 3</dev/tty || fail '当前没有可用终端；请用三参数 attach 或直接下载脚本后执行'
      printf '请输入已有客户端的 Bridge 地址和端口（例如 bridge.example.com:8024）：\n'
      IFS= read -r address <&3 || { exec 3<&-; fail '未读取到 server'; }
      printf '请输入已有客户端的验证密钥（VKey）：\n'
      IFS= read -r key <&3 || { exec 3<&-; fail '未读取到 vkey'; }
      printf '请输入已有客户端 ID：\n'
      IFS= read -r client <&3 || { exec 3<&-; fail '未读取到 client-id'; }
      exec 3<&-
    elif [ "$#" -eq 4 ]; then
      address=$2
      key=$3
      client=$4
    fi
    valid_server "$address" || fail 'Bridge 地址需为主机或IP加有效端口，例如 bridge.example.com:8024'
    case "$address" in *[!a-zA-Z0-9._:%\[\]-]*) fail 'Bridge 地址格式无效' ;; esac
    [ -n "$key" ] || fail 'VKey 不能为空'
    if printf '%s' "$key" | grep -q '[[:cntrl:]]'; then fail 'VKey 必须是单行文本'; fi
    valid_id "$client" || fail '客户端 ID 必须是正整数'
    paths "$client"
    if exists "$instance" || exists "$service"; then
      fail "客户端 $client 已存在本机实例或服务，请先卸载后重新 attach"
    fi
    if exists "$dir/npc.rm2100-owner"; then
      fail '检测到旧版 npc-rm2100，请先追加 uninstall 清理旧版，再 attach'
    fi
    for entry in /etc/rc.d/[SK][0-9][0-9]npc-"$client"; do
      ! exists "$entry" || fail "已存在客户端 $client 的同名启动项"
    done
  fi
  if [ "$mode" = install ] && [ -n "$matches" ]; then
    echo "[信息] 此码已安装客户端：$matches。未重复领取；追加 add 可新增实例。"
    exit 0
  fi
  required_tools='curl tar wc mktemp df chmod ln cmp'
  for tool in $required_tools; do
    command -v "$tool" >/dev/null 2>&1 || fail "缺少 $tool"
  done
  if [ "$attach" = 0 ]; then
    command -v jsonfilter >/dev/null 2>&1 || fail '缺少 jsonfilter'
  fi
  [ -x /sbin/procd ] && [ -f /etc/rc.common ] && [ -w /etc/init.d ] && [ -w /etc/rc.d ] ||
    fail 'procd 服务目录不可用'
  echo "[2/6] 空间检查 | 分区 $mp 可写 | 临时目录至少 8 MiB | 保留 5 MiB | 已安装 ID：${ids:-无}"
  space /tmp 8192
  work=$(mktemp -d /tmp/npc-router-online.XXXXXX) || fail '临时目录创建失败'
  echo "[3/6] NPC $release | Go $build_go | Linux/$router_arch | 下载源：GitHub 直连、gh-proxy.com、ghproxy.net"
  checksum_for_asset() {
    line=$(awk -v want="$asset" '
      { entry=$2; sub(/^\*/, "", entry); sub(/^\.\//, "", entry) }
      entry == want && $1 ~ /^[0-9a-fA-F]+$/ { print $1; exit }
    ' "$work/checksums")
    [ -n "$line" ] || return 1
    [ "${#line}" -eq 64 ] || return 1
    expected=$(printf '%s' "$line" | tr 'A-F' 'a-f')
  }
  download_source() {
    prefix=$1
    source=$2
    rm -f "$work/package" "$work/npc-check"
    progress=-s
    if [ -t 2 ]; then progress=--progress-bar; fi
    curl --proto '=https' --proto-redir '=https' -fSL $progress --retry 2 --connect-timeout 12 \
      --max-time 180 -w '%{size_download} %{speed_download} %{time_total}\n' \
      -o "$work/package" "${prefix}${release_base}/${asset}" ||
      { rm -f "$work/package"; echo "  $source 下载失败，尝试下一个来源"; return 1; }
    echo "  $source 下载完成"
    got=$(hash "$work/package")
    if [ "$got" != "$expected" ]; then
      rm -f "$work/package"
      echo "  $source 压缩包 SHA-256 不匹配，尝试下一个来源"
      return 1
    fi
    tar -tvzf "$work/package" > "$work/entries" 2>/dev/null || { rm -f "$work/package"; return 1; }
    npc_size=$(awk '$3 ~ /^[0-9]+$/ && $NF == "npc" { count++; size=$3 }
      END { if (count == 1) print size }' "$work/entries")
    [ -n "$npc_size" ] && [ "$npc_size" -gt 0 ] ||
      { rm -f "$work/package"; return 1; }
    temp_required=$(((npc_size + 1023) / 1024 + 2048))
    space /tmp "$temp_required"
    tar -xzOf "$work/package" npc > "$work/npc-check" 2>/dev/null ||
      { rm -f "$work/package" "$work/npc-check"; return 1; }
    size=$(wc -c < "$work/npc-check" | tr -d ' ')
    [ "$size" -gt 0 ] || { rm -f "$work/package" "$work/npc-check"; return 1; }
    chmod 0755 "$work/npc-check" 2>/dev/null || true
    version=$("$work/npc-check" -version 2>/dev/null) || { rm -f "$work/package" "$work/npc-check"; return 1; }
    if ! printf '%s\n' "$version" | grep -Fx "Version: $release" >/dev/null; then
      rm -f "$work/package" "$work/npc-check"
      echo "  $source 程序版本不匹配，尝试下一个来源"
      return 1
    fi
    echo "  $source 下载、checksums.txt 与版本校验通过：$(mib "$((size/1024))")"
    return 0
  }
  fetched=0
  for name in $(printf '%s' "GitHub直连|gh-proxy.com|ghproxy.net" | tr '|' ' '); do
    case "$name" in
      GitHub直连) prefix= ;;
      gh-proxy.com) prefix=https://gh-proxy.com/ ;;
      ghproxy.net) prefix=https://ghproxy.net/ ;;
    esac
    echo "  检测下载源：$name"
    curl --proto '=https' --proto-redir '=https' -fsSL --retry 1 --connect-timeout 8 --max-time 15 \
      --max-filesize 65536 -o "$work/checksums" "${prefix}${release_base}/checksums.txt" ||
      { echo "  $name 下载校验清单失败，尝试下一个来源"; continue; }
    if ! checksum_for_asset; then
      echo "  $name 校验清单格式异常，尝试下一个来源"
      rm -f "$work/checksums"
      continue
    fi
    echo "  $name 校验清单通过，开始下载"
    if download_source "$prefix" "$name"; then fetched=1; break; fi
  done
  [ "$fetched" = 1 ] || fail '所有下载源均失败'
  bytes=$(wc -c < "$work/npc-check" | tr -d ' ')
  binary_kib=$(((bytes + 1023) / 1024))
  if [ "$mode" = check ]; then
    space "$dir" "$((binary_kib + 5120))"
    echo '[通过] 下载、空间和程序校验通过，未安装'
    exit 0
  fi
  binsha=$(hash "$work/npc-check")
  shared=
  for folder in "$home"/*; do
    id=${folder##*/}
    valid_id "$id" || continue
    [ -d "$folder" ] && [ ! -L "$folder" ] && regular "$folder/owner" || continue
    read -r signature origin service_hash run_hash < "$folder/owner" || continue
    if [ "$signature" = "nps-router-v2:$id" ] &&
       { [ "$ref" = "$origin" ] || [ -z "$ref" ]; } &&
       regular "$folder/npc" && cmp -s "$work/npc-check" "$folder/npc"; then
      shared=$folder/npc
      break
    fi
  done
  if [ -n "$shared" ]; then
    echo "  复用已验证的同版本程序 $shared，升级按实例独立替换"
  fi
  required=$((binary_kib + 5120))
  [ -z "$shared" ] || required=5376
  space "$dir" "$required"
  if ! exists "$home"; then mkdir "$home"; created_home=1; fi
  stage=$(mktemp -d "$home/.stage.XXXXXX") || fail '无法创建安装目录'
  if [ -n "$shared" ]; then
    ln "$shared" "$stage/npc" || fail '当前分区不能复用程序'
  else
    tar -xzOf "$work/package" npc > "$stage/npc" || fail '解压失败'
    chmod 0755 "$stage/npc"
  fi
  [ "$(wc -c < "$stage/npc")" -eq "$bytes" ] &&
    [ "$(hash "$stage/npc")" = "$binsha" ] || fail '二进制校验失败'
  echo '[4/6] 程序 SHA-256 通过，验证版本'
  version=$("$stage/npc" -version) || fail '程序运行失败'
  printf '%s\n' "$version" | grep -Fx "Version: $release" || fail '程序版本不匹配'
  printf '%s\n' "$version" | grep '^Core version:' || :
  space "$dir" 5120
  if [ "$attach" = 1 ]; then
    echo '[5/6] 使用已输入的 server、vkey、client-id；不领取配置，不创建客户端'
    tls=false
    sni=
    pin=
    ticket=
  else
    echo '[5/6] 向 NPS 领取客户端配置'
    # Claim is not idempotent. Do not retry or follow redirects.
    curl -gfsS --connect-timeout 10 --max-time 30 --max-filesize 16384 \
      --data-urlencode "hostname=$name" --data "os=linux&arch=$router_arch" \
      -o "$work/response" "$claim_url" || fail '领取失败，请在面板核对部署码和使用次数'
    field() { jsonfilter -i "$work/response" -e "@.$1" 2>/dev/null || :; }
    [ "$(field status)" = 1 ] || fail '部署码不可用'
    address=$(field server)
    key=$(field vkey)
    client=$(field client_id)
    tls=$(field tls)
    sni=$(field tls_server_name)
    pin=$(field tls_fingerprint)
    ticket=$(field status_ticket)
    valid_id "$client" || fail '客户端编号无效'
    case "$address" in *:*) ;; *) fail 'Bridge 地址无效' ;; esac
    case "$address$pin$sni" in *[!a-zA-Z0-9._:%\[\]-]*) fail '连接参数无效' ;; esac
    case "$key" in ''|*[!a-zA-Z0-9_-]*) fail '客户端密钥格式无效' ;; esac
    case "$tls" in true|false) ;; *) fail 'TLS 配置无效' ;; esac
  fi
  paths "$client"
  echo "  客户端 ID $client | TCP $address | TLS=$tls | 密钥已隐藏"
  if [ "$attach" = 0 ]; then
    printf '  备注：%s\n' "$(field remark | tr -d '\000-\037\177')"
  fi
  if [ "$attach" = 1 ]; then
    echo '  使用已有客户端 VKey，不修改后台客户端；TLS 默认关闭，仅按输入的 server 直连'
  fi
  echo "  程序 $target | 服务 $service | 直连参数 $instance/run | 凭据 $instance/key"
  if command -v logread >/dev/null 2>&1; then echo '  日志：系统 logread'; else echo '  日志：procd 标准输出，本机无 logread，未写入闪存'; fi
  for entry in "$service" /etc/rc.d/[SK][0-9][0-9]npc-"$client"; do
    ! exists "$entry" || fail "同名服务已存在，请核对面板 ID $client"
  done
  mkdir "$instance" || fail "实例目录已存在，未覆盖，请核对面板 ID $client"
  created_instance=1
  ln "$stage/npc" "$target"
  printf '%s\n' "$key" > "$instance/key"
  # The CLI reads NPC_SERVER_VKEY itself. Do not put the key in argv or ubus.
  cat > "$instance/run" <<EOF
#!/bin/sh
set -eu
IFS= read -r NPC_SERVER_VKEY < "$instance/key"
export NPC_SERVER_VKEY
exec "$target" -server="$address" -type=tcp -service_name=npc-$client -tls_enable=$tls -tls_server_name="$sni" -tls_fingerprint="$pin" -log=stdout -log_level=3
EOF
  chmod 0700 "$instance/run"
  cat > "$work/service" <<EOF
#!/bin/sh /etc/rc.common
USE_PROCD=1
START=90
STOP=10
start_service() {
  procd_open_instance
  procd_set_param command "$instance/run"
  procd_set_param respawn
  procd_set_param stdout 1
  procd_set_param stderr 1
  procd_close_instance
}
EOF
  (set -C; : > "$service") || fail '服务文件已存在或不可写'
  created_service=1
  cat "$work/service" > "$service"
  chmod 0700 "$service"
  printf 'nps-router-v2:%s %s %s %s\n' "$client" "$ref" "$(hash "$service")" "$(hash "$instance/run")" > "$instance/owner"
  echo "[6/6] 注册并启动 npc-$client | 允许面板远程更新"
  "$service" enable && "$service" start || fail '服务注册失败，已请求回滚，请检查面板客户端记录'
  committed=1
  echo "[已安装] npc-$client | 卸载：在原命令末尾追加 uninstall $client"
  if [ "$attach" = 1 ]; then
    sleep 1
    if ubus call service list 2>/dev/null | jsonfilter -e "@['npc-$client'].instances.*.running" | grep -qx true; then
      echo "[运行中] 服务已启动，请在 NPS 面板确认客户端 $client 的在线状态"
    else
      echo "[警告] 未确认进程运行，请检查 $service 和 Bridge $address"
    fi
    exit 0
  fi
  for delay in 1 2 3 4 5; do
    sleep "$delay"
    if [ -n "$ticket" ] && [ "$(curl -gfsS --connect-timeout 2 --max-time 3 --data-urlencode "ticket=$ticket" "${claim_url%/*/*}/router-status" 2>/dev/null || :)" = online ]; then
      echo "[已上线] NPS 已确认客户端 $client 的主连接和数据通道"
      exit 0
    fi
  done
  if ubus call service list 2>/dev/null | jsonfilter -e "@['npc-$client'].instances.*.running" | grep -qx true; then
    echo "[运行中] 服务已启动，NPS 尚未确认上线。请核对 TCP 对外地址 $address 和端口映射"
  else
    echo "[警告] 未确认进程运行或上线，请检查 $service 和 Bridge $address"
  fi
}
main "$@"
