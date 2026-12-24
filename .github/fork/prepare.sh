#!/usr/bin/env bash
set -euo pipefail

fail() { printf '::error::%s\n' "$*" >&2; exit 1; }
source .github/fork/version-lib.sh
upstream=ZiDuNet/nps
[[ ${GITHUB_REPOSITORY,,} != zidunet/nps && $GITHUB_REPOSITORY =~ ^[a-zA-Z0-9_.-]+/[a-zA-Z0-9_.-]+$ ]] || fail "Run on your fork only"
[[ $(git rev-parse HEAD) == "$GITHUB_SHA" ]] || fail "Wrong starting revision"
upstream_tag=$(release_upstream_base "$upstream") || fail "No stable upstream release found"
release_stable_version_valid "$upstream_tag" || fail "Not a stable upstream release: $upstream_tag"
base_version=${upstream_tag#v}
echo "Upstream: $upstream_tag"
mapfile -t releases < <(
  gh api "repos/$GITHUB_REPOSITORY/releases?per_page=100" --paginate \
    --jq '.[] | select(.draft == false and .prerelease == false) | .tag_name'
)
latest=$(printf '%s\n' "${releases[@]}" | release_latest_stable)
printf 'previous=%s\n' "$latest" >> "$GITHUB_OUTPUT"
if [[ -n $latest && $latest != "$upstream_tag" && $latest != "$upstream_tag".* ]]; then
  if [[ $(printf '%s\n%s\n' "$latest" "$upstream_tag" | sort -V | tail -1) == "$latest" ]]; then
    fail "Refusing downgrade from $latest to upstream $upstream_tag"
  fi
fi

# Fetch into a private ref: an upstream tag must never replace a fork tag.
git fetch --no-tags "https://github.com/$upstream.git" \
  "refs/tags/$upstream_tag:refs/remotes/zidunet/release" \
  "refs/heads/master:refs/remotes/zidunet/master"
src=$(git rev-parse 'refs/remotes/zidunet/release^{commit}')
git merge-base --is-ancestor "$src" refs/remotes/zidunet/master || fail "Tag is not on upstream master"
base=$(git merge-base HEAD refs/remotes/zidunet/master)
git merge-base --is-ancestor "$base" "$src" || fail "Fork already contains unreleased upstream commits. Wait for the next release."
git config user.name 'github-actions[bot]'
git config user.email '41898282+github-actions[bot]@users.noreply.github.com'

if ! git merge-base --is-ancestor "$src" HEAD; then
  if ! git merge --no-ff --no-commit "$src"; then
    git rev-parse --verify MERGE_HEAD >/dev/null || fail "Git merge failed"
  fi
  # Never import automation into a write-enabled workflow.
  if ! git diff --quiet "$base" "$src" -- .github/workflows .github/fork; then
    echo "::warning::Upstream automation changed. Review it separately; the fork's automation was retained."
    git diff --name-status "$base" "$src" -- .github/workflows .github/fork
  fi
  git restore --source=HEAD --staged --worktree -- .github/workflows .github/fork
  git diff --name-only --diff-filter=U
  [[ -z $(git ls-files -u) ]] || fail "Merge conflict. Resolve manually on master; no ref has been pushed."
fi

upstream_file=lib/version/version.go
grep -Fxq "const VERSION = \"$base_version\"" "$upstream_file" || fail "Product base does not match $upstream_tag"
if grep -Fxq 'const GitHubRepository = "ZiDuNet/nps"' "$upstream_file"; then
  sed -i "s|^const GitHubRepository = \"ZiDuNet/nps\"$|const GitHubRepository = \"$GITHUB_REPOSITORY\"|" "$upstream_file"
  git add -- "$upstream_file"
fi
grep -Fxq "const GitHubRepository = \"$GITHUB_REPOSITORY\"" "$upstream_file" || fail "Unexpected download repository"

fork_file=lib/version/fork_release.go
[[ -f $fork_file ]] || fail "Missing release version file"
head_release=$(sed -nE 's/^const ForkVersion = "([^"]*)"$/\1/p' "$fork_file" | head -n1)
fork_version=$(release_resume_version "$base_version" "$head_release" "${releases[@]}")
release_version_valid "v$fork_version" || fail "Invalid fork release version: $fork_version"
if [[ -n $head_release && $head_release != "$fork_version" && $head_release != "$base_version".* ]]; then
  echo "Advancing prepared fork version: $head_release -> $fork_version"
fi
tag="v$fork_version"
release_write_fork_version "$fork_file" "$fork_version" || fail "Could not write release version"
git add -- "$upstream_file" "$fork_file"
if git rev-parse --verify -q MERGE_HEAD >/dev/null || ! git diff --cached --quiet; then
  git commit -m "Merge $upstream $upstream_tag ($src) and prepare $tag"
fi
sha=$(git rev-parse HEAD)
if git show-ref --verify --quiet "refs/tags/$tag" && [[ $(git rev-parse "$tag^{commit}") != "$sha" ]]; then
  fail "Tag $tag already exists on the fork at a different commit. Check for an imported upstream tag. Never move a published tag."
fi

# Upload a nonempty marker when all required commits are already on master.
bundle="$RUNNER_TEMP/candidate.bundle"
if [[ $sha == "$GITHUB_SHA" ]]; then
  printf 'already-on-master\n' > "$bundle"
else
  git bundle create "$bundle" HEAD "^$GITHUB_SHA"
fi
printf 'tag=%s\nversion=%s\nbase=%s\nsha=%s\nupstream=%s\nupstream_tag=%s\n' \
  "$tag" "$fork_version" "$base_version" "$sha" "$src" "$upstream_tag" >> "$GITHUB_OUTPUT"
printf 'Upstream `%s` (`%s`) → fork `%s` (Go %s)\n' \
  "$upstream_tag" "$src" "$tag" "$GO_VERSION" >> "$GITHUB_STEP_SUMMARY"
