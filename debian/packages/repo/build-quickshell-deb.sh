#!/usr/bin/env bash
# Build the pinned upstream Quickshell release for the Qt ABI on this builder.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
WORK_DIR=${RYOKU_QUICKSHELL_WORK_DIR:-$(mktemp -d)}
SOURCE_CACHE_DIR=${RYOKU_QUICKSHELL_SOURCE_CACHE:-$SCRIPT_DIR/source-cache}
POOL_DIR=${RYOKU_QUICKSHELL_POOL_DIR:-$SCRIPT_DIR/out/pool/main/r/ryoku}
ARCH=${RYOKU_DEB_ARCH:-$(dpkg --print-architecture)}
HOST_ARCH=$(dpkg-architecture -qDEB_HOST_ARCH)
[ "$ARCH" = "$HOST_ARCH" ] || {
  printf 'build-quickshell-deb: target architecture %s does not match builder architecture %s\n' "$ARCH" "$HOST_ARCH" >&2
  exit 1
}

QS_VERSION=0.3.2
QS_PACKAGE_VERSION=0.3.2-1+ryoku3
QS_SOURCE_URL="https://codeload.github.com/quickshell-mirror/quickshell/tar.gz/4f508be500dea6e5732cc3d50382a0048b17e7b1"
QS_SOURCE_MIRROR_SHA256=6806c64680b8058918f3c79d9af0603e99004601bc49bd1828029335673774c6
QS_SOURCE_FALLBACK_URL="https://git.outfoxxed.me/quickshell/quickshell/archive/v${QS_VERSION}.tar.gz"
QS_SOURCE_SHA256=f14115a73c9fff6aa6399f924b632e88c3ce2cead2657f814a7825341f35baad
CPPTRACE_VERSION=1.0.4
CPPTRACE_SOURCE_URL="https://github.com/jeremy-rifkin/cpptrace/archive/refs/tags/v${CPPTRACE_VERSION}.tar.gz"
CPPTRACE_SOURCE_SHA256=5c9f5b301e903714a4d01f1057b9543fa540f7bfcc5e3f8bd1748e652e24f9ea
ZSTD_VERSION=1.5.7
ZSTD_SOURCE_URL="https://github.com/facebook/zstd/archive/refs/tags/v${ZSTD_VERSION}.tar.gz"
ZSTD_SOURCE_SHA256=37d7284556b20954e56e1ca85b80226768902e2edabd3b649e9e72c0c9012ee3
LIBDWARF_REVISION=5dfb2cd2aacf2bf473e5bfea79e41289f88b3a5f
LIBDWARF_SOURCE_URL="https://github.com/jeremy-rifkin/libdwarf-lite/archive/${LIBDWARF_REVISION}.tar.gz"
LIBDWARF_SOURCE_SHA256=ba0f0325e671e5010acbff4a897cedfe29c7f71202a905ca4b10085cbb839e51
WAYLAND_PROTOCOLS_VERSION=1.45
WAYLAND_PROTOCOLS_URL="https://gitlab.freedesktop.org/wayland/wayland-protocols/-/archive/${WAYLAND_PROTOCOLS_VERSION}/wayland-protocols-${WAYLAND_PROTOCOLS_VERSION}.tar.gz"
WAYLAND_PROTOCOLS_SHA256=460dad72a6c84b2a7d80745bee43d96ba117f4e3dfc4d7c45f83f66469ea27df

for tool in cmake ninja curl sha256sum tar dpkg-deb dpkg-shlibdeps dpkg-architecture pkg-config; do
  command -v "$tool" >/dev/null || { printf 'build-quickshell-deb: missing build tool: %s\n' "$tool" >&2; exit 1; }
done

mkdir -p "$SOURCE_CACHE_DIR" "$WORK_DIR/source" "$WORK_DIR/build" \
  "$WORK_DIR/shlibdeps/debian" "$POOL_DIR"

