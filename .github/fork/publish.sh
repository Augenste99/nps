#!/usr/bin/env bash
set -euo pipefail
owner=${GITHUB_REPOSITORY_OWNER,,}
version=${TAG#v}
test "$(git rev-parse HEAD)" = "$CANDIDATE"
test "$(git ls-remote origin refs/heads/master | cut -f1)" = "$GITHUB_SHA"
test "$(gh api repos/ZiDuNet/nps/releases/latest --jq .tag_name)" = "$TAG"
test "$(gh api "repos/$GITHUB_REPOSITORY/releases?per_page=100" --jq ".[] | select(.tag_name == \"$TAG\") | .tag_name")" = "" || {
  echo "::error::A release or draft already exists. Review it before retrying."; exit 1;
}
printf '%s' "$GH_TOKEN" | skopeo login ghcr.io --username "$GITHUB_ACTOR" --password-stdin
git push --atomic origin "HEAD:refs/heads/master" "HEAD:refs/tags/$TAG"
cd "$RUNNER_TEMP/products"
for image in nps npc; do
  skopeo copy --all "oci:$image" "docker://ghcr.io/$owner/$image:$version"
done
printf 'Fork build of [ZiDuNet/nps %s](https://github.com/ZiDuNet/nps/commit/%s). OpenWrt installer; Go %s.\n\n[Modified source](https://github.com/%s/tree/%s) · GPL-3.0\n\n`ghcr.io/%s/nps:%s` · `ghcr.io/%s/npc:%s`\n' \
  "$TAG" "$SOURCE_SHA" "$GO_VERSION" "$GITHUB_REPOSITORY" "$CANDIDATE" "$owner" "$version" "$owner" "$version" > notes.md
gh release create "$TAG" --repo "$GITHUB_REPOSITORY" --verify-tag --draft \
  --title "$TAG · OpenWrt · Go $GO_VERSION" --notes-file notes.md release/*
for image in nps npc; do
  skopeo copy --all "docker://ghcr.io/$owner/$image:$version" "docker://ghcr.io/$owner/$image:latest"
done
gh release edit "$TAG" --repo "$GITHUB_REPOSITORY" --draft=false --latest
