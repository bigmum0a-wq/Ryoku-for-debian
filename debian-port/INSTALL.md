# Install and build Ryoku for Debian

This guide covers the signed Debian APT release, offline release archives, and
building the repository from source. The current release is `1.0.1-1-3`.

## Supported systems

- Debian 13 (Trixie), `amd64`.
- Parrot OS is the primary Debian-derived test host. Other derivatives are not
  assumed compatible without checking their package versions, kernel, APT
  suite, and Hyprland packages.
- The Debian package set provides the Hyprland session. It is not an ISO and
  does not support Debian 12, Ubuntu, ARM, niri, or Wayfire as a packaged
  desktop target.

## Install from the signed GitHub release

Download the installer and detached signature from the same
[GitHub release](https://github.com/bigmum0a-wq/Ryoku-for-debian/releases/tag/v1.0.1-1-3),
then run the saved script:

```bash
release='https://github.com/bigmum0a-wq/Ryoku-for-debian/releases/download/v1.0.1-1-3'
curl -fLO "$release/install-online.sh"
curl -fLO "$release/install-online.sh.asc"
chmod 755 install-online.sh
./install-online.sh
```

The installer fetches the release keyring, verifies the installer and the
signed package manifest against the pinned fingerprint
`B52B1647EDDCDD6B8801697B13CE090A4EE44ADB`, checks each package version and
SHA-256, then asks APT to install the verified packages. It materializes the
Ryoku configuration after installation and installs the signed `trixie` APT
source through the keyring package. Do not pipe the installer directly into a
shell.

Sign out and select **Ryoku (Hyprland)** in the display manager. Press
**Super + comma** to open Ryoku Settings. For future package updates:

```bash
sudo apt update
sudo apt upgrade
```

The Ryoku Hub's Updates page also runs the Ryoku update flow, including
configuration materialization and desktop reload. On Parrot, the host release
codename is `echo` while the Ryoku APT suite is `trixie`; the updater checks for
a trusted APT index matching the host codename before a system upgrade. See
[known issues](../docs/known-issues.md) if that guard reports that no trusted
source publishes the host release.

## Install from an offline release archive

This path needs Debian package lists already available on the target so APT can
resolve system dependencies. From the release assets, download:

- `ryoku-deb-repo-1.0.1-1-3.tar.gz`
- `ryoku-deb-repo-1.0.1-1-3.sha256` and its `.asc` signature
- `ryoku-debian-release.pub.asc`

Check the public key fingerprint before trusting it, verify the detached
signature, then verify the archive checksum:

```bash
gpg --show-keys --with-fingerprint ryoku-debian-release.pub.asc
# Confirm fingerprint B52B 1647 EDDC DD6B 8801 697B 13CE 090A 4EE4 4ADB.
gpg --import ryoku-debian-release.pub.asc
gpg --verify \
  ryoku-deb-repo-1.0.1-1-3.sha256.asc \
  ryoku-deb-repo-1.0.1-1-3.sha256
sha256sum --check ryoku-deb-repo-1.0.1-1-3.sha256
tar -xzf ryoku-deb-repo-1.0.1-1-3.tar.gz
sudo apt install ./out/pool/main/r/ryoku/*.deb
```

Run `ryoku materialize` as the desktop user if the installer did not do so.
The release archive also contains split parts and their signed checksum list;
the complete archive is included for convenience.

## Build the APT repository from source

Use a Debian Trixie or compatible `amd64` build host. First install the full
source `Build-Depends`, then build:

```bash
sudo bash debian/packages/repo/install-build-deps.sh
bash debian/packages/repo/build-deb-repo.sh
```

The dependency helper may add Debian Trixie and Trixie Backports as low-priority
fallback sources in `/etc/apt/sources.list.d/ryoku-debian-build.sources` and
create `/etc/apt/preferences.d/ryoku-debian-fallback`. Review these files if
you later remove the build toolchain. Host packages remain preferred, including
version-matched GBM and PipeWire development headers.

The build reads its Ryoku package version from `debian/changelog`, stages its
output, rebuilds pinned Quickshell 0.3.2 against the build host's Qt ABI, builds
the Ryoku and bundled third-party packages, indexes the APT repository, and
signs it with the pinned release key. It writes to
`debian/packages/repo/out/` only when the build completes. The private signing
key must match the public fingerprint above. Unsigned staging output created
for CI must never be published or installed as a release.

Quickshell source is pinned to a commit in the GitHub mirror; the official
upstream archive is a checksum-verified fallback. These archives contain the
same upstream 0.3.2 source tree. Local changes to the Ryoku desktop live in
this repository and are built into its Debian packages.

## Publish a release (maintainers)

A release tag must match the first version in `debian/changelog`. The
`debian/packages/repo/publish-release.sh` helper pushes the `debian/port` branch
and a new version tag atomically. GitHub Actions then runs ShellCheck, CodeQL,
and Trivy, builds unsigned packages, signs in the protected signing job,
deploys the signed APT repository, and publishes the GitHub release. Never
reuse or move an existing version tag.
