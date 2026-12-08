# Ryoku for Debian

This repository packages the Ryoku desktop for Debian-family systems. It
contains the Debian port, its `.deb` packages, and the signed APT release
workflow. It installs on an existing system; it does not provide a Debian ISO.

[APT repository](https://bigmum0a-wq.github.io/Ryoku-for-debian/) ·
[GitHub releases](https://github.com/bigmum0a-wq/Ryoku-for-debian/releases) ·
[Upstream Ryoku](https://github.com/Ryoku-dev/ryoku)

## Support status

| System | Status |
|---|---|
| Debian 13 (Trixie), amd64 | Supported package target |
| Parrot OS | Tested by the maintainer; package availability depends on the configured Parrot repositories |
| Ubuntu | Partial dependency test only; not a supported target |
| Debian 12 and older, other architectures, other compositors | Not supported by this package set |

The latest published Debian release is [`1.2.4-8-6`](https://github.com/bigmum0a-wq/Ryoku-for-debian/releases/tag/v1.2.4-8-6). The source changelog can contain a newer version that has not yet been released. Use the release page for the version and files currently available to install.

The Debian packages include a pinned Quickshell build. Other runtime
dependencies, including Hyprland and Hyprsunset, must come from repositories
compatible with the installed distribution. On Debian 13, Hyprsunset is in
`trixie-backports`; it is not supplied by Ryoku's APT repository.

Ubuntu is not a drop-in Debian target. A partial Ubuntu installation attempt
found **Quickshell** and **Hyprsunset** missing from the configured Ubuntu
sources. The available installation notes disagree about whether external
Ubuntu repositories or individual Debian packages were used to proceed; the
Ubuntu release and exact package versions were not recorded. No Ubuntu install
command is published until that path is reproduced and verified. Do not add the
full Debian Trixie suite to Ubuntu.

## Install on Debian 13

First make sure the official `trixie-backports` source is enabled. If it is
not, follow [Debian's Backports instructions](https://backports.debian.org/Instructions/).
Then install Hyprsunset from that source:

```bash
sudo apt update
sudo apt install -t trixie-backports hyprsunset
```

Download `install-online.sh` from the [latest GitHub release](https://github.com/bigmum0a-wq/Ryoku-for-debian/releases/latest), save it as a file, then run it:

```bash
chmod 755 install-online.sh
./install-online.sh
```

The signed installer checks the release signature and package manifest, then
asks APT to install the Ryoku packages and their dependencies. Do not pipe the
script directly into a shell. If Debian reports another missing dependency,
check that the official Trixie and Trixie Backports sources are enabled before
continuing.

After installation, sign out and select **Ryoku (Hyprland)** in the display
manager. Press **Super + comma** to open Ryoku Settings.

## Update

```bash
sudo apt update
sudo apt upgrade
```

Ryoku's Settings Hub also provides an update page. It uses APT for packages and
then applies the desktop configuration for the running Ryoku session.

## Build and release

The Debian package workflow builds against Debian Trixie and publishes signed
APT metadata and GitHub release assets. Its package list and build dependencies
are maintained in [`debian/control`](debian/control),
[`debian/packages/repo/build-deb-repo.sh`](debian/packages/repo/build-deb-repo.sh),
and [the Debian release workflow](.github/workflows/release-debian.yml).
Builds on Parrot or Ubuntu can encounter package-version and Qt ABI differences;
use a Trixie build environment for release artifacts.

The Arch, CachyOS, Void, and Fedora publishing jobs are limited to the upstream
`Ryoku-dev/ryoku` repository. This fork keeps the Debian release workflow active.

## Debian documentation

- [Installation and reinstallation](debian-port/INSTALL.md)
- [Port differences and current status](debian-port/docs/DIVERGENCES.md)
- [Package compatibility, including Ubuntu limitations](docs/debian-software-compatibility.md)
- [Security review](docs/debian-security-audit.md)
- [Repository structure](docs/structure.md)

The Debian port's source changelog is [`debian/changelog`](debian/changelog).
The release page is the authority for published packages; a local build or a
new changelog entry does not mean that version is already available through
APT.
