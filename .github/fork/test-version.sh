#!/usr/bin/env bash
set -euo pipefail

source .github/fork/version-lib.sh

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
expect_eq() {
  [[ $1 == "$2" ]] || fail "got '$1', want '$2' ($3)"
}

release_stable_version_valid v1.1.61 || fail "stable version rejected"
release_stable_version_valid v1.1.61.1 && fail "four-part tag accepted as stable baseline"
release_version_valid v1.1.61.1 || fail "fork version rejected"
release_version_valid v1.1.61.0 && fail "zero fork revision accepted"
release_version_valid v01.1.61.1 && fail "leading zero accepted"

expect_eq "$(printf '%s\n' v1.1.61.9 v1.1.61.10 v1.1.62.2 v1.1.62 | release_latest_stable)" \
  v1.1.62.2 "fork revision must beat its three-part baseline"
expect_eq "$(printf '%s\n' v1.1.61.2 v1.1.61.9 v1.1.61.10 | release_latest_stable)" \
  v1.1.61.10 "fork revisions must use integer order"
expect_eq "$(printf '%s\n' master v1.1.61-rc.1 v1.1.61.01 | release_latest_stable)" \
  "" "non-release tags must be ignored"

expect_eq "$(release_fork_revision 1.1.61 v1.1.61.27)" 27 "fork revision extraction"
if release_fork_revision 1.1.61 v1.1.62.27 >/dev/null; then
  fail "revision from another base accepted"
fi
if release_fork_revision 1.1.61 v1.1.61.01 >/dev/null; then
  fail "leading-zero revision accepted"
fi

expect_eq "$(release_next_version 1.1.61 v1.1.61.2 v1.1.61.9 v1.1.62.99)" \
  1.1.61.10 "next revision is this base plus one"
expect_eq "$(release_fork_version 1.1.61 v1.1.61.2 v1.1.61.9 v1.1.62.99)" \
  v1.1.61.10 "fork tag helper adds the version prefix"
expect_eq "$(release_next_version 1.1.62 v1.1.61.99)" \
  1.1.62.1 "new upstream baseline starts at fork revision one"
expect_eq "$(release_next_version 1.1.61 v1.1.61.0 v1.1.61.1)" \
  1.1.61.2 "zero is not an allowed fork revision"
expect_eq "$(release_resume_version 1.1.61 1.1.61.10 v1.1.61.9)" \
  1.1.61.10 "an interrupted run must reuse its prepared revision"
expect_eq "$(release_resume_version 1.1.61 1.1.61.4 v1.1.61.2)" \
  1.1.61.3 "a different source revision must allocate the next number"
expect_eq "$(release_resume_version 1.1.61 1.1.61.1 v1.1.61.1)" \
  1.1.61.2 "a second release on the same baseline must advance"
expect_eq "$(release_resume_version 1.1.61 1.1.61 v1.1.61.1)" \
  1.1.61.2 "upstream baseline source must not reuse an existing fork revision"

echo "Release version tests passed"
