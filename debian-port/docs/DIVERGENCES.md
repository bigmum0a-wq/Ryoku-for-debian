# Debian port overview

This page summarizes how the Debian port differs from Ryoku's other system
editions. The repository README is the user-facing entry point; this page
records the current package layout and integration boundaries. Release history
is in [`debian/changelog`](../../debian/changelog), and issues still requiring
runtime checks are in [`docs/known-issues.md`](../../docs/known-issues.md).

## Target and package model

The current published release is **`1.0.1-1-3`**, targeting Debian 13 (Trixie)
`amd64`. Parrot OS is the main real-machine test host; use of Debian packaging
does not establish compatibility with every Debian derivative. The port
provides the Hyprland session and does not publish a Debian ISO or niri/Wayfire
packages.

The signed APT index currently has 19 package entries:

| Package group | Contents |
|---|---|
| Ryoku desktop | `ryoku-desktop`, `ryoku-desktop-hyprland`, `ryoku-shell`, `ryoku-cli`, `ryoku-blobs`, `ryoku-palette-bridge`, `ryoku-archive-keyring`, `ryoku-starship`, `ryoku-matugen` |
| Shell runtime | `quickshell` 0.3.2, built against the Trixie builder's Qt ABI |
| Recording | Six GPU Screen Recorder packages rebuilt against the builder's libraries; its user service is session-gated and is not enabled as a continuous replay buffer |
| Fingerprint support | `validity-daemon` and its archive keyring, pinned by package version and SHA-256 |
| Camera compatibility | Debian `v4l2loopback-dkms` 0.15.4-2, imported with a pinned checksum |

A package being present does not guarantee that the host hardware exposes the
feature. In particular, fingerprint-reader model support and GPU recording
capabilities depend on the device, driver, kernel, and Wayland session.

## Main differences from other Ryoku editions

| Area | Debian port |
|---|---|
| Package management | Native `.deb` packages and APT; the Ryoku CLI uses the Debian host adapter |
| Repository security | APT `InRelease`, package manifest, and release installer signed by the pinned Ed25519 key; GitHub separates build, signing, deployment, and release publication jobs |
| Quickshell | Upstream 0.3.2 built locally against the Trixie Qt ABI; source inputs are pinned and checksummed, with a verified mirror fallback |
| Compositor | Hyprland configuration and session packaging; other compositor variants are not part of this Debian release |
| Host-specific integration | Debian package dependencies, APT source/keyring setup, XDG application associations, desktop-session gating, and selected Debian/Parrot kernel compatibility packages |
| Optional dictation | Voxtype is not started or installed by default; model-backed dictation remains an explicit user choice |

## Installation and update paths

The recommended fresh-install path is the detached-signature-verified
`install-online.sh` asset from the
[GitHub release](https://github.com/bigmum0a-wq/Ryoku-for-debian/releases/tag/v1.0.1-1-3).
It checks the signing-key fingerprint and signed package manifest before APT
installation. The keyring package then configures the Ryoku `trixie` source for
future APT transactions.

The supported package-update command is `apt update` followed by `apt upgrade`.
Ryoku's Updates page also performs a guarded APT upgrade and applies desktop
configuration changes. On Parrot, the system codename is `echo`; the UI's
trusted-source guard has produced a failure on the user's machine even though
Parrot has Echo repositories configured. This remains documented as an
observed issue until verified against that host's current APT index metadata.

## Build and release

Run `sudo bash debian/packages/repo/install-build-deps.sh` on a compatible
build host, then `bash debian/packages/repo/build-deb-repo.sh`. The helper
resolves the source package's build dependencies and may add low-priority
Debian Trixie fallback sources. The build creates the package pool and signed
APT metadata in `debian/packages/repo/out/`.

Maintainers publish through `debian/packages/repo/publish-release.sh` after
updating `debian/changelog`. The tag must be new and match that version. The
release workflow runs security and script checks, creates unsigned staging
output, signs it in the protected signing job, deploys APT to GitHub Pages, and
publishes signed release assets. See the
[install and build guide](../INSTALL.md) for commands and archive verification.
