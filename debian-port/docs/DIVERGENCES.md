# Debian port status

This document records the current behavior of the Debian package port. It is
not a roadmap; use Git history and `debian/changelog` for completed changes.

## Target

- Debian 13 (Trixie), amd64, is the supported package target.
- Parrot OS has been used for real-machine testing. Its repositories and
  package versions remain distribution-specific.
- Ubuntu has a partial dependency test only. It is not a supported target; see
  [Debian software compatibility](../../docs/debian-software-compatibility.md).
- This port packages the Hyprland session and does not produce a Debian ISO.

## Package and update model

The release workflow builds the Ryoku `.deb` packages, signs the APT metadata
and package manifest, deploys the repository, then publishes the GitHub release.
The latest published release is listed on
[GitHub Releases](https://github.com/bigmum0a-wq/Ryoku-for-debian/releases).
`debian/changelog` may be ahead of that published version while a release is
being prepared.

The Debian release workflow remains active in this fork. Arch, CachyOS, Void,
and Fedora publication jobs are restricted to the upstream
`Ryoku-dev/ryoku` repository.

Quickshell is built from the pinned 0.3.2 source and included in the signed
Ryoku package set. It is compiled against the Qt ABI provided by the Debian
Trixie build environment. A Quickshell binary built for another distribution
or Qt ABI is not interchangeable.

APT resolves the remaining runtime dependencies from the host's configured
repositories. In particular, Hyprsunset is not in Debian 13's stable archive;
Debian installs must have `trixie-backports` enabled. The Ryoku repository does
not replace Debian's runtime repositories.

## Session and plugin integration

Hyprland plugins are built for the host compositor ABI. The package must not
ship a plugin `.so` compiled on a different machine or release. The Debian
Hyprland setup builds Hyprbars locally against the installed Hyprland headers;
diagnostics are recorded in `~/.cache/ryoku/hyprbars-build.log`.

Ryoku packages and their user services are managed through APT and systemd.
System-wide application packages remain installed independently of the
currently selected desktop session. Session-specific Ryoku services must use
the Ryoku session guard rather than being described as globally disabled or
removed whenever the user switches to another desktop.

## Ubuntu test record

The partial Ubuntu attempt found Quickshell and Hyprsunset missing from the
Ubuntu package sources configured for that test. Existing notes differ on
whether the workaround used Ubuntu PPAs or individual Debian packages; the
Ubuntu release and exact package versions were not captured. No Ubuntu install
path is considered verified, and adding the Debian Trixie suite to Ubuntu is
not a supported workaround.

When a complete Ubuntu validation is performed, record the Ubuntu release,
architecture, exact package versions, repository origins, and whether a full
Ryoku session was tested before changing this status.
