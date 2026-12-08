# Ryoku for Debian

Ryoku for Debian packages the Ryoku desktop for Debian-family systems. This
port provides a Hyprland session, Ryoku Shell and Hub, native Debian packages,
and a signed APT repository. It is maintained in the `debian/port` branch of
[this repository](https://github.com/bigmum0a-wq/Ryoku-for-debian).

[![Latest release](https://img.shields.io/github/v/release/bigmum0a-wq/Ryoku-for-debian)](https://github.com/bigmum0a-wq/Ryoku-for-debian/releases)
[![APT repository](https://img.shields.io/badge/APT-trixie-a81d33)](https://bigmum0a-wq.github.io/Ryoku-for-debian/)

## Current release

The latest published Debian release is **`1.0.1-1-3`** ([release notes and
assets](https://github.com/bigmum0a-wq/Ryoku-for-debian/releases/tag/v1.0.1-1-3)).
The APT repository publishes the `trixie` suite for `amd64`. The Quickshell
package is `0.3.2-1+ryoku3`, compiled against the Qt libraries on the Debian
Trixie build host.

The repository currently indexes 19 packages: Ryoku desktop components,
Quickshell, GPU Screen Recorder, Validity fingerprint support, and
`v4l2loopback-dkms`. Hardware-dependent features still depend on the connected
devices, drivers, portals, and session. The fingerprint packages do not promise
support for every reader model.

## Supported target

- **Base:** Debian 13 (Trixie), `amd64`.
- **Desktop session:** Hyprland as packaged by this port.
- **Debian-derived systems:** Parrot OS is the primary real-machine test host.
  Compatibility with other Debian derivatives is not implied by their Debian
  base; their library versions, APT suites, and kernel packages must also match.
- **Not a supported target:** Debian 12 or older, Ubuntu, non-`amd64` systems,
  and niri or Wayfire sessions from this Debian package set.

This is a desktop port, not a bootable ISO. It installs over a working Debian
system and relies on that system's APT repositories for Debian dependencies.

## Install

The signed release installer verifies its own signature and the signed package
manifest against the pinned Ryoku signing key before asking APT to install the
packages. Download both installer files from the same release page and run the
saved script; do not pipe a remote script directly into a shell.

```bash
release='https://github.com/bigmum0a-wq/Ryoku-for-debian/releases/download/v1.0.1-1-3'
curl -fLO "$release/install-online.sh"
curl -fLO "$release/install-online.sh.asc"
chmod 755 install-online.sh
./install-online.sh
```

The installer installs the signed Ryoku packages and configures the `trixie`
APT source through `ryoku-archive-keyring`. After installation, sign out and
choose the **Ryoku (Hyprland)** session in the display manager. Press
**Super + comma** to open Ryoku Settings.

For offline media, manual APT setup, and reinstallation instructions, see the
[Debian install guide](debian-port/INSTALL.md).

## Updates

Ryoku packages are published in the signed APT repository. Refresh package
lists and install updates with APT:

```bash
sudo apt update
sudo apt upgrade
```

The Ryoku Hub's Updates page runs the Ryoku update flow, which also applies the
new desktop configuration and reloads the session. APT suite checks are
intentional: do not add Debian Trixie as a general-purpose source on Ubuntu or
another release to force an upgrade.

## Build the repository

On a Debian Trixie or compatible build host, install the package build
requirements and build the local APT repository:

```bash
sudo bash debian/packages/repo/install-build-deps.sh
bash debian/packages/repo/build-deb-repo.sh
```

The dependency helper configures Debian Trixie sources at low APT priority for
packages the host does not provide, then resolves the source package's
`Build-Depends`. It may create
`/etc/apt/sources.list.d/ryoku-debian-build.sources` and
`/etc/apt/preferences.d/ryoku-debian-fallback` on the build machine. The build
stages output and replaces `debian/packages/repo/out/` only after it completes.
It requires the pinned Debian release signing key unless explicitly building
an unsigned CI staging artifact. Never publish unsigned staging output.

The Quickshell source is pinned to upstream 0.3.2, with a commit-pinned GitHub
mirror and the official archive as a fallback. Both source archives have
separate SHA-256 checks. The complete release workflow performs the build in an
unprivileged job, signs it in a protected job, deploys APT metadata, then
publishes the GitHub release.

## Documentation

- [Install, reinstall, and build](debian-port/INSTALL.md)
- [Current port differences](debian-port/docs/DIVERGENCES.md)
- [Debian software compatibility](docs/debian-software-compatibility.md)
- [Known issues and release history](docs/known-issues.md)
- [Security review and current status](docs/debian-security-audit.md)
- [Repository structure](docs/structure.md)

The package source of truth is `debian/`, `debian/packages/`, and the release
workflow under `.github/workflows/`. Release numbers and their change history
are recorded in `debian/changelog`; published versions are available on
[GitHub Releases](https://github.com/bigmum0a-wq/Ryoku-for-debian/releases).
