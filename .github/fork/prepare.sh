#!/usr/bin/env bash
set -euo pipefail

fail() { printf '::error::%s\n' "$*" >&2; exit 1; }
upstream=ZiDuNet/nps
[[ ${GITHUB_REPOSITORY,,} != zidunet/nps && $GITHUB_REPOSITORY =~ ^[a-zA-Z0-9_.-]+/[a-zA-Z0-9_.-]+$ ]] || fail "Run on your fork only"
[[ $(git rev-parse HEAD) == "$GITHUB_SHA" ]] || fail "Wrong starting revision"
tag=$(gh api "repos/$upstream/releases/latest" --jq '.tag_name')
[[ $tag =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] || fail "Not a stable release: $tag"
echo "Upstream: $tag"
releases=$(gh api "repos/$GITHUB_REPOSITORY/releases?per_page=100" --jq '.[] | select(.draft == false) | .tag_name')
if grep -Fxq "$tag" <<<"$releases"; then
  echo "$tag already published. Nothing to do."
  exit 0
fi
latest=$(printf '%s\n' "$releases" "$tag" | grep -Ex 'v[0-9]+\.[0-9]+\.[0-9]+' | sort -V | tail -1)
[[ "$latest" == "$tag" ]] || fail "Refusing downgrade from $latest to $tag"

# Fetch into a private ref: an upstream tag must never replace a fork tag.
git fetch --no-tags "https://github.com/$upstream.git" \
  "refs/tags/$tag:refs/remotes/zidunet/release" \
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

file=lib/version/version.go
grep -Fxq "const VERSION = \"${tag#v}\"" "$file" || fail "Product version does not match $tag"
if grep -Fxq 'const GitHubRepository = "ZiDuNet/nps"' "$file"; then
  sed -i "s|^const GitHubRepository = \"ZiDuNet/nps\"$|const GitHubRepository = \"$GITHUB_REPOSITORY\"|" "$file"
  git add -- "$file"
fi
grep -Fxq "const GitHubRepository = \"$GITHUB_REPOSITORY\"" "$file" || fail "Unexpected download repository"
if git rev-parse --verify -q MERGE_HEAD >/dev/null || ! git diff --cached --quiet; then
  git commit -m "Merge $upstream $tag ($src) and use $GITHUB_REPOSITORY for releases"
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
printf 'tag=%s\nsha=%s\nupstream=%s\n' "$tag" "$sha" "$src" >> "$GITHUB_OUTPUT"
printf 'Upstream `%s` (`%s`) → fork `%s` (Go %s)\n' "$tag" "$src" "$sha" "$GO_VERSION" >> "$GITHUB_STEP_SUMMARY"
