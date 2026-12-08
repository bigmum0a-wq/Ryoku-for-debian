# Debian software compatibility

The native Ryoku APT repository targets **Debian 13 (Trixie), `amd64`**. APT
installs and updates `.deb` packages using Debian dependency metadata. A Debian
base alone does not make a different distribution, release, kernel, or Qt ABI
compatible.

## Supported scope

- Debian 13 Trixie is the package target.
- Parrot OS is the primary Debian-derived real-machine test host. The release
  includes selected packages needed for its kernel and devices, but other
  Parrot versions still require validation.
- Debian 12 and older, Ubuntu, other architectures, and niri/Wayfire sessions
  are outside the supported package target.
- Do not add the Debian Trixie suite to Ubuntu or another distribution to
  resolve a missing dependency. Use that distribution's own packages or wait
  for a validated Ryoku package set.

## Quickshell and Qt

Ryoku ships Quickshell **`0.3.2-1+ryoku3`** instead of relying on the host's
Quickshell version. It is built from upstream 0.3.2 source against the Qt
libraries on the Debian Trixie build host. The source archive is pinned and
verified by SHA-256; a commit-pinned GitHub mirror and the official upstream
archive have separate expected checksums. The generated package dependencies
bind it to the Qt ABI used at build time, so it is not a general Quickshell
binary for arbitrary Debian-family releases.

## Screen recording

The repository includes **GPU Screen Recorder `5.13.8-2+ryoku2`** rebuilt from
Debian's source package against the target build libraries. This avoids using
runtime libraries newer than the Trixie target. The user service is guarded by
the Ryoku session environment and is not enabled as an always-on replay buffer.
Recording controls still depend on a supported GPU encoder, driver, portal, and
session; package installation alone cannot guarantee capture support.

## Fingerprint readers

The signed Ryoku package index includes `validity-daemon` and the
`validity-rs-archive-keyring` package at pinned versions and checksums. This
provides the Validity-RS software path used by supported readers. It does not
cover every fingerprint sensor, and the fail-closed helper does not clone and
run mutable upstream source as root. Reader detection and enrollment must be
verified on the target hardware.

## Hyprland plugins and desktop integration

Hyprland plugins are ABI-sensitive. Ryoku does not distribute a generic
Hyprland plugin binary built on an unrelated release machine; any plugin that
needs local headers must use the host-compatible build path supplied by the
port. Dolphin, KDE file-association handlers, file-sharing integrations, and
XDG application defaults are packaged as desktop dependencies and config, but
behavior can still be affected by a user's higher-priority MIME settings or
missing handlers. See [known issues](known-issues.md) for behavior that still
needs a real-session check. The Hub's manual APT refresh uses `pkexec` to
request authorization; the desktop package declares it as a runtime dependency.

## Voxtype

Voxtype is not part of the default Debian install and does not start with the
Ryoku session. It remains an explicit dictation choice. Model download, GPU
acceleration, and transcription performance depend on the user's selection and
hardware; the Debian desktop does not promise a ready-to-run model by default.
