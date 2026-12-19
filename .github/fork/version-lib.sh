#!/usr/bin/env bash
# Release helpers shared by prepare/verify/publish and their local tests.

release_stable_version_valid() {
  [[ $1 =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]
}

release_version_valid() {
  [[ $1 =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.([1-9][0-9]*)$ ]]
}

# Print the greatest stable numeric release tag from stdin. Four-part fork
# versions sort after their three-part upstream baseline because we compare
# numeric tuples, not raw strings or release creation dates.
release_latest_stable() {
  grep -Ex 'v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(\.([1-9][0-9]*))?' |
    sort -V | tail -1 || true
}

# Print the fourth numeric segment of v<base>.<revision>.
release_fork_revision() {
  local base=$1 value=$2 pattern
  pattern="^v${base//./\\.}\\.([1-9][0-9]*)$"
  if [[ $value =~ $pattern ]]; then
    printf '%s\n' "${BASH_REMATCH[1]}"
    return 0
  fi
  return 1
}

# Print v<base>.(max revision + 1), ignoring tags for other upstream bases.
release_next_version() {
  local base=$1
  shift
  local max=0 tag revision
  for tag in "$@"; do
    if revision=$(release_fork_revision "$base" "$tag"); then
      if ((10#$revision > max)); then
        max=$((10#$revision))
      fi
    fi
  done
  printf '%s.%d\n' "$base" "$((max + 1))"
}

release_fork_version() {
  local base=$1
  shift
  printf 'v%s\n' "$(release_next_version "$base" "$@")"
}

# Return revision one or the next revision after an interrupted run already
# wrote this exact fork version into the source tree.
release_resume_version() {
  local base=$1 head=$2
  shift 2
  local candidate
  candidate=$(release_next_version "$base" "$@")
  if [[ $head == "$candidate" ]]; then
    printf '%s\n' "$head"
  else
    printf '%s\n' "$candidate"
  fi
}

# Resolve the newest upstream stable baseline from the published releases.
release_upstream_base() {
  local upstream=$1
  gh api "repos/$upstream/releases?per_page=100" --paginate \
    --jq '.[] | select(.draft == false and .prerelease == false) | .tag_name' |
    grep -Ex 'v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)' |
    sort -V | tail -1
}

# Write the release version to its source file and print it for GITHUB_OUTPUT.
release_write_fork_version() {
  local path=$1 version=$2
  sed -i -E "s|^const ForkVersion = \"[^\"]*\"$|const ForkVersion = \"$version\"|" "$path"
  grep -Fxq "const ForkVersion = \"$version\"" "$path"
}
