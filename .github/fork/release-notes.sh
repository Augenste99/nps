#!/usr/bin/env bash
set -euo pipefail
base=${PREVIOUS_TAG:-$SOURCE_SHA}
git merge-base --is-ancestor "$base" "$CANDIDATE"
if ! git merge-base --is-ancestor "$SOURCE_SHA" "$base"; then
  printf -- '- 同步上游正式版 %s 的更新。\n' "$UPSTREAM_TAG"
fi
# Keep release automation and CI directives out of user-facing notes.
changes=$(git log --first-parent --reverse --format='%s' "$base..$CANDIDATE" |
  sed -E '/^Merge ZiDuNet\/nps .* and prepare v/d; s/ *\[skip ci\]//g; /^$/d; s/^/- /')
if [[ -n $changes ]]; then
  printf '%s\n' "$changes"
elif git merge-base --is-ancestor "$SOURCE_SHA" "$base"; then
  printf -- '- 重新打包发布，未包含新的功能变更。\n'
fi