fetch_pinned() {
  local output=$1 url expected_sha temporary
  shift
  if [ -s "$output" ]; then
    while [ "$#" -ge 2 ]; do
      url=$1 expected_sha=$2
      shift 2
      if printf '%s  %s\n' "$expected_sha" "$output" | sha256sum --check --status; then
        return 0
      fi
    done
    printf 'build-quickshell-deb: cached source checksum mismatch for %s\n' "$output" >&2
    exit 1
  fi

  while [ "$#" -ge 2 ]; do
    url=$1 expected_sha=$2
    shift 2
    temporary="${output}.download.$$"
    rm -f "$temporary"
    if curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
      --retry 2 --connect-timeout 15 --max-time 180 --output "$temporary" "$url" \
      && printf '%s  %s\n' "$expected_sha" "$temporary" | sha256sum --check --status; then
      mv "$temporary" "$output"
      return 0
    fi
    rm -f "$temporary"
    printf 'build-quickshell-deb: source unavailable or checksum mismatch; trying next pinned source\n' >&2
  done
  printf 'build-quickshell-deb: could not fetch a checksum-verified source for %s\n' "$output" >&2
  exit 1
}

QS_ARCHIVE="$SOURCE_CACHE_DIR/quickshell-${QS_VERSION}.tar.gz"
CPPTRACE_ARCHIVE="$SOURCE_CACHE_DIR/cpptrace-${CPPTRACE_VERSION}.tar.gz"
ZSTD_ARCHIVE="$SOURCE_CACHE_DIR/zstd-${ZSTD_VERSION}.tar.gz"
LIBDWARF_ARCHIVE="$SOURCE_CACHE_DIR/libdwarf-${LIBDWARF_REVISION}.tar.gz"
fetch_pinned "$QS_ARCHIVE" \
  "$QS_SOURCE_URL" "$QS_SOURCE_MIRROR_SHA256" \
  "$QS_SOURCE_FALLBACK_URL" "$QS_SOURCE_SHA256"
fetch_pinned "$CPPTRACE_ARCHIVE" "$CPPTRACE_SOURCE_URL" "$CPPTRACE_SOURCE_SHA256"
fetch_pinned "$ZSTD_ARCHIVE" "$ZSTD_SOURCE_URL" "$ZSTD_SOURCE_SHA256"
fetch_pinned "$LIBDWARF_ARCHIVE" "$LIBDWARF_SOURCE_URL" "$LIBDWARF_SOURCE_SHA256"

QS_SOURCE="$WORK_DIR/source/quickshell"
CPPTRACE_SOURCE="$WORK_DIR/source/cpptrace-${CPPTRACE_VERSION}"
ZSTD_SOURCE="$WORK_DIR/source/zstd-${ZSTD_VERSION}"
LIBDWARF_SOURCE="$WORK_DIR/source/libdwarf-${LIBDWARF_REVISION}"
rm -rf "$QS_SOURCE" "$CPPTRACE_SOURCE" "$ZSTD_SOURCE" "$LIBDWARF_SOURCE" \
  "$WORK_DIR/build/quickshell" "$WORK_DIR/shlibdeps/debian/quickshell"
mkdir -p "$QS_SOURCE" "$CPPTRACE_SOURCE" "$ZSTD_SOURCE" "$LIBDWARF_SOURCE"
tar --strip-components=1 -xzf "$QS_ARCHIVE" -C "$QS_SOURCE"
tar --strip-components=1 -xzf "$CPPTRACE_ARCHIVE" -C "$CPPTRACE_SOURCE"
tar --strip-components=1 -xzf "$ZSTD_ARCHIVE" -C "$ZSTD_SOURCE"
tar --strip-components=1 -xzf "$LIBDWARF_ARCHIVE" -C "$LIBDWARF_SOURCE"

# NetworkManager may report a newer state than this pinned Quickshell release
# knows about. Keep the frontend mapping defined for those future enum values.
NM_DEVICE_SOURCE="$QS_SOURCE/src/network/nm/device.cpp"
sed -i '/case 110 \.\.\. 120: return ConnectionState::Disconnecting;/a\		default: return ConnectionState::Unknown;' "$NM_DEVICE_SOURCE"
NM_WIRELESS_SOURCE="$QS_SOURCE/src/network/nm/wireless.cpp"
sed -i '/case NM80211Mode::Mesh: return WifiDeviceMode::Mesh;/a\		default: return WifiDeviceMode::Unknown;' "$NM_WIRELESS_SOURCE"

