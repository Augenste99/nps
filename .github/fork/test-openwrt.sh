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
    -e 's@__CLAIM_URL__@https://test.invalid/claim@g' \
    -e 's@/etc/@$root/etc/@g;s@/sbin/@$root/sbin/@g;s@/tmp/@$root/tmp/@g;s@/proc/@$root/proc/@g' \
    -e 's@dir=/usr/bin@dir=$root/usr/bin@;s@dir=/data@dir=$root/data@;s@/usr/share/@$root/usr/share/@g' \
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
uname() { echo Linux; }
df() { echo "overlay 123456 42 $space 1% /"; }
mock_service() {
  echo "$1" >> "$root/calls"
  [ "$1" != start ] || [ "$failure" != service ]
}
curl() {
  while [ "$1" != -o ]; do shift; done
  case "$3" in
    https://www.52o.xyz/npc/linux_mipsle_client.tar.gz)
      cp "$root/package" "$2"
      if [ "$failure" = corrupt ]; then echo bad >> "$2"; fi ;;
    https://test.invalid/claim)
      echo claim >> "$root/calls"
      [ "$failure" != claim ] || return 1
      echo fixture > "$2" ;;
    *) return 1 ;;
  esac
}
jsonfilter() {
  case "$4" in
    @.status) echo 1 ;;
    @.client_id) echo 27 ;;
    @.server) echo '[2001:db8::1]:8025' ;;
    @.vkey) echo mock1234 ;;
    @.tls) echo true ;;
    @.tls_server_name) echo edge.example.org ;;
  esac
}
. "$root/installer"
MOCK
export space=90000 failure=none
run() { "${shell[@]}" "$root/mock" "$@"; }
for dir in "$root/usr/bin" "$root/data"; do
  if [[ $dir == "$root/data" ]]; then
    printf "option HARDWARE 'RM2100'\noption ROM '2.0.23'\n" > "$root/usr/share/xiaoqiang/xiaoqiang_version"
  fi
  : > "$root/calls"
  run check
  if failure=corrupt run; then exit 1; fi
  if space=1 run; then exit 1; fi
  test ! -s "$root/calls"
  for scenario in claim service; do
    if failure=$scenario run; then exit 1; fi
    test ! -e "$dir/npc"
    test ! -e "$dir/npc.rm2100.conf"
    test ! -e "$root/etc/init.d/npc-rm2100"
  done
  : > "$root/calls"
  run
  cmp "$root/npc" "$dir/npc"
  grep -Fxq 'tls_server_name=edge.example.org' "$dir/npc.rm2100.conf"
  grep -Fq 'procd_set_param command' "$root/etc/init.d/npc-rm2100"
  run
  run uninstall
  run uninstall
  [[ $(tr -d '\r' < "$root/calls") == $'claim\nenable\nstart\ndisable\nstop' ]]
  test ! -e "$dir/npc"
  test ! -e "$dir/npc.rm2100-owner"
  test ! -e "$dir/npc.rm2100.conf"
  test ! -e "$root/etc/init.d/npc-rm2100"
done
echo "OpenWrt simulation passed"
