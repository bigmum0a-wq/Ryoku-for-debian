package main

import (
	"bytes"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

const maxUserFontSize = 100 << 20

// installUserFont imports one user-selected font into the user's XDG font
// directory. It never needs root and accepts only recognizable font files.
func installUserFont(source string) error {
	info, err := os.Stat(source)
	if err != nil {
		return fmt.Errorf("read font file: %w", err)
	}
	if !info.Mode().IsRegular() || info.Size() < 4 || info.Size() > maxUserFontSize {
		return fmt.Errorf("font must be a regular file between 4 bytes and 100 MiB")
	}
	ext := strings.ToLower(filepath.Ext(source))
	switch ext {
	case ".ttf", ".otf", ".ttc", ".otc":
	default:
		return fmt.Errorf("unsupported font format %q; choose .ttf, .otf, .ttc, or .otc", ext)
	}
	data, err := os.ReadFile(source)
	if err != nil {
		return fmt.Errorf("read font file: %w", err)
	}
	header := data[:4]
	if !bytes.Equal(header, []byte{0, 1, 0, 0}) && string(header) != "OTTO" && string(header) != "ttcf" {
		return fmt.Errorf("file does not have a valid TrueType, OpenType, or collection signature")
	}
	dir := filepath.Join(dataHome(), "fonts")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return fmt.Errorf("create user font directory: %w", err)
	}
	destination := filepath.Join(dir, filepath.Base(source))
	if err := atomicWrite(destination, data, 0o644); err != nil {
		return fmt.Errorf("install font: %w", err)
	}
	if output, err := exec.Command("fc-cache", "-f", dir).CombinedOutput(); err != nil {
		return fmt.Errorf("font installed, but fontconfig refresh failed: %w: %s", err, strings.TrimSpace(string(output)))
	}
	fmt.Fprintln(os.Stdout, destination)
	return nil
}
