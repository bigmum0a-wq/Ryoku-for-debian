#!/usr/bin/env bash
# Build and index the Ryoku Debian APT repository and .deb packages.
set -euo pipefail
umask 0022

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/../../.." && pwd)

PUBLISH_OUT_DIR=${RYOKU_DEB_OUT:-$SCRIPT_DIR/out}
SOURCE_PKGVER=$(sed -n '1s/^ryoku (\([^)]*\)).*/\1/p' "$REPO_ROOT/debian/changelog")
PKGVER=${RYOKU_PKGVER:-$SOURCE_PKGVER}
[ -n "$PKGVER" ] || { printf 'build-deb-repo: error: could not read package version from debian/changelog\n' >&2; exit 1; }
SUITE=${RYOKU_DEB_SUITE:-trixie}
ARCH=${RYOKU_DEB_ARCH:-amd64}
CODENAME=$(tr -d '[:space:]' < "$REPO_ROOT/CODENAME" 2>/dev/null || echo "Amaterasu")
if [ -n "${GITHUB_SHA:-}" ]; then
  COMMIT="$GITHUB_SHA"
elif git -C "$REPO_ROOT" diff --quiet HEAD -- 2>/dev/null; then
  COMMIT=$(git -C "$REPO_ROOT" rev-parse HEAD 2>/dev/null || echo "unknown")
else
  COMMIT="unknown"
fi

export RYOKU_SRC="$REPO_ROOT"
export RYOKU_PKGVER="$PKGVER"
export RYOKU_DISTRO="debian"
# Containerized CI checkouts can trigger git safe.directory errors during `go build`.
export GOFLAGS="${GOFLAGS:+${GOFLAGS} }-buildvcs=false"

log() { printf '\033[1;35m::\033[0m %s\n' "$*"; }
die() { printf 'build-deb-repo: error: %s\n' "$*" >&2; exit 1; }

for tool in dpkg-deb dpkg-scanpackages gzip go gpg curl sha256sum; do
  command -v "$tool" >/dev/null || die "missing required build tool: $tool"
done

mkdir -p "$(dirname "$PUBLISH_OUT_DIR")"
OUT_DIR=$(mktemp -d "${PUBLISH_OUT_DIR}.staging.XXXXXX")
BACKUP_OUT_DIR=""
POOL_DIR="$OUT_DIR/pool/main/r/ryoku"
DISTS_DIR="$OUT_DIR/dists/$SUITE/main/binary-$ARCH"
WORK_DIR=$(mktemp -d)
cleanup() {
  [ -z "$WORK_DIR" ] || rm -rf "$WORK_DIR"
  [ -z "$OUT_DIR" ] || rm -rf "$OUT_DIR"
  if [ -n "$BACKUP_OUT_DIR" ] && [ -d "$BACKUP_OUT_DIR" ] && [ ! -e "$PUBLISH_OUT_DIR" ]; then
    mv "$BACKUP_OUT_DIR" "$PUBLISH_OUT_DIR" || true
  fi
}
trap cleanup EXIT

log "Output dir -> $PUBLISH_OUT_DIR (staged until the build completes)"
mkdir -p "$POOL_DIR" "$DISTS_DIR" "$WORK_DIR/build"

# Debian stable's v4l2loopback 0.15.0 does not build against the newer Parrot
# 7.x kernels (its V4L2 handle and timer APIs are stale). Debian's 0.15.4
# package carries upstream's kernel compatibility fixes. Import the Debian
# package into Ryoku's signed APT pool so a phone setup upgrades the broken
# stable package without adding a foreign distribution source.
V4L2LOOPBACK_VERSION=0.15.4-2
V4L2LOOPBACK_DEB="v4l2loopback-dkms_${V4L2LOOPBACK_VERSION}_all.deb"
V4L2LOOPBACK_SHA256=4505033d032882133951a4ee56c780200477f38e8f0800a51358e96a3ef01da2
V4L2LOOPBACK_URL="https://deb.debian.org/debian/pool/main/v/v4l2loopback/$V4L2LOOPBACK_DEB"
curl -fL --retry 3 --retry-delay 2 "$V4L2LOOPBACK_URL" -o "$POOL_DIR/$V4L2LOOPBACK_DEB" \
  || die "could not fetch Debian's v4l2loopback-dkms $V4L2LOOPBACK_VERSION"
printf '%s  %s\n' "$V4L2LOOPBACK_SHA256" "$POOL_DIR/$V4L2LOOPBACK_DEB" | sha256sum -c - >/dev/null \
  || die "Debian v4l2loopback-dkms checksum mismatch"
log "Imported Debian v4l2loopback-dkms $V4L2LOOPBACK_VERSION (checksum verified)"

# Debian Trixie does not provide the GPU Screen Recorder CLI required by
# Ryoku's Recording page. Rebuild Debian's signed Forky source package against
# the target builder libraries so the published .deb depends on Trixie ABI,
# not Forky's newer FFmpeg runtime. Source tarball and Debian packaging are
# pinned independently and the .dsc hash is pinned as well.
GPU_SR_VERSION="5.13.8-2"
GPU_SR_DEB_VERSION="5.13.8-2+ryoku2"
GPU_SR_TMP="$WORK_DIR/gpu-screen-recorder-source"
GPU_SR_SOURCE_URL="https://deb.debian.org/debian/pool/main/g/gpu-screen-recorder"
GPU_SR_DSC="$WORK_DIR/gpu-screen-recorder_${GPU_SR_VERSION}.dsc"
curl -fL --retry 3 --retry-delay 2 "$GPU_SR_SOURCE_URL/gpu-screen-recorder_${GPU_SR_VERSION}.dsc" -o "$GPU_SR_DSC" \
  || die "could not fetch Debian's gpu-screen-recorder source descriptor"
printf '%s  %s\n' 'ad887a310d9ee70b6ad14fa7be0b4e3ec2f3dbbaccd1929c2903441c1c6215d7' "$GPU_SR_DSC" | sha256sum -c - >/dev/null \
  || die "Debian gpu-screen-recorder source descriptor checksum mismatch"
for source_file in \
  "gpu-screen-recorder_5.13.8.orig.tar.gz" \
  "gpu-screen-recorder_${GPU_SR_VERSION}.debian.tar.xz"; do
  curl -fL --retry 3 --retry-delay 2 "$GPU_SR_SOURCE_URL/$source_file" -o "$WORK_DIR/$source_file" \
    || die "could not fetch Debian gpu-screen-recorder source file $source_file"
done
printf '%s  %s\n' \
  '62dfdf2eb1d8f700267668efede3f26cbeb424034a2ae740adbca49e064117b7' "$WORK_DIR/gpu-screen-recorder_5.13.8.orig.tar.gz" \
  'aa0fa6582932edfda3ec67faee69e556026e45dca630e721974b7ae3f7e2c726' "$WORK_DIR/gpu-screen-recorder_${GPU_SR_VERSION}.debian.tar.xz" \
  | sha256sum -c - >/dev/null || die "Debian gpu-screen-recorder source checksum mismatch"
dpkg-source -x "$GPU_SR_DSC" "$GPU_SR_TMP" >/dev/null || die "could not unpack Debian gpu-screen-recorder source"
sed -i "1s/(${GPU_SR_VERSION})/(${GPU_SR_DEB_VERSION})/" "$GPU_SR_TMP/debian/changelog"
(cd "$GPU_SR_TMP" && dpkg-buildpackage -us -uc -b) \
  || die "could not rebuild Debian gpu-screen-recorder against this host's Trixie-compatible libraries"
