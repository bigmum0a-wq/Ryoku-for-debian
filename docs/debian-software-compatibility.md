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
and dependency graph. A partial Ubuntu installation attempt found two missing
packages in the configured Ubuntu sources: **Quickshell** and **Hyprsunset**.
The maintainer recalls retrieving Debian packages for them; an earlier note in
this repository instead recorded Ubuntu PPAs. The Ubuntu release, exact
package versions, and source used for the successful step are not preserved, so
neither route is documented here as a verified installation procedure.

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

Do not add the complete Debian Trixie suite or Trixie Backports to Ubuntu's
normal APT sources. APT can otherwise select Debian libraries or upgrades that
replace Ubuntu packages and leave the system in a mixed state. Installing an
individual Debian `.deb` with APT still requires checking its dependencies and
minimum system-library versions; it is not a general compatibility method.
Ubuntu remains a partial, unsupported test until the exact release, package
origins, and complete Ryoku session are recorded.

The legacy `debian-port/install-deps.sh` attempts to install Quickshell and
Hyprsunset before configuring the Ryoku source and is not the recommended
quick-install path. Use the signed `install-online.sh` asset from a published
release. Debian 13 installs must have the official `trixie-backports` source
enabled for Hyprsunset; Quickshell is included in the signed Ryoku package set.

The Ubuntu test record should be updated only after the maintainer captures
the Ubuntu release, the exact Quickshell and Hyprsunset package versions, their
repository origins, and whether the complete desktop session starts.

## Voxtype

Voxtype's upstream `.deb` supports Debian Trixie and newer, with PipeWire or
PulseAudio. It is distributed as an upstream release package rather than a
package from Debian stable. The current Ryoku Debian integration does not yet
provide an automatic verified installation path for that external `.deb`;
therefore its Dictation page must not claim the package is available through
Debian APT or Pacman. See the [upstream Debian requirements](https://voxtype.io/docs/)
before installing it manually.
