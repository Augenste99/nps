#!/usr/bin/env bash
set -euo pipefail
root=$(mktemp -d)
export root
trap 'rm -rf "$root"' EXIT
mkdir -p "$root"/{etc/init.d,etc/rc.d,usr/bin,sbin,data,usr/share/xiaoqiang,tmp/sysinfo,proc/sys/kernel}
printf "DISTRIB_ARCH='mipsel_24kc'\nDISTRIB_TARGET='ramips/mt7621'\nDISTRIB_RELEASE='25.12.6'\n" > "$root/etc/openwrt_release"
echo xiaomi,redmi-router-ac2100 > "$root/tmp/sysinfo/board_name"
echo router > "$root/proc/sys/kernel/hostname"
printf 'fs / overlay rw 0 0\nfs /data ubifs rw 0 0\n' > "$root/proc/mounts"
printf '#!/bin/sh\nexit 0\n' > "$root/sbin/procd"
chmod +x "$root/sbin/procd"
printf '#!/bin/sh\necho "Version: 1.1.61"\n' > "$root/npc"
tar -czf "$root/package" -C "$root" npc
digest=$(sha256sum "$root/package" | cut -d' ' -f1)
binary=$(sha256sum "$root/npc" | cut -d' ' -f1)
touch "$root/etc/rc.common"

# Only use a synthetic filesystem, download fixture and claim response.
sed -e "s/^  pkgsha=.*/  pkgsha=$digest/;s/^  binsha=.*/  binsha=$binary/" \
    -e "s/19792065/$(wc -c < "$root/npc" | tr -d ' ')/" \
    -e 's@__CLAIM_URL__@https://test.invalid/deploy/mock/claim@g;s@__DEPLOY_REF__@mock-ref@g' \
    -e 's@/etc/@$root/etc/@g;s@/sbin/@$root/sbin/@g;s@/tmp/@$root/tmp/@g;s@/proc/@$root/proc/@g' \
    -e 's@dir=/usr/bin@dir=$root/usr/bin@;s@dir=/data@dir=$root/data@;s@/usr/share/@$root/usr/share/@g' \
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
    *https://test.invalid/deploy/router-status)
      if [ "$failure" = offline ]; then echo pending; else echo online; fi
      return ;;
  esac
  while [ "$1" != -o ]; do shift; done
  case "$3" in
    https://www.52o.xyz/npc/linux_mipsle_client.tar.gz)
      if [ "$failure" = download ]; then echo partial > "$2"; return 1; fi
      cp "$root/package" "$2"
      if [ "$failure" = corrupt ]; then echo bad >> "$2"; fi ;;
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
for dir in "$root/usr/bin" "$root/data"; do
  if [[ $dir == "$root/data" ]]; then
    printf "option HARDWARE 'RM2100'\noption ROM '2.0.23'\n" > "$root/usr/share/xiaoqiang/xiaoqiang_version"
  fi
  : > "$root/calls"
  run check
  if failure=download run; then exit 1; fi
  if failure=corrupt run; then exit 1; fi
  if space=1 run; then exit 1; fi
  test ! -s "$root/calls"
  for scenario in claim service; do
    if failure=$scenario run; then exit 1; fi
    test ! -e "$dir/nps-router/27"
    test ! -e "$root/etc/init.d/npc-27"
  done
  : > "$root/calls"
  run > "$root/report"
  grep -Fq '[已上线]' "$root/report"
  first="$dir/nps-router/27"
  second="$dir/nps-router/28"
  cmp "$root/npc" "$first/npc"
  grep -Fq -- '-tls_server_name="edge.example.org"' "$first/run"
  grep -Fq 'procd_set_param command' "$root/etc/init.d/npc-27"
  if grep -E 'mock1234|disable_remote_update|-config=' "$root/report" "$first/run" "$root/etc/init.d/npc-27"; then exit 1; fi
  run
  [[ $(tr -d '\r' < "$root/calls") == $'claim\nenable\nstart' ]]
  if run uninstall '../27'; then exit 1; fi
  failure=offline cid=28 space=15000 run add > "$root/report"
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
  printf '%s %s %s\n' "$binary" "$binary" modified > "$dir/npc.rm2100-owner"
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
done
echo "OpenWrt simulation passed"
