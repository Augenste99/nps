#!/usr/bin/env bash
set -euo pipefail
root=$(mktemp -d)
export root
trap 'rm -rf "$root"' EXIT
mkdir -p "$root"/{etc/init.d,etc/rc.d,usr/bin,sbin,data,usr/share/xiaoqiang,tmp/sysinfo,proc/sys/kernel}
echo router > "$root/proc/sys/kernel/hostname"
printf 'fs / overlay rw 0 0\nfs /data ubifs rw 0 0\n' > "$root/proc/mounts"
printf '#!/bin/sh\nexit 0\n' > "$root/sbin/procd"
chmod +x "$root/sbin/procd"
cat > "$root/npc" <<'NPC'
#!/bin/sh
[ ! -e "$root/kill-version" ] || kill -KILL $$
for staged_package in "$root"/tmp/npc-router-online.*/package; do
  [ ! -e "$staged_package" ] || exit 97
done
echo "Version: 1.1.61.1"
NPC
chmod +x "$root/npc"
tar -czf "$root/package" -C "$root" npc
digest=$(sha256sum "$root/package" | cut -d' ' -f1)
printf '%064d  ./linux_mipsle_client.tar.gz\n%064d  ./linux_arm_v7_client.tar.gz\n%064d  ./linux_arm64_client.tar.gz\n' 0 0 0 > "$root/checksums.bad"
printf '%s  ./linux_mipsle_client.tar.gz\n%s  ./linux_arm_v7_client.tar.gz\n%s  ./linux_arm64_client.tar.gz\n' "$digest" "$digest" "$digest" > "$root/checksums"
touch "$root/etc/rc.common"

# Only use a synthetic filesystem, download fixture and claim response.
sed -e 's@__CLAIM_URL__@https://test.invalid/deploy/mock/claim@g;s@__DEPLOY_REF__@mock-ref@g' \
    -e 's@__REPO__@Augenste99/nps@g;s@__VERSION__@1.1.61.1@g' \
    -e 's@/etc/@$root/etc/@g;s@/sbin/@$root/sbin/@g;s@/tmp/@$root/tmp/@g;s@/proc/@$root/proc/@g' \
    -e 's@/usr/bin@$root/usr/bin@g;s@dir=/data@dir=$root/data@;s@/usr/share/@$root/usr/share/@g' \
    -e 's@</dev/tty@<"$root/tty"@' \
    -e 's@"\$service" \(start\|stop\|enable\|disable\)@mock_service \1@g' \
    web/controllers/deploy_router.sh > "$root/installer"
shell=(busybox ash)
if ! command -v busybox >/dev/null; then
  [[ -z ${GITHUB_ACTIONS:-} ]] || exit 1
  shell=(sh)
