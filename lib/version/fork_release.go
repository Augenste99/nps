package version

// ForkVersion is written into the release candidate by .github/fork/prepare.sh.
// It stays empty on ordinary master commits, so their version remains the
// upstream release baseline in VERSION.
const ForkVersion = "1.1.61.5"
