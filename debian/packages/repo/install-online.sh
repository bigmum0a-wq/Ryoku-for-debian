#!/usr/bin/env bash
# Install a Ryoku Debian release only after verifying the pinned signing key
# and its detached signature over the exact package list.
set -euo pipefail
umask 077

EXPECTED_FPR="B52B1647EDDCDD6B8801697B13CE090A4EE44ADB"
VER="${RYOKU_VER:-@RYOKU_RELEASE_VERSION@}"
if [[ ! "$VER" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9]+)+$ ]]; then
  echo "Set RYOKU_VER to a release version such as 1.2.4-8-2." >&2
  exit 2
fi
QUICKSHELL_VER="${RYOKU_QUICKSHELL_VERSION:-@RYOKU_QUICKSHELL_VERSION@}"
if [[ ! "$QUICKSHELL_VER" =~ ^[0-9]+\.[0-9]+\.[0-9]+-[0-9A-Za-z.+:~_-]+$ ]]; then
  echo "The fixed Quickshell package version is missing or invalid." >&2
  exit 2
fi
TAG="${RYOKU_RELEASE_TAG:-@RYOKU_RELEASE_TAG@}"
if [[ ! "$TAG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9]+)*$ ]]; then
  echo "The release tag is missing or invalid." >&2
  exit 2
fi

DEFAULT_BASE="https://github.com/bigmum0a-wq/Ryoku-for-debian/releases/download/${TAG}"
BASE_URLS="${RYOKU_RELEASE_URLS:-$DEFAULT_BASE}"
read -r -a BASES <<< "$BASE_URLS"
if ((${#BASES[@]} == 0)); then
  echo "No release download URL was configured." >&2
  exit 2
fi
for base in "${BASES[@]}"; do
  [[ "$base" == https://* && "$base" != *$'\n'* ]] || {
    echo "Release URLs must use HTTPS." >&2
    exit 2
  }
done

for tool in curl gpgv sha256sum dpkg-deb sudo readlink cmp; do
  command -v "$tool" >/dev/null 2>&1 || {
    echo "Required program is missing: $tool" >&2
    exit 127
  }
done

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/ryoku-install.XXXXXXXX")"
chmod 0700 "$WORK_DIR"
trap 'rm -rf -- "$WORK_DIR"' EXIT

download_asset() {
  local filename="$1" dest="$WORK_DIR/$1" base
  for base in "${BASES[@]}"; do
    base="${base%/}"
    printf 'Downloading %s\n' "$filename"
    if curl --fail --silent --show-error --location \
      --proto '=https' --proto-redir '=https' --retry 2 --connect-timeout 15 \
      -o "$dest" "$base/$filename"; then
      return 0
    fi
  done
  printf 'Could not download %s from the configured release URLs.\n' "$filename" >&2
  return 1
}

verify_signed_file() {
  local signature="$1" data="$2" status_file="$WORK_DIR/verify-status"
  if ! gpgv --status-fd 3 --keyring "$WORK_DIR/$KEYRING" \
    "$WORK_DIR/$signature" "$WORK_DIR/$data" 3>"$status_file"; then
    return 1
  fi
  local signer_fpr
  signer_fpr=$(awk '$1 == "[GNUPG:]" && $2 == "VALIDSIG" { print toupper(($12 != "") ? $12 : $3); exit }' "$status_file")
  [[ "$signer_fpr" == "$EXPECTED_FPR" ]]
}

MANIFEST="ryoku-packages-${VER}.sha256"
SIGNATURE="${MANIFEST}.asc"
KEYRING="ryoku-archive-keyring.gpg"
download_asset "$KEYRING"
download_asset "install-online.sh"
download_asset "install-online.sh.asc"
if ! verify_signed_file "install-online.sh.asc" "install-online.sh"; then
  echo "The installer signature is invalid or does not match the pinned Ryoku key." >&2
  exit 1
fi
if [[ ! -f "${BASH_SOURCE[0]}" ]]; then
  echo "Save the signed installer to a file before running it; do not pipe it directly to a shell." >&2
  exit 1
fi
SCRIPT_PATH="$(readlink -f -- "${BASH_SOURCE[0]}")"
if ! cmp -s -- "$SCRIPT_PATH" "$WORK_DIR/install-online.sh"; then
  echo "This installer does not match the signed release copy; nothing was installed." >&2
  exit 1
fi

download_asset "$MANIFEST"
download_asset "$SIGNATURE"

if ! verify_signed_file "$SIGNATURE" "$MANIFEST"; then
  echo "The package manifest signature is invalid; nothing was installed." >&2
  exit 1
fi

declare -a PACKAGES=()
declare -A SEEN=()
HAS_KEYRING=0
HAS_QUICKSHELL=0
while IFS= read -r line || [[ -n "$line" ]]; do
  if [[ ! "$line" =~ ^([0-9a-f]{64})\ \ ((ryoku-[A-Za-z0-9][A-Za-z0-9.+_-]*|quickshell)_[A-Za-z0-9][A-Za-z0-9.+:~_-]*_(all|amd64|arm64)\.deb)$ ]]; then
    echo "The signed package list contains an invalid entry." >&2
    exit 1
  fi
  asset="${BASH_REMATCH[2]}"
  [[ -z "${SEEN[$asset]+present}" ]] || {
    echo "The signed package list contains a duplicate filename." >&2
    exit 1
  }
  SEEN["$asset"]=1
  download_asset "$asset"
  PACKAGES+=("$WORK_DIR/$asset")
  [[ "$asset" == ryoku-archive-keyring_* ]] && HAS_KEYRING=1
  [[ "$asset" == quickshell_* ]] && HAS_QUICKSHELL=1
done < "$WORK_DIR/$MANIFEST"

if ((${#PACKAGES[@]} == 0)) || ((HAS_KEYRING == 0)) || ((HAS_QUICKSHELL == 0)); then
  echo "The signed package list is incomplete or does not contain the keyring and fixed Quickshell packages." >&2
  exit 1
fi

for package in "${PACKAGES[@]}"; do
  package_name=$(dpkg-deb -f "$package" Package)
  package_version=$(dpkg-deb -f "$package" Version)
  expected_version="$VER"
  [[ "$package_name" != quickshell ]] || expected_version="$QUICKSHELL_VER"
  if [[ "$package_version" != "$expected_version" ]]; then
    printf 'Package version mismatch in %s: expected %s, found %s.\n' \
      "$(basename "$package")" "$expected_version" "$package_version" >&2
    exit 1
  fi
done
(cd "$WORK_DIR" && sha256sum -c "$MANIFEST")

echo "Package signatures and checksums verified. Installing the signed packages."
sudo apt-get install -y "${PACKAGES[@]}"

if [[ "${EUID:-$(id -u)}" -ne 0 ]] && command -v ryoku >/dev/null 2>&1; then
  ryoku materialize
fi

printf 'Ryoku %s installed. Run apt update after installation to refresh the new Ryoku source.\n' "$VER"
