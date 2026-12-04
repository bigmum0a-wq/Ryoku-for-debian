# Debian software compatibility

This port targets **Debian 13 (Trixie), amd64**, and uses APT and dpkg. APT
resolves packages from Debian repositories; dpkg installs and removes local
`.deb` packages. Pacman is a separate package manager used by Arch Linux. It is
not a kernel component, and installing Pacman on Debian does not make Arch
packages compatible with Debian or safe to mix into APT-managed paths.

## GPU Screen Recorder

The GPU Screen Recorder package is not available in Debian 13's stable APT
repositories. Ryoku's Recording settings therefore offer the Flathub option on
Debian 13 and newer, amd64 systems. The installation is explicit: the user
chooses the button, confirms system package installation in a terminal, and
Flatpak installs the application system-wide. System-wide scope is required by
the upstream project for Intel and AMD monitor capture. Ryoku calls the native
binary when present and otherwise calls the Flatpak command-line binary.

The install action adds Flatpak from Debian, registers the Flathub system
remote, and installs `com.dec05eba.gpu_screen_recorder`. It does not add an
unrelated APT repository. After installation, Ryoku probes the available
encoders; the Recording controls stay unavailable if the current GPU driver,
session, or Flatpak permissions do not expose a supported encoder. The local
Ryoku integration must still be exercised in a Debian 13 session before this
route is called verified or included in a published release.

Other choices are to build GPU Screen Recorder from its upstream source or to
use a third-party package. A source build requires maintaining its build
dependencies and update path. Third-party packages are not treated as supported
by this port unless their source, Debian release compatibility, and maintenance
are documented. Do not install an Arch package or add an Arch repository to
Debian.

## Hyprland titlebar controls

Hyprbars supplies Ryoku's close, stash, and resize controls. Hyprland plugins
are tied to the exact installed compositor ABI, so the generic APT package must
not copy a `.so` built on the release machine. The Ryoku Hyprland package
provides the build tools and libraries; on the first Ryoku session,
`ryoku-hyprbars-init` asks the Hub to build Hyprbars against that machine's
installed Hyprland headers. Application-drawn titlebar controls remain
suppressed so Ryoku's controls are the only ones shown. If the build cannot
find matching headers or fails, details are written to
`~/.cache/ryoku/hyprbars-build.log`; the Hub's Plugins > Title bars page can
retry the build. Debian Trixie is the package target. Ubuntu still needs
validation against its specific Hyprland package and development headers.

## Ubuntu and Debian packages

Ubuntu derives from Debian but has its own releases, package versions, patches,
and dependency graph. During the previous Ubuntu installation attempt, the two
missing core packages were **Quickshell** and **Hyprsunset**. They were obtained
from Debian package repositories because they were not available in the
Ubuntu repositories configured for that test. This is a record of that
specific experiment, not a claim that Debian packages are generally compatible
with Ubuntu.

Starting with Ryoku package version `1.2.4-8-6`, the signed Ryoku APT pool
includes Quickshell `0.3.2-1+ryoku1`, built against the Qt ABI in the
Debian Trixie builder. This replaces the host repository's Quickshell 0.3.0
for Ryoku installs and includes the upstream IPC-handler teardown fix. The
package's generated Qt dependencies prevent APT from installing it where that
Qt ABI is unavailable. Hyprsunset remains a host-distribution dependency; on
Debian 13 it is available in the official
[`trixie-backports`](https://packages.debian.org/trixie-backports/hyprsunset)
archive. Do not substitute Debian backports instructions for Ubuntu package
sources.

On **Ubuntu** (where Debian `trixie-backports` must not be added), those
dependencies were tested via Ubuntu PPAs before installing Ryoku:

```bash
sudo add-apt-repository ppa:avengemedia/danklinux
sudo add-apt-repository ppa:cppiber/hyprland
sudo apt update
apt-cache policy quickshell hyprsunset
sudo apt-get -s install quickshell hyprsunset
```

Do not add the complete Debian Trixie suite to Ubuntu's normal APT sources.
APT can otherwise select Debian libraries or upgrades that replace Ubuntu
packages and leave the system in a mixed state. Prefer Ubuntu's own package,
Flatpak where the upstream supports it, or a standalone `.deb` whose declared
dependencies are satisfied by that specific Ubuntu release. Installing an
individual Debian `.deb` with APT is not the same as adding Debian's repository,
and still requires checking its dependencies and minimum system-library
versions.

Until a defined Ubuntu release and package set have been validated, the Ryoku
Debian port's supported target remains Debian 13 Trixie amd64. Documentation
must name the distribution, release, architecture, package source, and test
status instead of describing a system only as "Debian-based". For the Ubuntu
experiment, record the Ubuntu release and the exact Quickshell and Hyprsunset
versions that were installed before describing it in a GitHub release note.

## Voxtype

Voxtype's upstream `.deb` supports Debian Trixie and newer, with PipeWire or
PulseAudio. It is distributed as an upstream release package rather than a
package from Debian stable. The current Ryoku Debian integration does not yet
provide an automatic verified installation path for that external `.deb`;
therefore its Dictation page must not claim the package is available through
Debian APT or Pacman. See the [upstream Debian requirements](https://voxtype.io/docs/)
before installing it manually.