SYSTEM_WL_PROTOCOLS_DIR=$(pkg-config --variable=pkgdatadir wayland-protocols 2>/dev/null || true)
if [ -z "$SYSTEM_WL_PROTOCOLS_DIR" ] || [ ! -f "$SYSTEM_WL_PROTOCOLS_DIR/staging/ext-background-effect/ext-background-effect-v1.xml" ]; then
  WL_PROTOCOLS_ARCHIVE="$SOURCE_CACHE_DIR/wayland-protocols-${WAYLAND_PROTOCOLS_VERSION}.tar.gz"
  WL_PROTOCOLS_SOURCE="$WORK_DIR/source/wayland-protocols-${WAYLAND_PROTOCOLS_VERSION}"
  WL_PROTOCOLS_PC_DIR="$WORK_DIR/pkgconfig"
  fetch_pinned "$WL_PROTOCOLS_ARCHIVE" "$WAYLAND_PROTOCOLS_URL" "$WAYLAND_PROTOCOLS_SHA256"
  rm -rf "$WL_PROTOCOLS_SOURCE" "$WL_PROTOCOLS_PC_DIR"
  mkdir -p "$WL_PROTOCOLS_SOURCE" "$WL_PROTOCOLS_PC_DIR"
  tar --strip-components=1 -xzf "$WL_PROTOCOLS_ARCHIVE" -C "$WL_PROTOCOLS_SOURCE"
  cat > "$WL_PROTOCOLS_PC_DIR/wayland-protocols.pc" <<EOF
prefix=$WL_PROTOCOLS_SOURCE
datarootdir=\${prefix}
pkgdatadir=\${datarootdir}

Name: Wayland Protocols
Description: Wayland protocol files (pinned ${WAYLAND_PROTOCOLS_VERSION} fallback for Quickshell)
Version: ${WAYLAND_PROTOCOLS_VERSION}
EOF
  export PKG_CONFIG_PATH="${WL_PROTOCOLS_PC_DIR}${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
fi

MULTIARCH=$(dpkg-architecture -qDEB_HOST_MULTIARCH)
BUILD_DIR="$WORK_DIR/build/quickshell"
SHLIB_WORKDIR="$WORK_DIR/shlibdeps"
STAGE_DIR="$SHLIB_WORKDIR/debian/quickshell"
CONFIG_LOG="$WORK_DIR/quickshell-cmake-configure.log"

cmake -S "$QS_SOURCE" -B "$BUILD_DIR" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX=/usr \
  -DINSTALL_QML_PREFIX="lib/${MULTIARCH}/qt6/qml" \
  -DDISTRIBUTOR="Ryoku Debian APT" \
  -DCRASHREPORT_URL="https://github.com/bigmum0a-wq/Ryoku-for-debian/issues/new" \
  -DCRASH_HANDLER=ON \
  -DVENDOR_CPPTRACE=ON \
  -DFETCHCONTENT_SOURCE_DIR_CPPTRACE="$CPPTRACE_SOURCE" \
  -DFETCHCONTENT_SOURCE_DIR_ZSTD="$ZSTD_SOURCE" \
  -DFETCHCONTENT_SOURCE_DIR_LIBDWARF="$LIBDWARF_SOURCE" \
  -DFETCHCONTENT_FULLY_DISCONNECTED=ON \
  -DUSE_JEMALLOC=ON \
  -DSOCKETS=ON \
  -DWAYLAND=ON \
  -DHYPRLAND=ON \
  -DSCREENCOPY=ON \
  -DX11=ON \
  -DI3=ON \
  -DSERVICE_STATUS_NOTIFIER=ON \
  -DSERVICE_PIPEWIRE=ON \
  -DSERVICE_MPRIS=ON \
  -DSERVICE_PAM=ON \
  -DSERVICE_POLKIT=ON \
  -DSERVICE_GREETD=ON \
  -DSERVICE_UPOWER=ON \
  -DSERVICE_NOTIFICATIONS=ON \
  -DBLUETOOTH=ON \
  -DNETWORK=ON 2>&1 | tee "$CONFIG_LOG"

