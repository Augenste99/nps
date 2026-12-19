package version

import (
	"fmt"
	"strconv"
	"strings"
)

const VERSION = "1.1.61"

// ProductVersion returns the version embedded in the running program. Source
// builds use VERSION, while release builds add the fork's fourth numeric
// segment through ForkVersion in fork_release.go.
func ProductVersion() string {
	if ForkVersion != "" {
		return ForkVersion
	}
	return VERSION
}

// SecureHandshakeMinVersion is the first NPC release that uses the secure
// Bridge handshake. Clients at or below 1.1.28 remain on the legacy handshake
// so that upgrading NPS does not disconnect already deployed clients.
const SecureHandshakeMinVersion = "1.1.29"

// UsesSecureHandshake reports whether a stable product release uses the
// timestamped, challenge-response Bridge handshake. Invalid release strings
// are not silently classified as legacy by the server.
func UsesSecureHandshake(release string) bool {
	comparison, err := Compare(release, SecureHandshakeMinVersion)
	return err == nil && comparison >= 0
}

// SupportsLegacyHandshake reports whether a stable product release is within
// the compatibility window for the original Bridge handshake.
func SupportsLegacyHandshake(release string) bool {
	comparison, err := Compare(release, SecureHandshakeMinVersion)
	return err == nil && comparison < 0
}

// ClientUpdateMinVersion is the first client release that understands the
// server-pushed self-update signal. Older clients must be updated manually
// once before remote updates can be used.
const ClientUpdateMinVersion = "1.1.23"

// HealthConfigMinVersion is the first NPC release that understands the
// additive HEALTH_CONFIG control message. Servers must not send that flag to
// older clients because their control reader would interpret the payload as a
// different message and desynchronise the connection.
const HealthConfigMinVersion = "1.1.29"

// ModernP2PMinVersion is the first ZiDuNet NPC release that understands the
// hole-punch control protocol. Older clients continue to use the historical
// UDP/KCP P2P path and are never sent modern control frames.
const ModernP2PMinVersion = "1.1.29"

// ClientIdentityMinVersion is the first NPC release that answers the additive
// CLIENT_IDENTITY control request. Older clients never receive the request.
const ClientIdentityMinVersion = "1.1.41"

// KeyedFileMinVersion is the first NPC release that identifies each file
// access mux independently. Older clients continue to use the legacy shared
// file channel and handshake without an extra payload.
const KeyedFileMinVersion = "1.1.30"

// FileTaskConfigMinVersion is the first NPC release that starts and stops
// file-access listeners from the server-pushed FILE_TASKS control message.
// Older clients must keep using an npc.conf [file] task because their control
// reader would misparse the unknown flag.
const FileTaskConfigMinVersion = "1.1.58"

func SupportsRemoteFileTasks(release string) bool {
	comparison, err := Compare(release, FileTaskConfigMinVersion)
	return err == nil && comparison >= 0
}

func SupportsKeyedFiles(release string) bool {
	comparison, err := Compare(release, KeyedFileMinVersion)
	return err == nil && comparison >= 0
}

func SupportsModernP2P(release string) bool {
	comparison, err := Compare(release, ModernP2PMinVersion)
	return err == nil && comparison >= 0
}

func SupportsClientIdentity(release string) bool {
	comparison, err := Compare(release, ClientIdentityMinVersion)
	return err == nil && comparison >= 0
}

// GitHubRepository is the canonical source for release metadata and binaries.
const GitHubRepository = "Augenste99/nps"

// Compare compares stable numeric release versions with three or four segments,
// such as 1.1.3, v1.1.3 and v1.1.3.10. Missing segments count as zero, so
// 1.1.3 and 1.1.3.0 are equal and 1.1.3.10 sorts after 1.1.3.9. It deliberately
// rejects branch names and prerelease tags so an updater never installs an
// arbitrary GitHub Release such as the historical "master" release.
func Compare(a, b string) (int, error) {
	left, err := parseStableVersion(a)
	if err != nil {
		return 0, err
	}
	right, err := parseStableVersion(b)
	if err != nil {
		return 0, err
	}

	for i := range left {
		if left[i] < right[i] {
			return -1, nil
		}
		if left[i] > right[i] {
			return 1, nil
		}
	}
	return 0, nil
}

// Latest returns the greatest stable numeric tag from tags. Non-release tags
// such as "master", drafts represented by an empty tag, prerelease labels and
// malformed four-segment versions are ignored.
func Latest(tags []string) (string, error) {
	best := ""
	for _, candidate := range tags {
		trimmed := strings.TrimSpace(candidate)
		if _, err := parseStableVersion(trimmed); err != nil {
			continue
		}
		if best == "" {
			best = trimmed
			continue
		}
		comparison, _ := Compare(trimmed, best)
		if comparison > 0 {
			best = trimmed
		}
	}
	if best == "" {
		return "", fmt.Errorf("没有可用的正式 Release 版本号")
	}
	return best, nil
}

func parseStableVersion(raw string) ([4]int, error) {
	value := strings.TrimPrefix(strings.TrimSpace(raw), "v")
	parts := strings.Split(value, ".")
	if len(parts) != 3 && len(parts) != 4 {
		return [4]int{}, fmt.Errorf("版本号 %q 必须是 vX.Y.Z 或 vX.Y.Z.W", raw)
	}

	var parsed [4]int
	for i, part := range parts {
		if part == "" {
			return [4]int{}, fmt.Errorf("版本号 %q 必须是 vX.Y.Z 或 vX.Y.Z.W", raw)
		}
		if len(part) > 1 && part[0] == '0' {
			return [4]int{}, fmt.Errorf("版本号 %q 不能包含前导零", raw)
		}
		for _, char := range part {
			if char < '0' || char > '9' {
				return [4]int{}, fmt.Errorf("版本号 %q 必须是 vX.Y.Z 或 vX.Y.Z.W", raw)
			}
		}
		number, err := strconv.Atoi(part)
		if err != nil {
			return [4]int{}, fmt.Errorf("解析版本号 %q: %w", raw, err)
		}
		parsed[i] = number
	}
	return parsed, nil
}

// Compulsory minimum version, Minimum downward compatibility to this version
func GetVersion() string {
	return "0.26.0"
}
