# Known issues and release checks

This page separates observed user-facing problems from mitigations that have
shipped. A successful package build does not replace a real session check.
Release history is recorded in [`debian/changelog`](../debian/changelog).

## Spatial wallpaper change may crash Quickshell

- **Observed:** Quickshell 0.3.2 segfaulted in `QQuick3DViewport` while
  processing a hover event. The report came from Parrot Security 7.5, Hyprland,
  Qt 6.8.2, Intel graphics (`~/.cache/quickshell/crashes/15o59uopt/report.txt`).
- **Reported trigger:** `Super+Shift+W` changes wallpaper while Stage Spatial is
  enabled on the current still image. A switch to a live wallpaper or image
  without depth data was suspected, but the crash report does not prove that
  media type caused the fault.
- **Mitigation shipped:** release `1.0.1-1-3` pauses spatial rendering while a
  wallpaper decodes and reveals, then recreates the scene for a compatible
  wallpaper. The visual-only `View3D` does not perform pointer picking.
- **Status:** mitigation is in the published package. The original user
  reproduction still needs to be repeated on `1.0.1-1-3`, including a normal
  still, a depth-mapped still, and a live wallpaper. If it recurs, retain the
  new crash report and record the source and destination media types.

## Ryoku Updates can reject a Parrot APT upgrade

- **Observed:** on the user's Parrot system, Ryoku Settings reported that the
  configured APT sources did not publish the system release `echo` and refused
  the upgrade, even though Parrot's repositories were configured. A later
  attempt also ended with “The update was no longer running.”
- **Guard behavior:** `ryoku update` reads the host codename from
  `/etc/os-release`, refreshes APT, then requires a trusted index whose
  `CODENAME` exactly matches that host codename before upgrading. The Ryoku
  repository itself publishes the `trixie` suite. The guard is intended to
  prevent unpinned upgrades when the host release cannot be established.
- **Status:** unresolved on the reported machine. The precise APT index metadata
  and updater log from that run were not captured, so the rejection cause is
  not established. Do not bypass the guard or mix Debian suites to force an
  upgrade. Recheck `apt-get indextargets` and the APT update log on the affected
  system before changing the release check.

## Dolphin Share integrations still need a session check

- **Observed:** on the installed system, Dolphin showed an empty Open With
  application list for an HTML file and reported “No mail client found” from
  Share > Send via Email. The Obsidian AppImage was also routed to another app.
- **Package state:** the Debian desktop package ships XDG MIME defaults and
  depends on Dolphin, KDE file-sharing components, Thunderbird, and related
  handlers. User-level MIME settings can override system defaults.
- **Cause found for AppImages:** the affected user's MIME settings associated
  `application/vnd.appimage` with `zulucrypt-gui.desktop`. A user-level
  `Run AppImage` handler now executes the selected AppImage directly, and
  `1.0.1-1-5` ships that handler and selects it as the default. A live launch
  loaded Obsidian's bundled Electron app. The separate Dolphin Share and HTML
  Open With symptoms still need session confirmation.

## Hotspot and phone connection controls need hardware/session checks

- **Observed:** in Ryoku Settings > Connections, enabling the NetworkManager
  hotspot switched Wi-Fi off, then the hotspot switched itself off. The
  “Set your phone” action opened KDE Connect and then reported failure.
- **Package state:** `ryoku-desktop` depends on KDE Connect. The hotspot page
  uses NetworkManager; simultaneous Wi-Fi client and access-point operation
  depends on the wireless adapter, driver, and NetworkManager profile.
- **Status:** unresolved on the reported machine. No NetworkManager journal,
  adapter capability report, or KDE Connect error details were captured.
  Confirm the adapter's concurrent AP/STA support and collect the failed
  NetworkManager/KDE Connect operation before changing network profiles.

## System monitor visibility needs a clean-install check

- **Observed:** the user reported that the system-monitor widget/control was
  off and apparently unresponsive in Ryoku Settings after installation.
- **Cause found:** the Desktop page changed nested config values in place,
  bypassing the shell settings writer. The widget's enable switch, and the
  nearby desktop-visibility switches, could therefore appear not to save.
- **Fix in source:** these controls now write through `Config.setNestedValue`.
  The one-time migration still enables the monitor by default while preserving
  a user's later choice.
- **Status:** awaiting a package build and live-session confirmation. The
  `ryoku-blobs` package includes the monitor QML plugin and its
  `systemmonitor.cpp` implementation.

## Updates can show versions from a stale APT index

- **Observed:** the installed `ryoku-desktop` was `1.0.1-1-1`, while the Hub
  offered `1.2.4-8-6`. The local APT index was timestamped December 4, but the
  signed public index dated December 8 publishes `1.0.1-1-3`.
- **Cause found:** `CHECK AGAIN` queried the local APT cache with
  `ryoku status --json` but did not refresh repository indexes first.
- **Fix in source:** on Debian, the manual check now refreshes APT through the
  graphical Polkit prompt, then reloads the update status. Scheduled checks
  continue to read the cache without prompting.
- **Status:** awaiting a package build and confirmation that the button refreshes
  the index and shows the published candidate.

## Plugin tabs overflow on narrow windows

- **Observed:** the Plugins page's tab row extended beyond the right edge of the
  Ryoku Settings window.
- **Cause found:** the shared tab component used a single unwrapped row.
- **Fix in source:** tabs now wrap to additional rows when the page is narrow.
- **Status:** awaiting a package build and visual confirmation at the affected
  window size.

## Debian release build failures

- **Missing GPU Screen Recorder build dependencies:** an earlier tag failed at
  `dpkg-checkbuilddeps`. The workflow now installs the declared Meson and X11,
  PulseAudio, VA-API, FFmpeg, and D-Bus build dependencies. This was followed
  by a successful signed release.
- **Quickshell source host HTTP 500:** a later run received four HTTP 500
  responses from the upstream archive host. The build now uses a
  commit-pinned GitHub mirror and keeps the official archive as a separately
  checksummed fallback. The two archives were compared and have the same
  upstream source tree. Release `1.0.1-1-3` built, signed, deployed to APT, and
  published successfully: [GitHub release](https://github.com/bigmum0a-wq/Ryoku-for-debian/releases/tag/v1.0.1-1-3).
- **Status:** the two release-blocking failures are resolved for the current
  workflow. The original logs remain historical evidence; do not treat them as
  the status of the current release.
