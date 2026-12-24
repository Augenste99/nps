#!/usr/bin/env bash
set -euo pipefail
test "$(git rev-parse HEAD)" = "$CANDIDATE"
git merge-base --is-ancestor "$SOURCE_SHA" HEAD
grep -Fxq "const VERSION = \"$BASE_VERSION\"" lib/version/version.go
grep -Fxq "const ForkVersion = \"$VERSION\"" lib/version/fork_release.go
grep -Fxq "const GitHubRepository = \"$GITHUB_REPOSITORY\"" lib/version/version.go
bash .github/fork/release-notes.sh > "$RUNNER_TEMP/products/notes.md"
cd "$RUNNER_TEMP/products"
mkdir release
extras=(npc_sdk.tar.gz nps-skill.tar.gz "npc-pro-$VERSION-amd64.fpk" "npc-pro-$VERSION-arm64.fpk")
for asset in "${extras[@]}"; do test -s "$asset"; done
tar -tzf npc_sdk.tar.gz npc_sdk.dll npc_sdk.so npc_sdk.h
tar -tzf nps-skill.tar.gz nps/SKILL.md
mv -- *_client.tar.gz *_server.tar.gz "${extras[@]}" release/
(
  cd release
  find . -maxdepth 1 -type f -print0 | sort -z | xargs -0 -r sha256sum > ../checksums.txt
  mv ../checksums.txt .
  sha256sum -c checksums.txt
  gh api "repos/ZiDuNet/nps/releases/tags/$UPSTREAM_TAG" --jq '.assets[].name' |
    grep -E '(_(client|server)\.tar\.gz$|^checksums\.txt$)' > ../expected
  printf '%s\n' "${extras[@]}" >> ../expected
  LC_ALL=C sort -o ../expected ../expected
  find . -maxdepth 1 -type f -printf '%f\n' | LC_ALL=C sort > ../actual
  diff -u ../expected ../actual || { echo "::error::Release asset names differ from upstream; review packaging."; exit 1; }
)
for image in nps npc; do
  # Normalize BuildKit's multi-platform OCI layout to one named image index.
  mkdir "$image"
  tar -xf "$image.oci" -C "$image"
  (
    cd "$image"
    if jq -e '.manifests | length > 1' index.json >/dev/null; then
      digest=$(sha256sum index.json | cut -d' ' -f1)
      size=$(stat -c%s index.json)
      cp index.json "blobs/sha256/$digest"
      jq -n --arg d "sha256:$digest" --argjson size "$size" \
        '{schemaVersion:2,manifests:[{mediaType:"application/vnd.oci.image.index.v1+json",digest:$d,size:$size}]}' > index.json
    fi
  )
  skopeo inspect --raw "oci:$image" | jq -e \
    '[.manifests[].platform | select(.os=="linux") | .architecture + (if .variant then "/" + .variant else "" end)] |
     index("amd64") != null and index("arm/v7") != null and (index("arm64") != null or index("arm64/v8") != null)'
done
for archive in release/*_client.tar.gz release/*_server.tar.gz; do
  tar -xOzf "$archive" > "$RUNNER_TEMP/release-binary"
  grep -aFq "$VERSION" "$RUNNER_TEMP/release-binary" || {
    echo "::error::Release binary $archive does not embed version $VERSION"; exit 1;
  }
done
printf 'Verified %s files and two multi-architecture images for `%s`.\n' "$(wc -l < actual)" "$TAG" >> "$GITHUB_STEP_SUMMARY"
