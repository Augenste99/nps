#!/usr/bin/env bash
set -euo pipefail
root=$(mktemp -d)
export root
trap 'rm -rf "$root"' EXIT
mkdir -p "$root"/{etc/init.d,usr/bin,sbin,run}
printf 'DISTRIB_ARCH="mipsel_24kc"\n' > "$root/etc/openwrt_release"
printf '#!/bin/sh\nexit 0\n' > "$root/sbin/procd"
chmod +x "$root/sbin/procd"
printf 'fake npc\n' > "$root/npc"
tar -czf "$root/package" -C "$root" npc
export digest
digest=$(sha256sum "$root/package" | cut -d' ' -f1)
pin=59d3f181351d1a7918cdab8c858291910553d0f64a22631f768c2107e136fb8c
grep -Fq "EXPECTED=\"$pin\"" web/controllers/deploy_script.go
printf 'echo "$2" >> "$root/calls"\n' > "$root/etc/rc.common"

# Only use a synthetic filesystem, download fixture and claim response.
sed -n '/^const deployScriptTemplate = `/,/^`$/p' web/controllers/deploy_script.go |
  sed -e '1s/^const deployScriptTemplate = `//' -e '$d' \
      -e "s/$pin/$digest/g" \
      -e 's@__SERVER__@https://test.invalid@g;s@__CODE__@test@g;s@__REPO__@example/nps@g;s@__VERSION__@1.2.3@g' \
      -e 's@/etc/@$root/etc/@g;s@/sbin/@$root/sbin/@g;s@/usr/bin@$root/usr/bin@g;s@/run/@$root/run/@g' \
      -e 's@command -v curl@test "$transport" = curl@g' \
      -e 's@^  "\$root/etc/init.d/\$SERVICE_NAME" @  sh "$root/etc/rc.common" "$root/etc/init.d/$SERVICE_NAME" @' > "$root/installer"
shell=(busybox ash)
if ! command -v busybox >/dev/null; then
  [[ -z ${GITHUB_ACTIONS:-} ]] || exit 1
  shell=(sh)
fi
"${shell[@]}" -n "$root/installer"
cat > "$root/mock" <<'MOCK'
id() { echo 0; }
uname() { if [ "$1" = -s ]; then echo Linux; else echo "$machine"; fi; }
tr() { if [ "$1" = '[:upper:]' ]; then echo Linlx; else command tr "$@"; fi; }
df() { echo "overlay 123456 42 $space 1% /"; }
get_file() {
  case "$1" in
    https://www.52o.xyz/npc/linux_mipsle_client.tar.gz)
      [ "$arch" = mipsle ] || return 1
      cp "$root/package" "$2" ;;
    https://github.com/example/nps/releases/download/v1.2.3/checksums.txt)
      [ "$arch" != mipsle ] || return 1
      printf '%s  ./linux_%s_client.tar.gz\n' "$digest" "$arch" > "$2" ;;
    https://github.com/example/nps/releases/download/v1.2.3/linux_"$arch"_client.tar.gz)
      cp "$root/package" "$2" ;;
    *) return 1 ;;
  esac
}
claim() {
  echo claim >> "$root/calls"
  printf '%s\n' '{"status":1,"server":"[2001:db8::1]:8025","vkey":"mock1234","client_id":27,"tls":true,"tls_server_name":"edge.example.org"}'
}
wget() {
  case "$1" in
    --help) echo '--post-data' ;;
    -O) if [ "$2" = - ]; then claim; else get_file "$3" "$2"; fi ;;
    *) return 1 ;;
  esac
}
curl() {
  case "$1" in
    -gfsSL) get_file "$6" "$8" ;;
    -gfsS) claim ;;
    *) return 1 ;;
  esac
}
. "$root/installer"
MOCK
export machine=mips arch=mipsle transport=wget space=90000
for transport in wget curl; do
  if [[ $transport == curl ]]; then machine=aarch64; arch=arm64; fi
  : > "$root/calls"
  "${shell[@]}" "$root/mock"
  cmp "$root/npc" "$root/usr/bin/npc-27"
  grep -Fq 'procd_set_param command' "$root/etc/init.d/npc-27"
  grep -Fq -- '-tls_server_name=edge.example.org' "$root/etc/init.d/npc-27"
  [[ $(tr -d '\r' < "$root/calls") == $'claim\nenable\nrestart' ]]
  if [[ $arch == mipsle ]]; then
    : > "$root/calls"
    cp "$root/package" "$root/original"
    printf 'corrupt' >> "$root/package"
    if "${shell[@]}" "$root/mock"; then exit 1; fi
    test ! -s "$root/calls"
    mv "$root/original" "$root/package"
  fi
done
: > "$root/calls"
if digest="$(printf '%064d' 0)" "${shell[@]}" "$root/mock"; then exit 1; fi
if space=1 "${shell[@]}" "$root/mock"; then exit 1; fi
test ! -s "$root/calls"
echo "OpenWrt simulation passed"
