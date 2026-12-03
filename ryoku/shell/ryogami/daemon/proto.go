package main

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"syscall"
)

// The wire mirrors the Rust daemon this Go port replaces, which itself mirrored
// ryoku-shell's line pub/sub: one unix socket serves plain verb lines, JSON-RPC
// request lines, `subscribe <topic>` streams, and pushed events after a JSON
// `subscribe` request.

type request struct {
	Method       string          `json:"method"`
	Params       json.RawMessage `json:"params"`
	ID           int64           `json:"id"`
	ConnectionID uint64          `json:"-"`
}

type response struct {
	ID     int64       `json:"id"`
	Result interface{} `json:"result,omitempty"`
	Error  *rpcError   `json:"error,omitempty"`
}

type rpcError struct {
	Code    int    `json:"code"`
	Message string `json:"message"`
}

type event struct {
	Event string      `json:"event"`
	Data  interface{} `json:"data"`
}

func ok(id int64, result interface{}) response {
	return response{ID: id, Result: result}
}

func errResp(id int64, code int, msg string) response {
	return response{ID: id, Error: &rpcError{Code: code, Message: msg}}
}

// params unmarshals the request params into a map; a null/absent params is an
// empty map so lookups stay uniform.
func (r *request) params() map[string]interface{} {
	m := map[string]interface{}{}
	if len(r.Params) > 0 {
		_ = json.Unmarshal(r.Params, &m)
	}
	return m
}

func strParam(p map[string]interface{}, key, def string) string {
	if v, ok := p[key].(string); ok {
		return v
	}
	return def
}

func boolParam(p map[string]interface{}, key string, def bool) bool {
	if v, ok := p[key].(bool); ok {
		return v
	}
	return def
}

func intParam(p map[string]interface{}, key string, def int64) int64 {
	if v, ok := p[key].(float64); ok {
		return int64(v)
	}
	return def
}

func strsParam(p map[string]interface{}, key string) []string {
	out := []string{}
	if a, ok := p[key].([]interface{}); ok {
		for _, v := range a {
			if s, ok := v.(string); ok {
				out = append(out, s)
			}
		}
	}
	return out
}

func socketPath() (string, error) {
	dir := os.Getenv("XDG_RUNTIME_DIR")
	if dir == "" {
		return "", fmt.Errorf("XDG_RUNTIME_DIR is not set; refusing an insecure socket location")
	}
	if !filepath.IsAbs(dir) || filepath.Clean(dir) != dir {
		return "", fmt.Errorf("XDG_RUNTIME_DIR must be an absolute, normalized path")
	}
	info, err := os.Lstat(dir)
	if err != nil {
		return "", fmt.Errorf("inspect XDG_RUNTIME_DIR: %w", err)
	}
	if !info.IsDir() || info.Mode()&os.ModeSymlink != 0 {
		return "", fmt.Errorf("XDG_RUNTIME_DIR must be a real directory")
	}
	if info.Mode().Perm() != 0o700 {
		return "", fmt.Errorf("XDG_RUNTIME_DIR must have mode 0700")
	}
	stat, ok := info.Sys().(*syscall.Stat_t)
	if !ok || int(stat.Uid) != os.Geteuid() {
		return "", fmt.Errorf("XDG_RUNTIME_DIR must be owned by the current user")
	}
	return filepath.Join(dir, "ryogami.sock"), nil
}

func removeStaleSocket(path string) error {
	info, err := os.Lstat(path)
	if os.IsNotExist(err) {
		return nil
	}
	if err != nil {
		return fmt.Errorf("inspect existing daemon socket: %w", err)
	}
	if info.Mode()&os.ModeSocket == 0 {
		return fmt.Errorf("refusing to replace non-socket path %s", path)
	}
	stat, ok := info.Sys().(*syscall.Stat_t)
	if !ok || int(stat.Uid) != os.Geteuid() {
		return fmt.Errorf("refusing to replace a socket not owned by the current user")
	}
	if err := os.Remove(path); err != nil {
		return fmt.Errorf("remove stale daemon socket: %w", err)
	}
	return nil
}
