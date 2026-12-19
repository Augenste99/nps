package version

import "testing"

func TestCompare(t *testing.T) {
	tests := []struct {
		name  string
		left  string
		right string
		want  int
	}{
		{name: "equal with tag prefix", left: "1.1.3", right: "v1.1.3", want: 0},
		{name: "patch comparison", left: "1.1.9", right: "1.1.10", want: -1},
		{name: "minor comparison", left: "1.10.0", right: "1.2.99", want: 1},
		{name: "major comparison", left: "1.1.3", right: "2.0.0", want: -1},
		{name: "upstream base before fork release", left: "v1.1.61", right: "v1.1.61.1", want: -1},
		{name: "missing fork revision is zero", left: "v1.1.61", right: "1.1.61.0", want: 0},
		{name: "fork revisions use integers", left: "v1.1.61.9", right: "v1.1.61.10", want: -1},
		{name: "new upstream beats old fork revision", left: "v1.1.62.1", right: "v1.1.61.99", want: 1},
		{name: "new upstream base beats old fork revisions", left: "v1.1.62", right: "v1.1.61.99", want: 1},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, err := Compare(tt.left, tt.right)
			if err != nil {
				t.Fatalf("Compare(%q, %q) returned error: %v", tt.left, tt.right, err)
			}
			if got != tt.want {
				t.Fatalf("Compare(%q, %q) = %d, want %d", tt.left, tt.right, got, tt.want)
			}
		})
	}
}

func TestCompareRejectsNonReleaseVersions(t *testing.T) {
	for _, invalid := range []string{"master", "v1.1", "v1.1.3-rc.1", "v1.1.x", "v01.1.3", "v1.1.3.1.1", "v1.1.3.01", ""} {
		if _, err := Compare(VERSION, invalid); err == nil {
			t.Fatalf("Compare accepted invalid version %q", invalid)
		}
	}
}

func TestProductVersionDefaultsToUpstreamBaseInSourceBuilds(t *testing.T) {
	if ForkVersion != "" {
		t.Skip("release workflow wrote a fork version")
	}
	if got := ProductVersion(); got != VERSION {
		t.Fatalf("ProductVersion() = %q, want %q", got, VERSION)
	}
}

func TestLatestUsesNumericOrdering(t *testing.T) {
	for _, test := range []struct {
		name string
		tags []string
		want string
	}{
		{
			name: "fork revision ten sorts after nine",
			tags: []string{"v1.1.61.10", "v1.1.61.9", "v1.1.61.2"},
			want: "v1.1.61.10",
		},
		{
			name: "fork revision sorts after the same upstream base",
			tags: []string{"v1.1.61.99", "v1.1.62.1", "v1.1.62"},
			want: "v1.1.62.1",
		},
		{
			name: "invalid high-looking tags are ignored",
			tags: []string{"v999.0.0-rc.1", "v999.0.0.1.1", "1.1.61.2", "v1.1.61.3"},
			want: "v1.1.61.3",
		},
	} {
		t.Run(test.name, func(t *testing.T) {
			got, err := Latest(test.tags)
			if err != nil {
				t.Fatal(err)
			}
			if got != test.want {
				t.Fatalf("Latest(%v) = %q, want %q", test.tags, got, test.want)
			}
		})
	}

	if _, err := Latest([]string{"master", "v1.1.61-rc.1", ""}); err == nil {
		t.Fatal("Latest accepted only non-release tags")
	}
}

func TestHandshakeReleaseBoundary(t *testing.T) {
	for _, test := range []struct {
		release string
		secure  bool
		legacy  bool
	}{
		{release: "1.1.27", legacy: true},
		{release: "1.1.28", legacy: true},
		{release: "1.1.29", secure: true},
		{release: "1.2.0", secure: true},
		{release: "dev"},
	} {
		t.Run(test.release, func(t *testing.T) {
			if got := UsesSecureHandshake(test.release); got != test.secure {
				t.Fatalf("UsesSecureHandshake(%q) = %t, want %t", test.release, got, test.secure)
			}
			if got := SupportsLegacyHandshake(test.release); got != test.legacy {
				t.Fatalf("SupportsLegacyHandshake(%q) = %t, want %t", test.release, got, test.legacy)
			}
		})
	}
}

func TestKeyedFileReleaseBoundary(t *testing.T) {
	for _, test := range []struct {
		release string
		want    bool
	}{
		{release: "1.1.28", want: false},
		{release: "1.1.29", want: false},
		{release: "1.1.30", want: true},
		{release: "1.2.0", want: true},
		{release: "dev", want: false},
	} {
		if got := SupportsKeyedFiles(test.release); got != test.want {
			t.Errorf("SupportsKeyedFiles(%q) = %t, want %t", test.release, got, test.want)
		}
	}
}

func TestRemoteFileTaskReleaseBoundary(t *testing.T) {
	for _, test := range []struct {
		release string
		want    bool
	}{
		{release: "1.1.56", want: false},
		{release: "1.1.57", want: false},
		{release: "1.1.58", want: true},
		{release: "1.2.0", want: true},
		{release: "dev", want: false},
		{release: "", want: false},
	} {
		if got := SupportsRemoteFileTasks(test.release); got != test.want {
			t.Errorf("SupportsRemoteFileTasks(%q) = %t, want %t", test.release, got, test.want)
		}
	}
}
