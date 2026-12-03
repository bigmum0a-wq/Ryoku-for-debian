package host

import (
	"fmt"
	"os"
	"path/filepath"
	"syscall"
)

// PrivateRuntimePath resolves a single filename inside the current user's
// private XDG runtime directory. Ryoku IPC sockets and session locks must not
// fall back to predictable paths in the shared /tmp directory.
func PrivateRuntimePath(name string) (string, error) {
	if name == "" || filepath.Base(name) != name || name == "." || name == ".." {
		return "", fmt.Errorf("invalid runtime path name")
	}
	dir := os.Getenv("XDG_RUNTIME_DIR")
	if err := privateRuntimeDir(dir); err != nil {
		return "", err
	}
	return filepath.Join(dir, name), nil
}

func privateRuntimeDir(dir string) error {
	if dir == "" {
		return fmt.Errorf("XDG_RUNTIME_DIR is not set")
	}
	if !filepath.IsAbs(dir) || filepath.Clean(dir) != dir {
		return fmt.Errorf("XDG_RUNTIME_DIR must be absolute and normalized")
	}
	info, err := os.Lstat(dir)
	if err != nil {
		return fmt.Errorf("inspect XDG_RUNTIME_DIR: %w", err)
	}
	if !info.IsDir() || info.Mode()&os.ModeSymlink != 0 || info.Mode().Perm() != 0o700 {
		return fmt.Errorf("XDG_RUNTIME_DIR must be a real directory with mode 0700")
	}
	stat, ok := info.Sys().(*syscall.Stat_t)
	if !ok || int(stat.Uid) != os.Geteuid() {
		return fmt.Errorf("XDG_RUNTIME_DIR must be owned by the current user")
	}
	return nil
}