GPU_SR_COUNT=0
for binary in "$WORK_DIR"/gpu-screen-recorder*_*.deb; do
  [ -f "$binary" ] || continue
  if [[ "${binary##*/}" == gpu-screen-recorder-service_* ]]; then
    # Debian enables this user service through default.target, which makes it
    # start in every desktop (including KDE). The Ryoku recording UI starts
    # captures on demand, so retain a session gate but never enable the unit.
    GPU_SR_PATCH_ROOT="$WORK_DIR/gpu-screen-recorder-service-patched"
    GPU_SR_UNPACKED="$GPU_SR_PATCH_ROOT/unpacked"
    GPU_SR_PATCHED="$GPU_SR_PATCH_ROOT/${binary##*/}"
    mkdir -p "$GPU_SR_PATCH_ROOT"
    dpkg-deb --raw-extract "$binary" "$GPU_SR_UNPACKED" \
      || die "could not unpack GPU Screen Recorder service package for the Ryoku session gate"
    GPU_SR_UNIT="$GPU_SR_UNPACKED/usr/lib/systemd/user/gpu-screen-recorder.service"
    [ -f "$GPU_SR_UNIT" ] || die "GPU Screen Recorder user unit is missing"
    sed -i '/^\[Unit\]$/a ConditionEnvironment=RYOKU_SESSION_KEY\nPartOf=ryoku-session.target\nAfter=graphical-session.target' "$GPU_SR_UNIT"
    # The Ryoku recording UI starts captures on demand; this upstream service
    # owns a continuous 60-fps replay buffer and must never auto-start.
    sed -i '/^\[Install\]$/,$d' "$GPU_SR_UNIT"
    grep -q '^ConditionEnvironment=RYOKU_SESSION_KEY$' "$GPU_SR_UNIT" \
      || die "GPU Screen Recorder service is missing its Ryoku session gate"
    GPU_SR_POSTINST="$GPU_SR_UNPACKED/DEBIAN/postinst"
    cat >"$GPU_SR_POSTINST" <<'POSTINST'
#!/bin/sh
set -e
case "$1" in
  configure|upgrade|now|abort-upgrade|abort-remove|abort-deconfigure)
    if [ -z "$DPKG_ROOT" ] && [ -x /usr/bin/deb-systemd-helper ]; then
      # Remove the upstream default.target link from installations of Ryoku 1.
      # This continuous replay buffer is not started by the desktop package.
      deb-systemd-helper --user disable 'gpu-screen-recorder.service' >/dev/null || true
    fi
    ;;
esac
exit 0
POSTINST
    chmod 755 "$GPU_SR_POSTINST"
    dpkg-deb --root-owner-group --build "$GPU_SR_UNPACKED" "$GPU_SR_PATCHED" >/dev/null \
      || die "could not repack GPU Screen Recorder service with the Ryoku session gate"
    cp "$GPU_SR_PATCHED" "$POOL_DIR/"
  else
    cp "$binary" "$POOL_DIR/"
  fi
  GPU_SR_COUNT=$((GPU_SR_COUNT + 1))
done
[ "$GPU_SR_COUNT" -gt 0 ] || die "Debian gpu-screen-recorder build produced no binary packages"
log "Rebuilt Debian gpu-screen-recorder source against host libraries ($GPU_SR_COUNT packages)"

# Helper function to package a deb
package_deb() {
  local pkg_name=$1
  local pkg_arch=$2
  local pkg_deps=$3
  local pkg_desc=$4
  local staging_dir=$5

  mkdir -p "$staging_dir/DEBIAN"
  cat << EOF > "$staging_dir/DEBIAN/control"
Package: $pkg_name
Version: $PKGVER
Section: x11
Priority: optional
Architecture: $pkg_arch
Maintainer: Ryoku Debian Maintainers <packaging@ryoku.dev>
Depends: $pkg_deps
Description: $pkg_desc
 This package provides a Ryoku component for Debian-family systems.
EOF

  # Source checkouts can preserve group-write bits, and the caller's umask may
  # differ from CI. Keep installed files non-writable by group/other accounts;
  # QML shared modules need read permission but are not executable programs.
  chmod -R go-w "$staging_dir"
  find "$staging_dir" -type f -name '*.so' -exec chmod 0644 {} +

  local deb_file="$POOL_DIR/${pkg_name}_${PKGVER}_${pkg_arch}.deb"
  dpkg-deb --root-owner-group --build "$staging_dir" "$deb_file"
  log "Created: $(basename "$deb_file")"
}

# Quickshell 0.3.0 has a confirmed IPC-handler destruction crash. Ship the
# upstream 0.3.2 release, compiled against this Debian builder's Qt ABI, so
# every Ryoku install receives the fixed implementation instead of whatever
# version happens to be in the host distribution repository.
log "Building pinned Quickshell 0.3.2 with the IPC lifecycle fix"
RYOKU_QUICKSHELL_WORK_DIR="$WORK_DIR/quickshell" \
RYOKU_QUICKSHELL_POOL_DIR="$POOL_DIR" \
RYOKU_DEB_ARCH="$ARCH" \
  bash "$SCRIPT_DIR/build-quickshell-deb.sh"
QUICKSHELL_PKGVER=$(dpkg-deb --field "$POOL_DIR"/quickshell_*.deb Version)
[ -n "$QUICKSHELL_PKGVER" ] || die "the fixed Quickshell package version could not be read"

# 1. ryoku-archive-keyring
log "Building ryoku-archive-keyring"
KEYRING_DIR="$WORK_DIR/keyring"
mkdir -p "$KEYRING_DIR/usr/share/keyrings" "$KEYRING_DIR/etc/apt/sources.list.d"
PUBKEY="$REPO_ROOT/keys/ryoku-debian-release.pub.asc"
EXPECTED_FPR="B52B1647EDDCDD6B8801697B13CE090A4EE44ADB"
[ -s "$PUBKEY" ] || die "Debian repository public key is missing"
PUBKEY_FPR=$(gpg --batch --with-colons --show-keys "$PUBKEY" | awk -F: '$1 == "fpr" { print toupper($10); exit }')
[ "$PUBKEY_FPR" = "$EXPECTED_FPR" ] || die "Debian repository public key fingerprint does not match the pinned release key"
gpg --batch --dearmor < "$PUBKEY" > "$KEYRING_DIR/usr/share/keyrings/ryoku-archive-keyring.gpg"
chmod 0644 "$KEYRING_DIR/usr/share/keyrings/ryoku-archive-keyring.gpg"
install -Dm644 "$PUBKEY" "$OUT_DIR/ryoku-debian-release.pub.asc"
cat << 'EOF' > "$KEYRING_DIR/etc/apt/sources.list.d/ryoku.sources"
# Ryoku Debian APT repository (GitHub Pages mirror)
Types: deb
URIs: https://bigmum0a-wq.github.io/Ryoku-for-debian/apt
Suites: trixie
Components: main
Signed-By: /usr/share/keyrings/ryoku-archive-keyring.gpg
EOF
mkdir -p "$KEYRING_DIR/DEBIAN"
cat << 'EOF' > "$KEYRING_DIR/DEBIAN/postinst"
#!/bin/sh
set -eu

