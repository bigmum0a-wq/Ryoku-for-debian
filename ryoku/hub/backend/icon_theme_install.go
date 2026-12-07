package main

import (
	"archive/tar"
	"archive/zip"
	"compress/gzip"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
)

const maxIconArchiveBytes int64 = 1 << 30

// installIconThemeFile imports a local icon-theme archive, or a selected
// index.theme from an already unpacked theme, into the user's XDG icon folder.
func installIconThemeFile(source string) error {
	var stage string
	if strings.EqualFold(filepath.Base(source), "index.theme") {
		stage = filepath.Dir(source)
	} else {
		var err error
		stage, err = os.MkdirTemp("", "ryoku-icon-import-")
		if err != nil {
			return err
		}
		defer os.RemoveAll(stage)
		ext := strings.ToLower(source)
		switch {
		case strings.HasSuffix(ext, ".zip"):
			if err := extractIconZip(source, stage); err != nil {
				return err
			}
		case strings.HasSuffix(ext, ".tar.gz"), strings.HasSuffix(ext, ".tgz"):
			if err := extractIconTarGz(source, stage); err != nil {
				return err
			}
		default:
			return fmt.Errorf("choose a ZIP or TAR.GZ archive, or the theme's index.theme file")
		}
	}
	themes, err := findIconThemeDirs(stage)
	if err != nil {
		return err
	}
	if len(themes) == 0 {
		return fmt.Errorf("no valid index.theme was found in the selected file")
	}
	iconHome := filepath.Join(dataHome(), "icons")
	if err := os.MkdirAll(iconHome, 0o755); err != nil {
		return fmt.Errorf("create user icon directory: %w", err)
	}
	installed := 0
	for _, themeDir := range themes {
		name := filepath.Base(themeDir)
		if name == "." || name == ".." || strings.ContainsAny(name, "/\\\x00") {
			return fmt.Errorf("invalid icon theme directory name %q", name)
		}
		staging, err := os.MkdirTemp(iconHome, ".ryoku-import-")
		if err != nil {
			return err
		}
		if err := copyIconTree(themeDir, staging); err != nil {
			_ = os.RemoveAll(staging)
			return err
		}
		destination := filepath.Join(iconHome, name)
		if err := os.RemoveAll(destination); err != nil {
			_ = os.RemoveAll(staging)
			return fmt.Errorf("replace user icon theme %s: %w", name, err)
		}
		if err := os.Rename(staging, destination); err != nil {
			_ = os.RemoveAll(staging)
			return fmt.Errorf("install icon theme %s: %w", name, err)
		}
		installed++
	}
	fmt.Fprintf(os.Stdout, "Installed %d icon theme(s) in %s\n", installed, iconHome)
	return nil
}

func safeIconArchiveName(name string) (string, error) {
	if strings.ContainsRune(name, '\x00') || filepath.IsAbs(filepath.FromSlash(name)) {
		return "", fmt.Errorf("unsafe path in icon archive: %q", name)
	}
	clean := filepath.Clean(filepath.FromSlash(name))
	if clean == "." || clean == ".." || strings.HasPrefix(clean, ".."+string(os.PathSeparator)) {
		return "", fmt.Errorf("unsafe path in icon archive: %q", name)
	}
	return clean, nil
}

func iconArchiveParents(root, name string) error {
	for parent := filepath.Dir(name); parent != "." && parent != string(os.PathSeparator); parent = filepath.Dir(parent) {
		path := filepath.Join(root, parent)
		info, err := os.Lstat(path)
		if os.IsNotExist(err) {
			continue
		}
		if err != nil {
			return err
		}
		if info.Mode()&os.ModeSymlink != 0 || !info.IsDir() {
			return fmt.Errorf("archive path crosses a non-directory entry: %s", parent)
		}
	}
	return nil
}

func safeIconLink(name, target string) (string, error) {
	if target == "" || filepath.IsAbs(filepath.FromSlash(target)) {
		return "", fmt.Errorf("unsafe symlink in icon archive: %s", name)
	}
	clean := filepath.Clean(filepath.Join(filepath.Dir(name), filepath.FromSlash(target)))
	if clean == ".." || strings.HasPrefix(clean, ".."+string(os.PathSeparator)) {
		return "", fmt.Errorf("symlink escapes icon archive: %s", name)
	}
	return target, nil
}