for feature in \
  'Crash Handling: ON' 'Unix Sockets: ON' 'Wayland: ON' \
  'Wlroots Layer-Shell: ON' 'Session Lock: ON' 'Foreign Toplevel Management: ON' \
  'Hyprland: ON' 'Hyprland IPC: ON' 'Hyprland Global Shortcuts: ON' \
  'Hyprland Focus Grabbing: ON' 'Hyprland Surface Extensions: ON' \
  'Screencopy: ON' 'Image Copy Capture: ON' 'Wlroots Screencopy: ON' \
  'Hyprland Toplevel Export: ON' 'X11: ON' 'I3/Sway: ON' \
  'System Tray: ON' 'PipeWire: ON' 'Mpris: ON' 'Pam: ON' 'Polkit: ON' \
  'Greetd: ON' 'UPower: ON' 'Notifications: ON' 'Bluetooth: ON' 'Network: ON'; do
  grep -Fq "${feature}" "$CONFIG_LOG" || {
    printf 'build-quickshell-deb: required feature was not enabled: %s\n' "$feature" >&2
    exit 1
  }
done

cmake --build "$BUILD_DIR" --parallel "${RYOKU_BUILD_JOBS:-2}"
DESTDIR="$STAGE_DIR" cmake --install "$BUILD_DIR"

# Drop vendored static build artifacts (cpptrace/zstd/libdwarf) so this
# runtime package cannot collide with distribution -dev packages.
rm -rf "$STAGE_DIR/usr/include" \
  "$STAGE_DIR/usr/lib/${MULTIARCH}/cmake" \
  "$STAGE_DIR/usr/lib/${MULTIARCH}/pkgconfig" \
  "$STAGE_DIR/usr/lib/${MULTIARCH}"/*.a

[ -x "$STAGE_DIR/usr/bin/quickshell" ] || { printf 'build-quickshell-deb: missing executable\n' >&2; exit 1; }
[ -L "$STAGE_DIR/usr/bin/qs" ] || { printf 'build-quickshell-deb: missing qs command symlink\n' >&2; exit 1; }
QML_DIR="$STAGE_DIR/usr/lib/${MULTIARCH}/qt6/qml/Quickshell"
[ -d "$QML_DIR" ] && find "$QML_DIR" -type f -print -quit | grep -q . || {
  printf 'build-quickshell-deb: expected Quickshell QML modules were not installed\n' >&2
  exit 1
}

mkdir -p "$SHLIB_WORKDIR/debian"
mkdir -p "$STAGE_DIR/DEBIAN"
cat > "$SHLIB_WORKDIR/debian/control" <<'EOF'
Source: quickshell

Package: quickshell
Architecture: any
EOF

declare -a SHLIB_ARGS=("-e$STAGE_DIR/usr/bin/quickshell")
while IFS= read -r -d '' library; do
  SHLIB_ARGS+=("-e$library")
done < <(find "$STAGE_DIR/usr/lib" -type f -name '*.so*' -print0)
SHLIBS=$( (cd "$SHLIB_WORKDIR" && dpkg-shlibdeps -O "${SHLIB_ARGS[@]}") | sed -n 's/^shlibs:Depends=//p' )
[ -n "$SHLIBS" ] || { printf 'build-quickshell-deb: could not derive shared-library dependencies\n' >&2; exit 1; }

mkdir -p "$STAGE_DIR/usr/share/doc/quickshell"
install -m 0644 "$QS_SOURCE/LICENSE" "$STAGE_DIR/usr/share/doc/quickshell/copyright"
install -m 0644 "$QS_SOURCE/LICENSE-GPL" "$STAGE_DIR/usr/share/doc/quickshell/LICENSE-GPL"
cat > "$STAGE_DIR/DEBIAN/control" <<EOF
Package: quickshell
Version: $QS_PACKAGE_VERSION
Section: x11
Priority: optional
Architecture: $ARCH
Maintainer: Ryoku Debian Maintainers <packaging@ryoku.dev>
Depends: $SHLIBS, hicolor-icon-theme, libqt6svg6, qml6-module-qtquick-controls
Description: Qt Quick toolkit for Ryoku desktop shells
 Quickshell 0.3.2 built against the Qt version on the Debian package builder.
 This build includes upstream IPC handler lifecycle fixes and Ryoku features.
EOF

chmod -R go-w "$STAGE_DIR"
find "$STAGE_DIR" -type f -name '*.so' -exec chmod 0644 {} +
DEB_PATH="$POOL_DIR/quickshell_${QS_PACKAGE_VERSION}_${ARCH}.deb"
dpkg-deb --root-owner-group --build "$STAGE_DIR" "$DEB_PATH"
dpkg-deb --field "$DEB_PATH" Package Version Architecture Depends
printf 'Built Quickshell package: %s\n' "$DEB_PATH"