fi
"${shell[@]}" -n "$root/installer"
cat > "$root/mock" <<'MOCK'
id() { echo 0; }
uname() { if [ "$1" = -r ]; then echo 6.12.112; else echo Linux; fi; }
sleep() { :; }
ubus() { echo fixture; }
df() { echo "overlay 123456 42 $space 1% /"; }
mock_service() {
  echo "$1" >> "$root/calls"
  [ "$1" != start ] || [ "$failure" != service ]
}
curl() {
  if [ "$1" = --version ]; then echo 'curl mock'; return; fi
  case "$*" in
    *https://test.invalid/deploy/mock/claim)
      case " $* " in
        *" --data-urlencode hostname=router --data os=linux&arch=$router_arch "*) ;;
        *) echo 'Incorrect claim metadata' >&2; return 1 ;;
      esac ;;
    *https://test.invalid/deploy/router-status)
      if [ "$failure" = offline ]; then echo pending; else echo online; fi
      return ;;
  esac
  while [ "$1" != -o ]; do shift; done
  out=$2
  url=
  for arg in "$@"; do url=$arg; done
  case "$url" in
    https://github.com/Augenste99/nps/releases/download/v1.1.61.1/checksums.txt)
      if [ "$failure" = checksum_direct ] || [ "$failure" = all_sources ]; then return 22; fi
      if [ "$failure" = checksum_corrupt ]; then cat "$root/checksums.bad" > "$out"; return; fi
      cp "$root/checksums" "$out" ;;
    https://github.com/Augenste99/nps/releases/download/v1.1.61.1/linux_mipsle_client.tar.gz|https://github.com/Augenste99/nps/releases/download/v1.1.61.1/linux_arm_v7_client.tar.gz|https://github.com/Augenste99/nps/releases/download/v1.1.61.1/linux_arm64_client.tar.gz)
      if [ "$failure" = download ] || [ "$failure" = all_sources ]; then echo partial > "$out"; return 1; fi
      cp "$root/package" "$out"
      if [ "$failure" = corrupt ]; then echo bad >> "$out"; fi ;;
    https://gh-proxy.com/https://github.com/Augenste99/nps/releases/download/v1.1.61.1/checksums.txt)
      if [ "$failure" = all_sources ]; then return 22; fi
      cp "$root/checksums" "$out" ;;
    https://gh-proxy.com/https://github.com/Augenste99/nps/releases/download/v1.1.61.1/linux_mipsle_client.tar.gz|https://gh-proxy.com/https://github.com/Augenste99/nps/releases/download/v1.1.61.1/linux_arm_v7_client.tar.gz|https://gh-proxy.com/https://github.com/Augenste99/nps/releases/download/v1.1.61.1/linux_arm64_client.tar.gz)
      if [ "$failure" = all_sources ]; then echo partial > "$out"; return 1; fi
      cp "$root/package" "$out" ;;
    https://ghproxy.net/https://github.com/Augenste99/nps/releases/download/v1.1.61.1/checksums.txt)
      if [ "$failure" = all_sources ]; then return 22; fi
      cp "$root/checksums" "$out" ;;
    https://ghproxy.net/https://github.com/Augenste99/nps/releases/download/v1.1.61.1/linux_mipsle_client.tar.gz|https://ghproxy.net/https://github.com/Augenste99/nps/releases/download/v1.1.61.1/linux_arm_v7_client.tar.gz|https://ghproxy.net/https://github.com/Augenste99/nps/releases/download/v1.1.61.1/linux_arm64_client.tar.gz)
      if [ "$failure" = all_sources ]; then echo partial > "$out"; return 1; fi
      cp "$root/package" "$out" ;;
    https://test.invalid/deploy/mock/claim)
      echo claim >> "$root/calls"
      [ "$failure" != claim ] || return 1
      echo fixture > "$2" ;;
    *) return 1 ;;
  esac
}
jsonfilter() {
  if [ "$1" = -e ]; then cat >/dev/null; echo true; return; fi
  case "$4" in
    @.status) echo 1 ;;
    @.client_id) echo "$cid" ;;
    @.remark) echo 'test-router' ;;
    @.status_ticket) echo 'mock-status' ;;
    @.server) echo '[2001:db8::1]:8025' ;;
    @.vkey) echo mock1234 ;;
    @.tls) echo true ;;
    @.tls_server_name) echo edge.example.org ;;
  esac
}
. "$root/installer"
MOCK
export space=90000 failure=none cid=27
run() { "${shell[@]}" "$root/mock" "$@"; }
for case_name in rm2100-stock rm2100-fanchm k3-fanchm ax6s-fanchm ax6s-kwrt; do
  distro=FanchmWrt
  release=25.12.6
  case "$case_name" in
    rm2100-stock)
      dir="$root/data"; arch=mipsel_24kc; target=ramips/mt7621; board=xiaomi,redmi-router-ac2100; asset=linux_mipsle_client.tar.gz
      printf "option HARDWARE 'RM2100'\noption ROM '2.0.23'\n" > "$root/usr/share/xiaoqiang/xiaoqiang_version" ;;
    rm2100-fanchm)
      dir="$root/usr/bin"; arch=mipsel_24kc; target=ramips/mt7621; board=xiaomi,redmi-router-ac2100; asset=linux_mipsle_client.tar.gz
      rm -f "$root/usr/share/xiaoqiang/xiaoqiang_version" ;;
    k3-fanchm)
      dir="$root/usr/bin"; arch=arm_cortex-a9; target=bcm53xx/generic; board=phicomm,k3; asset=linux_arm_v7_client.tar.gz
      rm -f "$root/usr/share/xiaoqiang/xiaoqiang_version" ;;
    ax6s-fanchm|ax6s-kwrt)
      if [[ $case_name == ax6s-kwrt ]]; then
        distro=Kwrt
        release=25.12-SNAPSHOT
      fi
      dir="$root/usr/bin"; arch=aarch64_cortex-a53; target=mediatek/mt7622; board=xiaomi,redmi-router-ax6s; asset=linux_arm64_client.tar.gz
      rm -f "$root/usr/share/xiaoqiang/xiaoqiang_version" ;;
  esac
  printf "DISTRIB_ID='%s'\nDISTRIB_ARCH='%s'\nDISTRIB_TARGET='%s'\nDISTRIB_RELEASE='%s'\n" "$distro" "$arch" "$target" "$release" > "$root/etc/openwrt_release"
  echo "$board" > "$root/tmp/sysinfo/board_name"
  : > "$root/calls"
  run check > "$root/report"
  if [[ $case_name == ax6s-kwrt ]]; then
    grep -Fq 'Redmi AX6S | Kwrt 25.12-SNAPSHOT' "$root/report"
    grep -Fq 'Linux/arm64' "$root/report"
    sed -i 's/aarch64_cortex-a53/mipsel_24kc/' "$root/etc/openwrt_release"
    if run check > "$root/bad" 2>&1; then exit 1; fi
    grep -Fq '架构不匹配' "$root/bad"
    sed -i 's/mipsel_24kc/aarch64_cortex-a53/' "$root/etc/openwrt_release"
  fi
  grep -Fq '[通过] 下载、校验清单、摘要和程序版本检查通过，未安装' "$root/report"
  failure=download run check > "$root/report" || exit 1
  grep -Fq 'GitHub直连 下载失败，尝试下一个来源' "$root/report"
  grep -Fq 'gh-proxy.com 下载、校验清单与压缩包摘要通过' "$root/report"
  failure=checksum_direct run check > "$root/report" || exit 1
  grep -Fq 'GitHub直连 下载校验清单失败，尝试下一个来源' "$root/report"
  grep -Fq 'gh-proxy.com 下载、校验清单与压缩包摘要通过' "$root/report"
  failure=corrupt run check > "$root/report" || exit 1
  grep -Fq 'GitHub直连 压缩包 SHA-256 不匹配，尝试下一个来源' "$root/report"
  grep -Fq 'gh-proxy.com 下载、校验清单与压缩包摘要通过' "$root/report"
  failure=checksum_corrupt run check > "$root/report" || exit 1
  grep -Fq 'GitHub直连 压缩包 SHA-256 不匹配，尝试下一个来源' "$root/report"
  grep -Fq 'gh-proxy.com 下载、校验清单与压缩包摘要通过' "$root/report"
  if space=1 run; then exit 1; fi
  test ! -s "$root/calls"
  if failure=all_sources run check > "$root/report" 2>&1; then exit 1; fi
  grep -Fq '所有下载源均失败' "$root/report"
  if failure=all_sources space=90000 run > "$root/report" 2>&1; then exit 1; fi
  test ! -e "$dir/nps-router/27"
  failure=download run attach bridge.example.com:9025 existingKey123 31 > "$root/report" || exit 1
  grep -Fq 'gh-proxy.com 下载、校验清单与压缩包摘要通过' "$root/report"
  run uninstall 31
  : > "$root/kill-version"
  if run attach bridge.example.com:9025 existingKey123 36 > "$root/report" 2>&1; then exit 1; fi
  rm -f "$root/kill-version"
  grep -Fq '程序版本校验被系统终止（可能是路由器可用内存不足）' "$root/report"
  test ! -e "$dir/nps-router/36"
  test ! -e "$root/etc/init.d/npc-36"
  for scenario in claim service; do
    if failure=$scenario run; then exit 1; fi
    test ! -e "$dir/nps-router/27"
    test ! -e "$root/etc/init.d/npc-27"
  done
  : > "$root/calls"
  failure=download run > "$root/report"
  grep -Fq 'gh-proxy.com 下载、校验清单与压缩包摘要通过' "$root/report"
  grep -Fq '[已上线]' "$root/report"
  first="$dir/nps-router/27"
  second="$dir/nps-router/28"
  cmp "$root/npc" "$first/npc"
  grep -Fq -- '-tls_server_name="edge.example.org"' "$first/run"
  grep -Fq 'procd_set_param command' "$root/etc/init.d/npc-27"
  grep -Fxq '  procd_open_instance instance1' "$root/etc/init.d/npc-27"
  if grep -E 'mock1234|disable_remote_update|-config=' "$root/report" "$first/run" "$root/etc/init.d/npc-27"; then exit 1; fi
  run
  [[ $(tr -d '\r' < "$root/calls") == $'claim\nenable\nstart' ]]
  if run uninstall '../27'; then exit 1; fi
  failure=offline cid=28 space=90000 run add > "$root/report"
  grep -Fq '[运行中]' "$root/report"
  if grep -Fq '[已上线]' "$root/report"; then exit 1; fi
  test "$first/npc" -ef "$second/npc"
  if run uninstall; then exit 1; fi
  # Model the Linux updater's atomic rename and persistent lock file.
  printf 'updated\n' > "$first/new"
  mv "$first/new" "$first/npc"
  touch "$first/npc.update-lock" "$first/npc.update-result.json"
  cmp "$root/npc" "$second/npc"
  run uninstall 27
  test ! -e "$first"
  test ! -e "$root/etc/init.d/npc-27"
  test -f "$root/etc/init.d/npc-28"
  cmp "$root/npc" "$second/npc"
  run uninstall
  run uninstall
  [[ $(tr -d '\r' < "$root/calls") == $'claim\nenable\nstart\nclaim\nenable\nstart\ndisable\nstop\ndisable\nstop' ]]
  test ! -e "$dir/nps-router"
  test ! -e "$root/etc/init.d/npc-28"
  cp "$root/npc" "$dir/npc"
  cp "$root/npc" "$root/etc/init.d/npc-rm2100"
  echo 'server_addr=example.invalid:9024' > "$dir/npc.rm2100.conf"
  printf '%s %s %s\n' "$(sha256sum "$dir/npc" | cut -d' ' -f1)" "$(sha256sum "$root/etc/init.d/npc-rm2100" | cut -d' ' -f1)" modified > "$dir/npc.rm2100-owner"
  run uninstall
  test ! -e "$dir/npc.rm2100.conf"
  test ! -e "$root/etc/init.d/npc-rm2100"
  test ! -e "$dir/npc"
  test -z "$(find "$root/tmp" -name 'rm2100-online.*' -print)"
  : > "$root/calls"
  run attach bridge.example.com:9025 existingKey123 31 > "$root/report"
  attached="$dir/nps-router/31"
  cmp "$root/npc" "$attached/npc"
  grep -Fxq 'existingKey123' "$attached/key"
  grep -Fq -- '-server="bridge.example.com:9025"' "$attached/run"
  grep -Fq -- '-tls_enable=false' "$attached/run"
  test "$(wc -l < "$root/calls")" -eq 2
  if grep -Fq claim "$root/calls"; then exit 1; fi
  grep -Fq '[运行中]' "$root/report"
  if run attach bridge.example.com:9025 existingKey123 31; then exit 1; fi
  if run attach bridge.example.com:9023 'issue-123' 31; then exit 1; fi
  run uninstall 31
  test ! -e "$attached"
  printf '%s\n' bridge.example.com:9025 existingKey456 32 > "$root/tty"
  if ! run attach > "$root/report"; then
    cat "$root/report"
    exit 1
  fi
  attached2="$dir/nps-router/32"
  test -s "$root/tty"
  grep -Fxq existingKey456 "$attached2/key"
  grep -Fq '[运行中]' "$root/report"
  if run attach badserver existingKey456 33; then exit 1; fi
  if run attach bridge.example.com:99999 existingKey456 33; then exit 1; fi
  if run attach 'bad host' 9025 existingKey456 33; then exit 1; fi
  if run attach bridge.example.com:9025 "$(printf 'bad\tkey')" 33; then exit 1; fi
  if run attach bridge.example.com:9025 'bad key' 0; then exit 1; fi
  if run attach bridge.example.com:9025 existingKey456; then exit 1; fi
  if run attach bridge.example.com:9025 existingKey456 33 extra; then exit 1; fi
  if run attach bridge.example.com:9025 existingKey456 0; then exit 1; fi
  run uninstall 32
  run attach bridge.example.com:9025 legacyKey-with.dot 34 > "$root/report"
  grep -Fxq legacyKey-with.dot "$dir/nps-router/34/key"
  run uninstall 34
  run attach '[2001:db8::1]:9025' oldKey42 35 > "$root/report"
  grep -Fxq oldKey42 "$dir/nps-router/35/key"
  run uninstall 35
  case "$case_name" in
    ax6s-*) model='Redmi AX6S' ;;
    k3-*) model='PHICOMM K3' ;;
    *) model='Redmi RM2100' ;;
  esac
  grep -Fq "$model" "$root/report"
done
echo "OpenWrt simulation passed"
