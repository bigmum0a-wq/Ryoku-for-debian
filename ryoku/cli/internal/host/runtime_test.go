package host

import (
	"os"
	"path/filepath"
	"testing"
)

func TestPrivateRuntimePathAcceptsPrivateOwnedRuntimeDir(t *testing.T) {
	dir := t.TempDir()
	if err := os.Chmod(dir, 0o700); err != nil {
		t.Fatal(err)
	}
	t.Setenv("XDG_RUNTIME_DIR", dir)

	got, err := PrivateRuntimePath("ryoku-shell.sock")
	if err != nil {
		t.Fatal(err)
	}
	if want := filepath.Join(dir, "ryoku-shell.sock"); got != want {
		t.Fatalf("PrivateRuntimePath() = %q, want %q", got, want)
	}
}

func TestPrivateRuntimePathRejectsInsecureRuntimeDirs(t *testing.T) {
	tests := []struct {
		name  string
		setup func(t *testing.T) string
	}{
		{
			name: "group accessible",
			setup: func(t *testing.T) string {
				dir := t.TempDir()
				if err := os.Chmod(dir, 0o750); err != nil {
					t.Fatal(err)
				}
				return dir
			},
		},
		{
			name: "symlink",
			setup: func(t *testing.T) string {
				target := t.TempDir()
				if err := os.Chmod(target, 0o700); err != nil {
					t.Fatal(err)
				}
				link := filepath.Join(t.TempDir(), "runtime")
				if err := os.Symlink(target, link); err != nil {
					t.Fatal(err)
				}
				return link
			},
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			t.Setenv("XDG_RUNTIME_DIR", tt.setup(t))
			if got, err := PrivateRuntimePath("ryoku-shell.sock"); err == nil {
				t.Fatalf("PrivateRuntimePath() = %q, want error", got)
			}
		})
	}
}