# Before the deb822 source file shipped in 1.2.4-8-11, the install page
# created ryoku.list. Remove only that exact legacy Ryoku entry so upgrades
# do not leave APT reading the same repository twice. Preserve custom entries.
legacy=/etc/apt/sources.list.d/ryoku.list
if [ -f "$legacy" ] && grep -Eq '^[[:space:]]*deb[[:space:]].*https://bigmum0a-wq.github.io/Ryoku-for-debian/apt([[:space:]]|$)' "$legacy"; then
  if ! grep -Ev '^[[:space:]]*(#|$|deb[[:space:]].*https://bigmum0a-wq.github.io/Ryoku-for-debian/apt([[:space:]]|$))' "$legacy" | grep -q .; then
    rm -f "$legacy"
  fi
fi
exit 0
EOF
chmod 0755 "$KEYRING_DIR/DEBIAN/postinst"
package_deb "ryoku-archive-keyring" "all" "gpg" \
  "GnuPG archive key and apt sources list for Ryoku Debian repository" "$KEYRING_DIR"

# Ship the official Validity-RS Debian packages in our signed index so a fresh
# Ryoku install can resolve them in the same APT transaction as ryoku-desktop.
# Versions and hashes below were checked against the upstream repository's
# signed Packages index. Keep the upstream keyring package installed so later
# daemon updates continue to come from the Validity-RS APT origin.
log "Adding the verified Validity-RS fingerprint driver"
VALIDITY_REPO="https://validity-rs.github.io/apt"
VALIDITY_DAEMON="validity-daemon_0.1.1-1_amd64.deb"
VALIDITY_KEYRING="validity-rs-archive-keyring_2026.10.25_all.deb"
curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
  --retry 3 --connect-timeout 15 --max-time 180 \
  --output "$POOL_DIR/$VALIDITY_DAEMON" \
  "$VALIDITY_REPO/pool/trixie/main/v/validity-daemon/$VALIDITY_DAEMON"
printf '%s  %s\n' \
  'e3f80954d0d2f923879fa7bf1adda1ab1d270bd213a242bbb5d9a2a4f4552a9e' \
  "$POOL_DIR/$VALIDITY_DAEMON" | sha256sum --check --status \
  || die "Validity-RS daemon package checksum mismatch"
curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
  --retry 3 --connect-timeout 15 --max-time 180 \
  --output "$POOL_DIR/$VALIDITY_KEYRING" \
  "$VALIDITY_REPO/pool/trixie/main/v/validity-rs-archive-keyring/$VALIDITY_KEYRING"
printf '%s  %s\n' \
  'a6d42c9ec54698bd4d617e2fc72ce15c8541af31a69ce2bace92349ceb8ec0c1' \
  "$POOL_DIR/$VALIDITY_KEYRING" | sha256sum --check --status \
  || die "Validity-RS keyring package checksum mismatch"
install -Dm644 "$KEYRING_DIR/usr/share/keyrings/ryoku-archive-keyring.gpg" \
  "$OUT_DIR/ryoku-archive-keyring.gpg"

# 2. ryoku-cli (CLI + ryoku-host)
log "Building ryoku-cli"
CLI_DIR="$WORK_DIR/cli"
CLI_BUILD="$WORK_DIR/build/cli"
mkdir -p "$CLI_DIR" "$CLI_BUILD"
RYOKU_BUILD_DIR="$CLI_BUILD" "$REPO_ROOT/release/packages/ryoku/payload.sh" build
RYOKU_BUILD_DIR="$CLI_BUILD" "$REPO_ROOT/release/packages/ryoku/payload.sh" install "$CLI_DIR" systemd
install -Dm644 "$REPO_ROOT/debian/packages/translations.tsv" "$CLI_DIR/usr/share/ryoku/packages/debian.tsv"
package_deb "ryoku-cli" "$ARCH" "apt, dpkg, systemd" \
  "Ryoku Desktop Control Plane and Host Abstraction" "$CLI_DIR"

# 3. ryoku-shell
log "Building ryoku-shell"
SHELL_DIR="$WORK_DIR/shell"
SHELL_BUILD="$WORK_DIR/build/shell"
mkdir -p "$SHELL_DIR" "$SHELL_BUILD"
if ! pkg-config --exists wayland-protocols wayland-client libavformat libavcodec libavutil libswscale 2>/dev/null; then
  die "cannot build ryoku-shell: install wayland-protocols, libwayland-dev, libavformat-dev, libavcodec-dev, libavutil-dev, and libswscale-dev for this target distro; refusing to package a stub live-wallpaper player"
fi
RYOKU_BUILD_DIR="$SHELL_BUILD" "$REPO_ROOT/release/packages/ryoku-shell/payload.sh" build
RYOKU_BUILD_DIR="$SHELL_BUILD" "$REPO_ROOT/release/packages/ryoku-shell/payload.sh" install "$SHELL_DIR" systemd
# Build and package ryogami & ryoku-hub so wallpaper daemon and Hub backend are always in /usr/bin
log "Building ryogami"
( cd "$REPO_ROOT/ryoku/shell/ryogami/daemon" && CGO_ENABLED=0 go build -trimpath -ldflags='-s -w' -o "$SHELL_DIR/usr/bin/ryogami" . )
chmod 755 "$SHELL_DIR/usr/bin/ryogami"
# The daemon launches qs -c Ryogami. Ship the matching Qt Quick module beside
# the system import path; without it, wallpaper apply works but the picker
# fails to load its Ryoku.Ryogami import on a clean installation.
RYOGAMI_PICKER_BUILD="$SHELL_BUILD/ryogami-picker-build" \
  "$REPO_ROOT/ryoku/shell/ryogami/picker/build.sh" "$SHELL_BUILD/ryogami-picker-qml"
RYOGAMI_PICKER_MODULE="$SHELL_BUILD/ryogami-picker-qml/Ryoku/Ryogami"
[ -s "$RYOGAMI_PICKER_MODULE/qmldir" ] || die "Ryogami picker build produced no qmldir; refusing to ship an unloaded wallpaper picker"
find "$RYOGAMI_PICKER_MODULE" -maxdepth 1 -type f -name '*.so' -print -quit | grep -q . || \
  die "Ryogami picker build produced no native QML plugin; refusing to ship an unloaded wallpaper picker"
install -d "$SHELL_DIR/usr/lib/qt6/qml/Ryoku"
cp -a "$RYOGAMI_PICKER_MODULE" \
  "$SHELL_DIR/usr/lib/qt6/qml/Ryoku/Ryogami"
chmod -R u=rwX,go=rX "$SHELL_DIR/usr/lib/qt6/qml/Ryoku/Ryogami"
# The daemon's `ryogami wallpaper ui` command launches qs with this entrypoint.
# The QML plugin alone cannot open the picker, so include the entrypoint and
# desktop launcher in the Debian package as the upstream payload does.
install -Dm644 "$REPO_ROOT/ryoku/shell/ryogami/picker/shell.qml" \
  "$SHELL_DIR/usr/share/ryogami/shell.qml"
install -Dm644 "$REPO_ROOT/ryoku/shell/ryogami/picker/data/ryogami.desktop" \
  "$SHELL_DIR/usr/share/applications/ryogami.desktop"
install -Dm644 "$REPO_ROOT/ryoku/shell/ryogami/picker/LICENSE" \
  "$SHELL_DIR/usr/share/licenses/ryogami/LICENSE"
install -Dm644 "$REPO_ROOT/ryoku/shell/ryogami/picker/NOTICE" \
  "$SHELL_DIR/usr/share/licenses/ryogami/NOTICE"
