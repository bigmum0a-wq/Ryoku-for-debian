#!/usr/bin/env bash
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ -n "${INIR_VENV:-}" ]]; then
    _ii_venv="$INIR_VENV"
elif [[ -n "${ILLOGICAL_IMPULSE_VIRTUAL_ENV:-}" ]]; then
    _ii_venv="$ILLOGICAL_IMPULSE_VIRTUAL_ENV"
else
    _ii_venv="$HOME/.local/state/quickshell/.venv"
fi
# Support a literal home-relative path without evaluating environment content.
case "$_ii_venv" in
    '~') _ii_venv="$HOME" ;;
    \~/*) _ii_venv="$HOME/${_ii_venv:2}" ;;
esac

# Use iNiR's environment when it contains the image libraries; Debian package
# installs provide the same libraries through python3-opencv/python3-numpy.
for _ii_python in "$_ii_venv/bin/python3" "$_ii_venv/bin/python"; do
    if [[ -x "$_ii_python" ]] && "$_ii_python" -c 'import cv2, numpy' >/dev/null 2>&1; then
        exec "$_ii_python" "$SCRIPT_DIR/least_busy_region.py" "$@"
    fi
done

if command -v python3 >/dev/null 2>&1 \
    && python3 -c 'import cv2, numpy' >/dev/null 2>&1; then
    exec python3 "$SCRIPT_DIR/least_busy_region.py" "$@"
fi

printf '%s\n' 'Wallpaper region sampling needs Python OpenCV and NumPy. Install python3-opencv and python3-numpy, or provide an iNiR environment containing cv2 and numpy.' >&2
exit 127
