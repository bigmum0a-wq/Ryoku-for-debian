# Install Ryoku on Debian

This guide covers the Debian 13 (Trixie), amd64 package target. Parrot OS has
been tested by the maintainer, but Debian-derived distributions can have
different package names, versions, and repositories. Ubuntu has only had a
partial dependency test and is not currently a supported target. Do not add the
Debian Trixie suite to Ubuntu or another distribution to satisfy dependencies.

Ryoku installs over an existing system and provides a Hyprland session. This
port does not produce a Debian installer image.

## Online installation

On Debian 13, enable the official Trixie Backports source using
[Debian's Backports instructions](https://backports.debian.org/Instructions/)
and install Hyprsunset, which is not in the stable Trixie archive:

```bash
sudo apt update
sudo apt install -t trixie-backports hyprsunset
```

Download `install-online.sh` from the
[Ryoku Debian releases](https://github.com/bigmum0a-wq/Ryoku-for-debian/releases)
page and run the saved file:

```bash
chmod 755 install-online.sh
./install-online.sh
```

The installer downloads the matching signed release manifest and packages,
checks their signatures and checksums, and asks APT to install them. Quickshell
is included in the Ryoku release package set; do not install an unrelated
Quickshell build from another distribution. Do not pipe the installer into a
shell. If APT still reports a missing package, check that the Debian 13 and
Trixie Backports sources are configured and inspect the package candidate with
`apt-cache policy <package>`.

After installation, sign out and choose **Ryoku (Hyprland)** in the display
manager. Press **Super + comma** to open Ryoku Settings.

## Ubuntu and other Debian-derived systems

The Ubuntu test was incomplete. It identified Quickshell and Hyprsunset as
missing from the Ubuntu APT sources used during that attempt. Existing notes
record Ubuntu PPA instructions, while the maintainer recalls retrieving Debian
packages; the exact Ubuntu release, package versions, and source used for the
successful step are not captured. These notes therefore do not provide an
Ubuntu installation recipe. Importing individual Debian packages also
requires checking their Qt and system-library dependencies; it is not a
general compatibility method.

Parrot OS has been used as a real-machine test host. For Parrot, keep the
Parrot repositories enabled and use only package candidates compatible with
the installed Parrot release. Do not add Debian Backports to Parrot as a
generic workaround.

## Offline installation

The release archive is split into parts. Download all of these files from the
same GitHub release: `parts.manifest`, every `ryoku-deb-repo-<version>.tar.gz.part-*`
file, `ryoku-deb-repo-<version>.sha256`, its `.asc` signature, and
`ryoku-debian-release.pub.asc`. Verify the signature and all checksums, then
reassemble and extract the archive:

```bash
gpg --dearmor --output /tmp/ryoku-release-keyring.gpg ryoku-debian-release.pub.asc
gpgv --keyring /tmp/ryoku-release-keyring.gpg \
  ryoku-deb-repo-<version>.sha256.asc ryoku-deb-repo-<version>.sha256
sha256sum --check ryoku-deb-repo-<version>.sha256
cat $(cat parts.manifest) > ryoku-deb-repo-<version>.tar.gz
mkdir -p ryoku-offline
tar -xzf ryoku-deb-repo-<version>.tar.gz -C ryoku-offline
```

Install the keyring package first, then the local package set:

```bash
sudo apt install ./ryoku-offline/out/pool/main/r/ryoku/ryoku-archive-keyring_*.deb
sudo apt update
sudo apt install ./ryoku-offline/out/pool/main/r/ryoku/*.deb
```

APT still needs access to the host distribution's repositories for dependencies
that are not bundled with the Ryoku release. On Debian 13, Hyprsunset must be
available from Trixie Backports.

## Build from source

Use Debian Trixie as the build environment. The Debian release workflow is the
authoritative list of packages and steps required for a reproducible release
build: [`.github/workflows/release-debian.yml`](../.github/workflows/release-debian.yml).
The source package's declared build dependencies are in
[`debian/control`](../debian/control), while the APT repository builder is
[`debian/packages/repo/build-deb-repo.sh`](../debian/packages/repo/build-deb-repo.sh).
The helper `debian-port/install-deps.sh --build` is not a complete substitute
for the release workflow's build environment.

The local repository output is written to `debian/packages/repo/out/`. A local
build is not a published release; signing, deployment, and GitHub publication
are handled by the release workflow.
