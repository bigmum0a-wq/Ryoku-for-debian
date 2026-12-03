#!/usr/bin/env bash
# Publish clipboard data without leaving wl-copy inside inir.service.
set -euo pipefail

has_usable_systemd_user_manager() {
  [[ -S "${XDG_RUNTIME_DIR:-}/systemd/private" ]] &&
    command -v systemctl >/dev/null 2>&1 &&
    command -v timeout >/dev/null 2>&1 &&
    timeout 3s systemctl --user show-environment >/dev/null 2>&1
}

selection_args=()
if [[ "${1:-}" == "--primary" ]]; then
  selection_args=(--primary)
  shift
fi

wl_copy_bin="$(command -v wl-copy 2>/dev/null || true)"
[[ -n "$wl_copy_bin" ]] || { echo "wl-copy is not installed" >&2; exit 127; }

runtime_dir="${XDG_RUNTIME_DIR:-}"
[[ -n "$runtime_dir" && "$runtime_dir" == /* && -d "$runtime_dir" && ! -L "$runtime_dir" && -O "$runtime_dir" ]] || {
  echo "A private session runtime directory is required to copy clipboard content" >&2
  exit 1
}
runtime_mode="$(stat -c '%a' -- "$runtime_dir")" || exit 1
[[ "$runtime_mode" =~ ^[0-7]{3,4}$ ]] && (( (8#$runtime_mode & 077) == 0 )) || {
  echo "The session runtime directory is accessible by other users; refusing to store clipboard data there" >&2
  exit 1
}
state_dir="$runtime_dir/inir-clipboard"
(umask 077; mkdir -p "$state_dir")
chmod 0700 "$state_dir"
data_file="$(mktemp "$state_dir/copy.XXXXXX")"
trap 'rm -f -- "$data_file"' EXIT

if (($# > 0)); then
  printf '%s' "$*" > "$data_file"
else
  cat > "$data_file"
fi

# wl-copy is a long-lived Wayland selection owner. Let systemd own the
# foreground process so stopping/restarting iNiR never leaves it in the shell
# cgroup. StandardInput is opened by the manager before systemd-run returns.
if has_usable_systemd_user_manager && command -v systemd-run >/dev/null 2>&1; then
  unit="inir-clipboard-owner-${BASHPID:-$$}-$(date +%s%N)"
  if systemd-run --user --quiet --unit="$unit" --collect --service-type=exec \
      --property="StandardInput=file:$data_file" \
      "$wl_copy_bin" --foreground "${selection_args[@]}"; then
    exit 0
  fi
fi

# Non-systemd user sessions: wl-copy's normal daemon mode is the best fallback.
"$wl_copy_bin" "${selection_args[@]}" < "$data_file"