log "Building ryoku-hub"
( cd "$REPO_ROOT/ryoku/hub/backend" && CGO_ENABLED=0 go build -trimpath -ldflags='-s -w' -o "$SHELL_DIR/usr/bin/ryoku-hub" . )
chmod 755 "$SHELL_DIR/usr/bin/ryoku-hub"
[ -x "$SHELL_DIR/usr/bin/ryoku-livewall" ] || \
  die "ryoku-shell build produced no live-wallpaper player; refusing to ship a still-only package"
ln -sfn ryoku-livewall "$SHELL_DIR/usr/bin/ryogami-live"
[ -x "$SHELL_DIR/usr/bin/ryogami-live" ] || \
  die "live-wallpaper command ryogami-live is missing or not executable"

# Build and package ryoku-rashin (AI assistant backend, usage collectors, systemd units)
log "Building ryoku-rashin"
( cd "$REPO_ROOT/ryoku/rashin/backend" && CGO_ENABLED=0 go build -trimpath -mod=vendor -ldflags='-s -w' -o "$SHELL_DIR/usr/bin/ryoku-rashin" . )
chmod 755 "$SHELL_DIR/usr/bin/ryoku-rashin"
ln -sfn ryoku-rashin "$SHELL_DIR/usr/bin/rashin"
"$SHELL_DIR/usr/bin/ryoku-rashin" repo-index "$REPO_ROOT" "$SHELL_DIR/usr/share/ryoku/rashin/ryoku-repo.md"
for file in "$REPO_ROOT"/ryoku/rashin/skills/ryoku/*.md; do
  [ -f "$file" ] && install -Dm644 "$file" "$SHELL_DIR/usr/share/ryoku/skills/ryoku/$(basename "$file")"
done
for file in "$REPO_ROOT"/ryoku/rashin/wiki/*.md; do
  [ -f "$file" ] && install -Dm644 "$file" "$SHELL_DIR/usr/share/ryoku/rashin/wiki/$(basename "$file")"
done
for collector in ryoku-ai-usage claude-usage codex-usage opencode-usage; do
  [ -f "$REPO_ROOT/ryoku/rashin/usage/$collector" ] && \
    install -Dm755 "$REPO_ROOT/ryoku/rashin/usage/$collector" "$SHELL_DIR/usr/bin/$collector"
done
for unit in ryoku-rashin.service ryoku-prowl.service ryoku-ai-usage.service ryoku-ai-usage.timer; do
  [ -f "$REPO_ROOT/ryoku/rashin/systemd/$unit" ] && \
    install -Dm644 "$REPO_ROOT/ryoku/rashin/systemd/$unit" "$SHELL_DIR/usr/lib/systemd/user/$unit"
done
if pkg-config --exists gtk+-3.0 2>/dev/null; then
  cmake -S "$REPO_ROOT/ryoku/rashin/app" -B "$SHELL_BUILD/rashin-app-build" -G Ninja -DCMAKE_BUILD_TYPE=Release
  cmake --build "$SHELL_BUILD/rashin-app-build"
  install -Dm755 "$SHELL_BUILD/rashin-app-build/rashin-app" "$SHELL_DIR/usr/bin/rashin-app"
  install -Dm644 "$REPO_ROOT/ryoku/rashin/app/rashin-app.desktop" "$SHELL_DIR/usr/share/applications/rashin-app.desktop"
  install -Dm644 "$REPO_ROOT/ryoku/rashin/app/logo.svg" "$SHELL_DIR/usr/share/icons/hicolor/scalable/apps/rashin-app.svg"
fi

package_deb "ryoku-shell" "$ARCH" "quickshell (>= $QUICKSHELL_PKGVER), bash, libc6 (>= 2.34), python3:any, python3-gi, libnotify-bin, python3-numpy, python3-opencv, zenity, ffmpeg, libwayland-client0, qml6-module-qtmultimedia, qml6-module-qtquick-controls, qml6-module-qtquick-layouts, qml6-module-qtquick-effects, qml6-module-qt-labs-folderlistmodel" \
  "Ryoku Desktop Shell IPC and supervision daemon" "$SHELL_DIR"

# 4. ryoku-palette-bridge
log "Building ryoku-palette-bridge"
PALETTE_DIR="$WORK_DIR/palette"
PALETTE_BUILD="$WORK_DIR/build/palette"
mkdir -p "$PALETTE_DIR" "$PALETTE_BUILD"
RYOKU_BUILD_DIR="$PALETTE_BUILD" "$REPO_ROOT/release/packages/ryoku-palette-bridge/payload.sh" build
RYOKU_BUILD_DIR="$PALETTE_BUILD" "$REPO_ROOT/release/packages/ryoku-palette-bridge/payload.sh" install "$PALETTE_DIR" systemd
# Strip Go sources, unit tests, packaging files and README from runtime payload
rm -rf "$PALETTE_DIR/usr/share/ryoku/palette-bridge/tests" \
       "$PALETTE_DIR/usr/share/ryoku/palette-bridge/packaging" \
       "$PALETTE_DIR/usr/share/ryoku/palette-bridge/"*.go \
       "$PALETTE_DIR/usr/share/ryoku/palette-bridge/go.mod" \
       "$PALETTE_DIR/usr/share/ryoku/palette-bridge/install.sh" \
       "$PALETTE_DIR/usr/share/ryoku/palette-bridge/README.md"
package_deb "ryoku-palette-bridge" "$ARCH" "ryoku-cli" \
  "Ryoku Palette Bridge for dynamic wallpaper-derived color sync" "$PALETTE_DIR"

# 5. ryoku-blobs
log "Building ryoku-blobs"
BLOBS_DIR="$WORK_DIR/blobs"
BLOBS_BUILD="$WORK_DIR/build/blobs"
mkdir -p "$BLOBS_DIR" "$BLOBS_BUILD"
RYOKU_BUILD_DIR="$BLOBS_BUILD" "$REPO_ROOT/release/packages/ryoku-blobs/payload.sh" build
RYOKU_BUILD_DIR="$BLOBS_BUILD" "$REPO_ROOT/release/packages/ryoku-blobs/payload.sh" install "$BLOBS_DIR" systemd
for module in Blobs Spatial3D; do
  find "$BLOBS_DIR/usr/lib/qt6/qml/Ryoku/$module" -maxdepth 1 -type f -name '*.so' -print -quit | grep -q . || \
    die "Qt QML module Ryoku/$module has no native plugin; refusing to package fallback stubs"
done
# Debian Qt 6.8 compat: install RectangularShadow stub into QtQuick/Effects
# (RectangularShadow was added in Qt 6.9; this stub uses MultiEffect as fallback)
install -Dm644 "$REPO_ROOT/debian/packages/stubs/QtQuick/Effects/RectangularShadow.qml" \
  "$BLOBS_DIR/usr/lib/x86_64-linux-gnu/qt6/qml/QtQuick/Effects/RectangularShadow.qml"
mkdir -p "$BLOBS_DIR/DEBIAN"
cat << 'EOF' > "$BLOBS_DIR/DEBIAN/postinst"
#!/bin/sh
set -e
QMLDIR="/usr/lib/x86_64-linux-gnu/qt6/qml/QtQuick/Effects/qmldir"
if [ -f "$QMLDIR" ]; then
  if ! grep -q "RectangularShadow" "$QMLDIR"; then
    sed -i '/prefer :\//d' "$QMLDIR"
    echo "RectangularShadow 6.0 RectangularShadow.qml" >> "$QMLDIR"
  fi
fi
exit 0
EOF
chmod 755 "$BLOBS_DIR/DEBIAN/postinst"
package_deb "ryoku-blobs" "$ARCH" "quickshell (>= $QUICKSHELL_PKGVER), libc6 (>= 2.34), qml6-module-qtquick3d" \
  "Ryoku Blobs and Spatial3D QML components" "$BLOBS_DIR"

# 6. ryoku-desktop-hyprland
log "Building ryoku-desktop-hyprland"
HYPR_DIR="$WORK_DIR/hyprland"
HYPR_BUILD="$WORK_DIR/build/hyprland"
mkdir -p "$HYPR_DIR" "$HYPR_BUILD"
RYOKU_BUILD_DIR="$HYPR_BUILD" "$REPO_ROOT/release/packages/ryoku-desktop-hyprland/payload.sh" build
RYOKU_BUILD_DIR="$HYPR_BUILD" "$REPO_ROOT/release/packages/ryoku-desktop-hyprland/payload.sh" install "$HYPR_DIR" systemd
rm -rf "$HYPR_DIR/usr/share/ryoku/config/hypr/CHANGELOG.md" \
       "$HYPR_DIR/usr/share/ryoku/config/hypr/plugins/keysounds"
# Hyprland plugins are ABI-locked to the exact compositor build. Never copy a
# plugin from the package-builder host into a generic Debian/Ubuntu package;
# Ryoku Hub builds the matching plugin on the user's installed compositor.
package_deb "ryoku-desktop-hyprland" "$ARCH" \
  "hyprland, hyprland-dev, ryoku-shell, libc6 (>= 2.34), git, make, g++, pkg-config, cmake, jq, libdrm-dev, libinput-dev, libpixman-1-dev, libwayland-dev, libxkbcommon-dev, libpango1.0-dev, libcairo2-dev" \
  "Ryoku Desktop Hyprland compositor integration and configuration" "$HYPR_DIR"

# 7a. starship — build a minimal .deb from the official musl binary (no Rust toolchain required)
log "Building ryoku-starship (starship prompt pre-built)"
STARSHIP_DIR="$WORK_DIR/starship"
mkdir -p "$STARSHIP_DIR/usr/bin" \
         "$STARSHIP_DIR/usr/share/fish/vendor_conf.d" \
         "$STARSHIP_DIR/DEBIAN"
# Prefer a matching local binary for offline builds; otherwise download the pinned
# musl binary (identical to what `starship init sh` installs).
STARSHIP_VERSION="1.27.0"
STARSHIP_URL="https://github.com/starship/starship/releases/download/v${STARSHIP_VERSION}/starship-x86_64-unknown-linux-musl.tar.gz"
STARSHIP_TMP="$WORK_DIR/starship-dl"
mkdir -p "$STARSHIP_TMP"
STARSHIP_LOCAL_BIN="${RYOKU_STARSHIP_BIN:-}"
if [ -z "$STARSHIP_LOCAL_BIN" ] && command -v starship >/dev/null 2>&1; then
  STARSHIP_LOCAL_BIN="$(command -v starship)"
fi
if [ -n "$STARSHIP_LOCAL_BIN" ] && [ -x "$STARSHIP_LOCAL_BIN" ] && \
   "$STARSHIP_LOCAL_BIN" --version 2>/dev/null | grep -q "^starship ${STARSHIP_VERSION}$"; then
  install -Dm755 "$STARSHIP_LOCAL_BIN" "$STARSHIP_DIR/usr/bin/starship"
  log "Using local starship $STARSHIP_VERSION binary"
elif curl -fsSL --retry 3 -o "$STARSHIP_TMP/starship.tar.gz" "$STARSHIP_URL" 2>/dev/null; then
  tar -xzf "$STARSHIP_TMP/starship.tar.gz" -C "$STARSHIP_TMP"
  install -Dm755 "$STARSHIP_TMP/starship" "$STARSHIP_DIR/usr/bin/starship"
  # Fish auto-init: create a vendor conf.d snippet so every fish session loads starship
  cat > "$STARSHIP_DIR/usr/share/fish/vendor_conf.d/ryoku-starship.fish" <<'FISH'
# Ryoku: initialise starship prompt for fish
if command -q starship
    starship init fish | source
end
FISH
  log "starship $STARSHIP_VERSION binary fetched"
else
  log "Warning: could not fetch starship binary; skipping ryoku-starship package"
  STARSHIP_DIR=""
fi
if [ -n "$STARSHIP_DIR" ]; then
  cat <<EOF > "$STARSHIP_DIR/DEBIAN/control"
Package: ryoku-starship
Version: ${STARSHIP_VERSION}-1ryoku1
Section: x11
Priority: optional
Architecture: amd64
Maintainer: Ryoku Debian Maintainers <packaging@ryoku.dev>
Depends: fish
Description: Starship prompt for Ryoku Desktop (pre-built musl binary)
 Cross-shell prompt used as the default shell experience in Ryoku.
 Automatically initialised for fish via /usr/share/fish/vendor_conf.d.
EOF
  dpkg-deb --root-owner-group --build "$STARSHIP_DIR" "$POOL_DIR/ryoku-starship_${STARSHIP_VERSION}-1ryoku1_amd64.deb"
  log "Created: ryoku-starship_${STARSHIP_VERSION}-1ryoku1_amd64.deb"
fi

# 7b. matugen — package matugen 4.x into /usr/bin/matugen (not in Debian APT)
log "Building ryoku-matugen (Material You color generator)"
MATUGEN_SRC_BIN=""
for candidate in \
  "${RYOKU_MATUGEN_BIN:-}" \
  "$(command -v matugen 2>/dev/null || true)" \
  "$HOME/.local/bin/matugen" \
  "$HOME/.cargo/bin/matugen" \
  "/usr/bin/matugen"; do
  if [ -n "$candidate" ] && [ -x "$candidate" ]; then
    MATUGEN_SRC_BIN="$candidate"
    break
  fi
done
if [ -z "$MATUGEN_SRC_BIN" ] && command -v curl >/dev/null 2>&1; then
  MATUGEN_TMP="$WORK_DIR/matugen-dl"
  mkdir -p "$MATUGEN_TMP"
  if curl -fsSL --retry 3 -o "$MATUGEN_TMP/matugen.tar.gz" \
    "https://github.com/InioX/matugen/releases/download/v4.2.0/matugen-4.2.0-x86_64.tar.gz" 2>/dev/null; then
    tar -xzf "$MATUGEN_TMP/matugen.tar.gz" -C "$MATUGEN_TMP"
    MATUGEN_SRC_BIN="$(find "$MATUGEN_TMP" -maxdepth 3 -type f -name matugen | head -n1)"
  fi
fi
if [ -n "$MATUGEN_SRC_BIN" ]; then
  MATUGEN_VER="$("$MATUGEN_SRC_BIN" --version 2>/dev/null | awk '{print $2}' | head -n1)"
  MATUGEN_VER="${MATUGEN_VER:-4.2.0}"
  MATUGEN_DIR="$WORK_DIR/matugen"
  mkdir -p "$MATUGEN_DIR/usr/bin" "$MATUGEN_DIR/DEBIAN"
  install -Dm755 "$MATUGEN_SRC_BIN" "$MATUGEN_DIR/usr/bin/matugen"
  cat <<EOF > "$MATUGEN_DIR/DEBIAN/control"
Package: ryoku-matugen
Version: ${MATUGEN_VER}-1ryoku1
Section: x11
Priority: optional
Architecture: amd64
Maintainer: Ryoku Debian Maintainers <packaging@ryoku.dev>
Depends: libc6, libgcc-s1
Description: Matugen Material You color generator for Ryoku Desktop
 Generates dynamic wallpaper-derived color palettes for Ryoku themes,
 templates, and ryoku-palette-bridge.
EOF
  dpkg-deb --root-owner-group --build "$MATUGEN_DIR" "$POOL_DIR/ryoku-matugen_${MATUGEN_VER}-1ryoku1_amd64.deb"
  log "Created: ryoku-matugen_${MATUGEN_VER}-1ryoku1_amd64.deb"
else
  log "Warning: matugen binary not found; skipping ryoku-matugen package"
fi

# 7. ryoku-desktop (metapackage and shared configs)
log "Building ryoku-desktop"
DESKTOP_DIR="$WORK_DIR/desktop"
DESKTOP_BUILD="$WORK_DIR/build/desktop"
mkdir -p "$DESKTOP_DIR" "$DESKTOP_BUILD"
RYOKU_BUILD_DIR="$DESKTOP_BUILD" "$REPO_ROOT/release/packages/ryoku-desktop/payload.sh" install "$DESKTOP_DIR" systemd
# KDE's Open With list is built from desktop files' declared MimeType values.
# The distro Kate and Okular launchers advertise only a subset of the file
# types Ryoku selects as defaults, so provide hidden compatibility entries
# that point to those installed applications and declare the complete map.
cat > "$DESKTOP_DIR/usr/share/applications/ryoku-kate.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=Ryoku Text Editor
NoDisplay=true
TryExec=kate
Exec=kate -b %U
Terminal=false
MimeType=text/plain;text/markdown;text/english;text/x-readme;text/x-makefile;text/x-c++hdr;text/x-java;text/x-moc;text/x-pascal;text/x-tcl;text/x-tex;text/x-c;text/x-c++;application/json;text/xml;application/xml;text/x-shellscript;application/x-shellscript;text/x-python;text/x-lua;text/css;text/x-csrc;text/x-chdr;text/x-c++src;text/x-go;application/toml;text/x-toml;application/x-yaml;text/yaml;
DESKTOP
cat > "$DESKTOP_DIR/usr/share/applications/ryoku-okular.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=Ryoku PDF Viewer
NoDisplay=true
TryExec=okular
Exec=okular %U
Terminal=false
MimeType=application/pdf;
DESKTOP
cat > "$DESKTOP_DIR/usr/share/applications/ryoku-web-browser.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=Ryoku Web Browser
NoDisplay=true
TryExec=sensible-browser
Exec=sensible-browser %U
Terminal=false
MimeType=text/html;application/xhtml+xml;
DESKTOP
# Point Dolphin/KDE at launchers that really claim these types, and publish
# the same choices in the generic XDG layer for other file managers.
sed -i \
  -e 's/org\.kde\.kate\.desktop/ryoku-kate.desktop/g' \
  -e 's/org\.kde\.okular\.desktop/ryoku-okular.desktop/g' \
  -e 's/^text\/html=ryoku-kate\.desktop$/text\/html=ryoku-web-browser.desktop/' \
  "$DESKTOP_DIR/etc/xdg/mimeapps.list"
sed -i '/^text\/html=/a application/xhtml+xml=ryoku-web-browser.desktop' \
  "$DESKTOP_DIR/etc/xdg/mimeapps.list"
install -Dm644 "$DESKTOP_DIR/etc/xdg/mimeapps.list" \
  "$DESKTOP_DIR/etc/xdg/kde-mimeapps.list"
DESKTOP_SHORTCUTS_QML="$DESKTOP_DIR/usr/share/ryoku/config/quickshell/stage/modules/ii/background/shortcuts/DesktopShortcuts.qml"
DESKTOP_SHORTCUTS_HELPER="$DESKTOP_DIR/usr/share/ryoku/config/quickshell/stage/modules/ii/background/shortcuts/desktop_shortcuts.py"
LAUNCHER_GRID_QML="$DESKTOP_DIR/usr/share/ryoku/config/quickshell/shell/modules/launcher/variants/main/ResultGrid.qml"
LAUNCHER_MAIN_QML="$DESKTOP_DIR/usr/share/ryoku/config/quickshell/shell/modules/launcher/variants/main/Launcher.qml"
LAUNCHPAD_QML="$DESKTOP_DIR/usr/share/ryoku/config/quickshell/shell/modules/dock/LaunchpadOverlay.qml"
APP_CONTEXT_DIALOG_QML="$DESKTOP_DIR/usr/share/ryoku/config/quickshell/stage/modules/ii/background/shortcuts/DesktopShortcutContextDialog.qml"
APP_SET_PICKER_QML="$DESKTOP_DIR/usr/share/ryoku/config/quickshell/hub/AppSetPicker.qml"
APP_SOURCE_BIN="$SHELL_DIR/usr/bin/ryoku-app-source"
[ -s "$DESKTOP_SHORTCUTS_QML" ] || die "ryoku-desktop payload is missing DesktopShortcuts.qml"
[ -s "$DESKTOP_SHORTCUTS_HELPER" ] || die "ryoku-desktop payload is missing the XDG Desktop inventory helper"
[ -s "$LAUNCHER_GRID_QML" ] || die "ryoku-desktop payload is missing the all-apps grid"
[ -s "$LAUNCHER_MAIN_QML" ] || die "ryoku-desktop payload is missing the launcher entrypoint"
[ -s "$LAUNCHPAD_QML" ] || die "ryoku-desktop payload is missing the dock Launchpad"
[ -s "$APP_CONTEXT_DIALOG_QML" ] || die "ryoku-desktop payload is missing the application context dialog"
[ -s "$APP_SET_PICKER_QML" ] || die "ryoku-desktop payload is missing the launcher app settings picker"
[ -x "$APP_SOURCE_BIN" ] || die "ryoku-shell payload is missing the application source resolver"
grep -Fq 'signal contextRequested' "$LAUNCHER_GRID_QML" || die "the all-apps grid must expose its application context action"
grep -Fq 'property bool xdgScanComplete: false' "$LAUNCHPAD_QML" || die "the Launchpad must cache its one-time icon scan"
grep -Fq 'asynchronous: true' "$LAUNCHPAD_QML" || die "the Launchpad must decode application icons asynchronously"
grep -Fq 'onClicked: pad.close()' "$LAUNCHPAD_QML" || die "the Launchpad must expose a working close control"
grep -Fq 'DesktopShortcutContextDialog' "$LAUNCHER_MAIN_QML" || die "the launcher must connect application context actions to the shared uninstall dialog"
grep -Fq 'uninstallOnly: true' "$LAUNCHER_MAIN_QML" || die "the launcher context dialog must expose only its safe uninstall flow"
grep -Fq 'ryoku-app-source' "$APP_CONTEXT_DIALOG_QML" || die "the application context dialog must resolve and verify an app's package source"
grep -Fq 'DesktopShortcutContextDialog' "$APP_SET_PICKER_QML" || die "the launcher app settings picker must connect app context actions to uninstall"
grep -Fq 'id: "moveTo"' "$APP_CONTEXT_DIALOG_QML" || die "desktop files and folders must expose the Move to action"
grep -Fq 'More actions in file manager' "$APP_CONTEXT_DIALOG_QML" || die "desktop items must offer access to host file-manager actions"
grep -Fq -- '"--move-item"' "$DESKTOP_SHORTCUTS_HELPER" || die "the packaged desktop helper must support moving a selected file or folder"
grep -q '^import stage\.modules\.common\.functions$' "$DESKTOP_SHORTCUTS_QML" || \
  die "DesktopShortcuts.qml must import the FileUtils module used by its XDG Desktop scanner"
COMPLETION_HOOKS=$(grep -cE '^[[:space:]]*Component\.onCompleted:' "$DESKTOP_SHORTCUTS_QML" || true)
[ "$COMPLETION_HOOKS" -eq 1 ] || \
  die "DesktopShortcuts.qml must keep its startup actions in one Component.onCompleted handler"
mkdir -p "$DESKTOP_DIR/usr/lib/x86_64-linux-gnu/qt6/qml"
ln -sfn /usr/lib/qt6/qml/Ryoku "$DESKTOP_DIR/usr/lib/x86_64-linux-gnu/qt6/qml/Ryoku"
if [ -f "$REPO_ROOT/debian/packages/fonts/MaterialSymbolsRounded.ttf" ]; then
  install -Dm644 "$REPO_ROOT/debian/packages/fonts/MaterialSymbolsRounded.ttf" \
    "$DESKTOP_DIR/usr/share/fonts/truetype/ryoku/MaterialSymbolsRounded.ttf"
fi
for helper_bin in "$REPO_ROOT/debian/packages/bin/"*; do
  [ -f "$helper_bin" ] || continue
  install -Dm755 "$helper_bin" "$DESKTOP_DIR/usr/bin/$(basename "$helper_bin")"
done
mkdir -p "$DESKTOP_DIR/etc/xdg/autostart"
cat << 'EOF' > "$DESKTOP_DIR/etc/xdg/autostart/ryoku-session-guard.desktop"
[Desktop Entry]
Type=Application
Name=Ryoku Session Guard
Comment=Stop Ryoku daemons and restore clean DE styles when running a non-Hyprland desktop
Exec=/usr/bin/ryoku-session-guard enter-other
NotShowIn=Hyprland;
NoDisplay=true
X-GNOME-Autostart-Phase=Initialization
EOF
mkdir -p "$DESKTOP_DIR/usr/share/wayland-sessions"
cat << 'EOF' > "$DESKTOP_DIR/usr/share/wayland-sessions/ryoku-hyprland.desktop"
[Desktop Entry]
Name=Ryoku (Hyprland)
Comment=Ryoku Desktop Environment on Hyprland
Exec=/usr/bin/ryoku-hyprland-session
TryExec=/usr/bin/ryoku-hyprland-session
Type=Application
DesktopNames=Hyprland
Keywords=tiling;wayland;compositor;ryoku;
EOF

mkdir -p "$DESKTOP_DIR/DEBIAN"
cat << 'EOF' > "$DESKTOP_DIR/DEBIAN/postinst"
#!/bin/sh
set -e

# Remove stale per-home symlink if present from manual dev installs
if [ -L /usr/local/bin/ryoku-hub ]; then
  case "$(readlink /usr/local/bin/ryoku-hub 2>/dev/null || true)" in
    /home/*) rm -f /usr/local/bin/ryoku-hub ;;
  esac
fi

# ── Debian compatibility: create the 'wheel' group as an alias for 'sudo' ──
# ryoku-host uses 'wheel' (Arch/Fedora convention) OR 'sudo' (Debian convention)
# to identify administrators. On stock Debian only 'sudo' exists; creating
# 'wheel' as a synonym lets the Hub's Users page and set-role work correctly.
if ! getent group wheel >/dev/null 2>&1; then
  groupadd --system wheel 2>/dev/null || true
fi
# Mirror current 'sudo' group members into 'wheel' (idempotent)
if getent group sudo >/dev/null 2>&1; then
  for _user in $(getent group sudo | cut -d: -f4 | tr ',' ' '); do
    [ -n "$_user" ] && usermod -aG wheel "$_user" 2>/dev/null || true
  done
fi

# ── hyprpaper: mask the system service — ryogami owns the wallpaper engine ──
# hyprpaper v0.8.5 on Debian Trixie crashes (libhyprtoolkit ABI mismatch).
# Ryoku uses ryogami (its own wallpaper daemon) so hyprpaper is redundant.
# We write a system-level mask so it stays masked for all future users.
_HYPRPAPER_MASK_DIR="/usr/lib/systemd/user"
if [ -f "$_HYPRPAPER_MASK_DIR/hyprpaper.service" ] && \
   [ ! -L "$_HYPRPAPER_MASK_DIR/hyprpaper.service" ]; then
  # Create a drop-in override directory and disable via mask in the system preset
  mkdir -p /usr/lib/systemd/user/hyprpaper.service.d
  cat > /usr/lib/systemd/user/hyprpaper.service.d/ryoku-disable.conf <<'CONF'
# Ryoku: hyprpaper is replaced by ryogami (the native Ryoku wallpaper daemon).
# Masked here because hyprpaper v0.8.5 crashes on Debian Trixie (libhyprtoolkit
# ABI mismatch). Remove this file to re-enable hyprpaper.
[Unit]
ConditionPathExists=/this/path/does/not/exist
CONF
fi

# ── fish: set as default shell for new Ryoku users (non-root, opt-in) ──
# Only update shell when fish exists and the existing shell is still the
# system default (/bin/bash or /bin/sh). Never override a custom user choice.
_FISH=$(command -v fish 2>/dev/null || true)
if [ -n "$_FISH" ] && getent passwd | while IFS=: read -r _u _ _uid _ _ _ _sh; do
    [ "$_uid" -ge 1000 ] 2>/dev/null || continue
    case "$_sh" in /bin/bash|/bin/sh) echo "$_u"; break ;; esac
  done | grep -q .; then
  : # fish is available; materialize will configure starship via vendor_conf.d
fi

# Create system groups (e.g. i2c for ddcutil) and reload udev rules
if command -v systemd-sysusers >/dev/null 2>&1; then
  systemd-sysusers >/dev/null 2>&1 || true
fi
# Dolphin's Samba Share tab needs regular desktop accounts in sambashare.
# Do not start smbd here: users can configure a share, then choose when to
# expose it on the network.
if getent group sambashare >/dev/null 2>&1 && command -v adduser >/dev/null 2>&1; then
  getent passwd | while IFS=: read -r _user _password _uid _gid _gecos _home _shell; do
    [ "$_uid" -ge 1000 ] 2>/dev/null && [ "$_uid" -lt 60000 ] 2>/dev/null && [ -d "$_home" ] || continue
    adduser --quiet "$_user" sambashare >/dev/null 2>&1 || true
  done
fi
if command -v udevadm >/dev/null 2>&1 && [ -d /run/udev ]; then
  udevadm control --reload-rules >/dev/null 2>&1 || true
  udevadm trigger --subsystem-match=i2c-dev >/dev/null 2>&1 || true
fi

# Reload polkit rules so sudo-group grants take effect immediately
if [ -x /usr/bin/ryoku-polkit-reload ]; then
  /usr/bin/ryoku-polkit-reload >/dev/null 2>&1 || true
fi

# Enable PAM fingerprint authentication by default when libpam-fprintd is present
if command -v pam-auth-update >/dev/null 2>&1; then
  pam-auth-update --package --enable fprintd >/dev/null 2>&1 || true
fi

# Enable system and global user systemd units for all accounts (present & future)
if [ -x /usr/bin/ryoku-host ] && [ -d /run/systemd/system ]; then
  RYOKU_HOST_INIT=systemd /usr/bin/ryoku-host svc reconcile --system >/dev/null 2>&1 || true
fi

# Tune BlueZ & Wi-Fi regdom idempotently
if [ -x /usr/bin/ryoku-bluetooth-tune ]; then
  /usr/bin/ryoku-bluetooth-tune >/dev/null 2>&1 || true
  if [ -d /run/systemd/system ]; then
    systemctl try-restart bluetooth.service >/dev/null 2>&1 || true
  fi
fi
if [ -x /usr/bin/ryoku-wifi-regdom ]; then
  /usr/bin/ryoku-wifi-regdom apply >/dev/null 2>&1 || true
fi

# Refresh icon and desktop caches
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -q -t -f /usr/share/icons/hicolor >/dev/null 2>&1 || true
fi
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database -q /usr/share/applications >/dev/null 2>&1 || true
fi
if command -v kbuildsycoca6 >/dev/null 2>&1; then
  kbuildsycoca6 --noincremental >/dev/null 2>&1 || true
fi

exit 0
EOF
chmod 755 "$DESKTOP_DIR/DEBIAN/postinst"

find "$DESKTOP_DIR/usr/share/ryoku" \( -name "README.md" -o -name "__pycache__" -o -name "*.pyc" \) -exec rm -rf {} + 2>/dev/null || true
package_deb "ryoku-desktop" "$ARCH" \
  "ryoku-cli (>= $PKGVER), ryoku-shell (>= $PKGVER), ryoku-palette-bridge (>= $PKGVER), ryoku-blobs (>= $PKGVER), ryoku-desktop-hyprland (>= $PKGVER), quickshell (>= $QUICKSHELL_PKGVER), adduser, pkexec, kitty, dolphin, dolphin-plugins, kate, okular, sensible-utils, kio-extras, libkf6purpose-bin, kdenetwork-filesharing, samba, kdeconnect, thunderbird, ryoku-starship, ryoku-matugen, fastfetch, qml6-module-qtquick3d, qml6-module-qtquick-controls, qml6-module-qt5compat-graphicaleffects, wireplumber, pipewire, pipewire-pulse, pipewire-audio, pipewire-alsa, libasound2-plugins, wtype, gpu-screen-recorder-cli (= $GPU_SR_DEB_VERSION), swaybg, fish, brightnessctl, ddcutil, grim, slurp, wl-clipboard, tesseract-ocr, playerctl, cava, hyprpicker, hyprsunset, hypridle, ffmpeg, mpv, jq, socat, python3, gnome-keyring, libsecret-1-0, fprintd, libpam-fprintd, validity-rs-archive-keyring (= 2026.10.25), validity-daemon (= 0.1.1-1), xdg-desktop-portal-gtk, xdg-desktop-portal-hyprland, x11-xserver-utils, libglib2.0-bin, dbus-user-session, qt6ct, papirus-icon-theme, pamu2fcfg, libpam-u2f, librsvg2-bin" \
  "Ryoku Desktop Environment (metapackage and system configuration)" "$DESKTOP_DIR"

# 8. Index packages into repository
log "Indexing APT repository"
cd "$OUT_DIR"
dpkg-scanpackages --multiversion pool/ > "$DISTS_DIR/Packages"
gzip -9c "$DISTS_DIR/Packages" > "$DISTS_DIR/Packages.gz"

# Generate Release metadata
apt-ftparchive \
  -o APT::FTPArchive::Release::Origin="Ryoku" \
  -o APT::FTPArchive::Release::Label="Ryoku Debian" \
  -o APT::FTPArchive::Release::Suite="$SUITE" \
  -o APT::FTPArchive::Release::Codename="$SUITE" \
  -o APT::FTPArchive::Release::Architectures="$ARCH all" \
  -o APT::FTPArchive::Release::Components="main" \
  release "$OUT_DIR/dists/$SUITE" > "$WORK_DIR/Release.tmp"
cat "$WORK_DIR/Release.tmp" > "$OUT_DIR/dists/$SUITE/Release"

# Sign Release (Release.gpg + InRelease) and pool SHA256SUMS.
# The isolated build job must opt out explicitly; only the protected signer job
# may turn this unsigned staging repository into publishable release artifacts.
if [ "${RYOKU_SKIP_APT_SIGNING:-0}" = "1" ]; then
  log "APT signing skipped for isolated build staging; this output must not be published"
else
  SIGN_KEY="${RYOKU_GPG_KEY:-packaging@ryoku.dev}"
  gpg --batch --list-secret-keys "$SIGN_KEY" >/dev/null 2>&1 || \
    die "GPG secret key '$SIGN_KEY' is required (set RYOKU_SKIP_APT_SIGNING=1 only for isolated staging)"
  SECRET_FPR=$(gpg --batch --with-colons --list-secret-keys "$SIGN_KEY" | awk -F: '$1 == "fpr" { print toupper($10); exit }')
  [ "$SECRET_FPR" = "$EXPECTED_FPR" ] || die "GPG secret key fingerprint does not match the pinned Debian release key"
  log "Signing APT Release & SHA256SUMS with the pinned Debian release key"
  gpg --batch --yes --pinentry-mode loopback -u "$EXPECTED_FPR" -abs \
    -o "$OUT_DIR/dists/$SUITE/Release.gpg" "$OUT_DIR/dists/$SUITE/Release"
  gpg --batch --yes --pinentry-mode loopback -u "$EXPECTED_FPR" --clearsign \
    -o "$OUT_DIR/dists/$SUITE/InRelease" "$OUT_DIR/dists/$SUITE/Release"
  (
    cd "$POOL_DIR"
    sha256sum -- *.deb > SHA256SUMS
    gpg --batch --yes --pinentry-mode loopback -u "$EXPECTED_FPR" --clearsign \
      -o SHA256SUMS.asc SHA256SUMS
  )
fi

# 7. release.json for ryoku update
cat << EOF > "$OUT_DIR/release.json"
{"schema":1,"release":"$PKGVER","name":"$CODENAME","channel":"stable","version":"$PKGVER","commit":"$COMMIT","date":"$(date -u +%Y-%m-%dT%H:%M:%SZ)"}
EOF

if [ -e "$PUBLISH_OUT_DIR" ]; then
  BACKUP_OUT_DIR="${PUBLISH_OUT_DIR}.previous.$$"
  [ ! -e "$BACKUP_OUT_DIR" ] || die "refusing to overwrite existing backup: $BACKUP_OUT_DIR"
  mv "$PUBLISH_OUT_DIR" "$BACKUP_OUT_DIR" || die "could not preserve the previous output directory"
fi
if ! mv "$OUT_DIR" "$PUBLISH_OUT_DIR"; then
  [ -z "$BACKUP_OUT_DIR" ] || mv "$BACKUP_OUT_DIR" "$PUBLISH_OUT_DIR"
  BACKUP_OUT_DIR=""
  die "could not publish the completed repository"
fi
OUT_DIR=""
if [ -n "$BACKUP_OUT_DIR" ]; then
  rm -rf "$BACKUP_OUT_DIR"
  BACKUP_OUT_DIR=""
fi
log "Debian repository ready at $PUBLISH_OUT_DIR"