func extractIconZip(source, root string) error {
	archive, err := zip.OpenReader(source)
	if err != nil {
		return fmt.Errorf("open icon archive: %w", err)
	}
	defer archive.Close()
	var total int64
	if len(archive.File) > 100000 {
		return fmt.Errorf("icon archive contains too many entries")
	}
	for _, entry := range archive.File {
		name, err := safeIconArchiveName(entry.Name)
		if err != nil {
			return err
		}
		path := filepath.Join(root, name)
		if err := iconArchiveParents(root, name); err != nil {
			return err
		}
		mode := entry.Mode()
		if mode.IsDir() {
			if err := os.MkdirAll(path, 0o755); err != nil {
				return err
			}
			continue
		}
		r, err := entry.Open()
		if err != nil {
			return err
		}
		if mode&os.ModeSymlink != 0 {
			link, readErr := io.ReadAll(io.LimitReader(r, 4096))
			r.Close()
			if readErr != nil {
				return readErr
			}
			target, err := safeIconLink(name, strings.TrimSpace(string(link)))
			if err != nil {
				return err
			}
			if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
				return err
			}
			if err := os.Symlink(target, path); err != nil {
				return err
			}
			continue
		}
		if !mode.IsRegular() || entry.UncompressedSize64 > uint64(maxIconArchiveBytes) {
			r.Close()
			return fmt.Errorf("unsupported or oversized icon archive entry %s", name)
		}
		total += int64(entry.UncompressedSize64)
		if total > maxIconArchiveBytes {
			r.Close()
			return fmt.Errorf("icon archive expands beyond 1 GiB")
		}
		if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
			r.Close()
			return err
		}
		if err := writeIconArchiveFile(path, r, int64(entry.UncompressedSize64)); err != nil {
			r.Close()
			return err
		}
		r.Close()
	}
	return nil
}

func extractIconTarGz(source, root string) error {
	f, err := os.Open(source)
	if err != nil {
		return err
	}
	defer f.Close()
	gz, err := gzip.NewReader(f)
	if err != nil {
		return fmt.Errorf("open compressed icon archive: %w", err)
	}
	defer gz.Close()
	tr := tar.NewReader(gz)
	var total int64
	entries := 0
	for {
		header, err := tr.Next()
		if err == io.EOF {
			break
		}
		if err != nil {
			return fmt.Errorf("read icon archive: %w", err)
		}
		entries++
		if entries > 100000 {
			return fmt.Errorf("icon archive contains too many entries")
		}
		name, err := safeIconArchiveName(header.Name)
		if err != nil {
			return err
		}
		path := filepath.Join(root, name)
		if err := iconArchiveParents(root, name); err != nil {
			return err
		}
		switch header.Typeflag {
		case tar.TypeDir:
			if err := os.MkdirAll(path, 0o755); err != nil {
				return err
			}
		case tar.TypeReg, tar.TypeRegA:
			if header.Size < 0 || header.Size > maxIconArchiveBytes {
				return fmt.Errorf("oversized icon archive entry %s", name)
			}
			total += header.Size
			if total > maxIconArchiveBytes {
				return fmt.Errorf("icon archive expands beyond 1 GiB")
			}
			if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
				return err
			}
			if err := writeIconArchiveFile(path, tr, header.Size); err != nil {
				return err
			}
		case tar.TypeSymlink:
			target, err := safeIconLink(name, header.Linkname)
			if err != nil {
				return err
			}
			if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
				return err
			}
			if err := os.Symlink(target, path); err != nil {
				return err
			}
		default:
			return fmt.Errorf("unsupported special entry in icon archive: %s", name)
		}
	}
	return nil
}

func writeIconArchiveFile(path string, src io.Reader, size int64) error {
	f, err := os.OpenFile(path, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0o644)
	if err != nil {
		return err
	}
	_, copyErr := io.CopyN(f, src, size)
	closeErr := f.Close()
	if copyErr != nil {
		_ = os.Remove(path)
		return copyErr
	}
	return closeErr
}

func findIconThemeDirs(root string) ([]string, error) {
	var themes []string
	err := filepath.WalkDir(root, func(path string, entry os.DirEntry, walkErr error) error {
		if walkErr != nil {
			return walkErr
		}
		if entry.IsDir() || entry.Name() != "index.theme" {
			return nil
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		if !strings.Contains(string(data), "[Icon Theme]") {
			return nil
		}
		themes = append(themes, filepath.Dir(path))
		return nil
	})
	return themes, err
}

func copyIconTree(source, destination string) error {
	return filepath.WalkDir(source, func(path string, entry os.DirEntry, walkErr error) error {
		if walkErr != nil {
			return walkErr
		}
		rel, err := filepath.Rel(source, path)
		if err != nil {
			return err
		}
		if rel == "." {
			return nil
		}
		dest := filepath.Join(destination, rel)
		info, err := os.Lstat(path)
		if err != nil {
			return err
		}
		switch {
		case info.IsDir():
			return os.MkdirAll(dest, 0o755)
		case info.Mode()&os.ModeSymlink != 0:
			target, err := os.Readlink(path)
			if err != nil {
				return err
			}
			if _, err := safeIconLink(rel, target); err != nil {
				return err
			}
			return os.Symlink(target, dest)
		case info.Mode().IsRegular():
			if err := os.MkdirAll(filepath.Dir(dest), 0o755); err != nil {
				return err
			}
			in, err := os.Open(path)
			if err != nil {
				return err
			}
			out, err := os.OpenFile(dest, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0o644)
			if err != nil {
				in.Close()
				return err
			}
			_, copyErr := io.Copy(out, in)
			inErr, outErr := in.Close(), out.Close()
			if copyErr != nil {
				return copyErr
			}
			if inErr != nil {
				return inErr
			}
			return outErr
		default:
			return fmt.Errorf("unsupported special file in icon theme: %s", rel)
		}
	})
}
