#!/usr/bin/env bash
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Preserve the upstream 32-bit C ABI for both SDK libraries.
CGO_ENABLED=1 GOOS=windows GOARCH=386 CC=i686-w64-mingw32-gcc \
  go build -buildmode=c-shared -ldflags '-s -w -extldflags=-static' -o "$tmp/npc_sdk.dll" cmd/npc/sdk.go
CGO_ENABLED=1 GOOS=linux GOARCH=386 CC=gcc \
  go build -buildmode=c-shared -ldflags '-s -w' -o "$tmp/npc_sdk.so" cmd/npc/sdk.go
tar -czf npc_sdk.tar.gz -C "$tmp" npc_sdk.dll npc_sdk.so npc_sdk.h

cp -R web/skills/nps "$tmp/nps"
sed -i -E "s/^  version: .*/  version: \"$VERSION\"/" "$tmp/nps/SKILL.md"
grep -Fxq "  version: \"$VERSION\"" "$tmp/nps/SKILL.md"
tar -czf nps-skill.tar.gz -C "$tmp" nps

curl -fsSL --proto '=https' --retry 2 -o "$tmp/fnpack" \
  https://static2.fnnas.com/fnpack/fnpack-1.2.3-linux-amd64
echo "54b97fa7b70968c4d05c79840f5daeff508957d0bb2062fdb0376d00d9615c93  $tmp/fnpack" | sha256sum -c -
chmod +x "$tmp/fnpack"
for arch in amd64 arm64; do
  tar -xOzf "linux_${arch}_client.tar.gz" npc > "$tmp/npc-$arch"
done
python3 tools/build-fnos.py --arch amd64 --arch arm64 \
  --npc "$tmp/npc-amd64" --npc "$tmp/npc-arm64" --fnpack "$tmp/fnpack" --output "$tmp/fpk"
for arch in amd64 arm64; do
  mv "$tmp/fpk/npc-pro-$VERSION-$arch.fpk" .
done
