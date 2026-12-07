#!/usr/bin/env bash
# Install the source package's complete Build-Depends on a Debian-family host.
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)

if (( EUID != 0 )); then
	exec sudo -E bash "$0" "$@"
fi

SOURCES_FILE=/etc/apt/sources.list.d/ryoku-debian-build.sources
PREFERENCES_FILE=/etc/apt/preferences.d/ryoku-debian-fallback

# Parrot remains preferred. Debian Trixie and its backports fill only packages
# that Parrot does not provide, including version-matched development headers.
# Do not add suites that are already configured: duplicate APT targets produce
# warnings on every update and make the build host's package sources confusing.
has_debian_suite() {
	local suite=$1 file
	for file in /etc/apt/sources.list /etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources; do
		[[ -r $file ]] || continue
		if [[ $file == *.sources ]]; then
			grep -Eq "^[[:space:]]*Suites:[^#]*[[:space:]]${suite}([[:space:]]|$)" "$file" && return 0
		else
			grep -Eq "^[[:space:]]*deb(-src)?[[:space:]].*[[:space:]]${suite}([[:space:]]|$)" "$file" && return 0
		fi
	done
	return 1
}

if [[ ! -e $SOURCES_FILE ]]; then
	missing_suites=()
	has_debian_suite trixie || missing_suites+=(trixie)
	has_debian_suite trixie-backports || missing_suites+=(trixie-backports)
	if ((${#missing_suites[@]})); then
		cat >"$SOURCES_FILE" <<EOF
Types: deb
URIs: https://deb.debian.org/debian
Suites: ${missing_suites[*]}
Components: main
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF
	fi
fi

if [[ ! -e $PREFERENCES_FILE ]]; then
	cat >"$PREFERENCES_FILE" <<'EOF'
Package: *
Pin: origin "deb.debian.org"
Pin-Priority: 100
EOF
fi

apt-get update
if ! command -v mk-build-deps >/dev/null 2>&1; then
	apt-get install -y devscripts
fi

# These development packages require an exact match with their installed
# runtime libraries. Prefer the host's versions (Parrot or Debian backports)
# instead of letting APT choose an older Trixie development package.
gbm_version=$(dpkg-query -W -f='${Version}' libgbm1 2>/dev/null || true)
if [[ -n $gbm_version ]]; then
	apt-get install -y "libgbm-dev=$gbm_version"
fi

pipewire_version=$(dpkg-query -W -f='${Version}' libpipewire-0.3-0t64 2>/dev/null || true)
if [[ -n $pipewire_version ]]; then
	apt-get install -y \
		"libpipewire-0.3-dev=$pipewire_version" \
		"libspa-0.2-dev=$pipewire_version"
fi

WORK_DIR=$(mktemp -d)
trap 'rm -rf -- "$WORK_DIR"' EXIT
cd "$WORK_DIR"
mk-build-deps --install --remove \
	--tool 'apt-get -y --no-install-recommends' \
	"$REPO_ROOT/debian/control"
