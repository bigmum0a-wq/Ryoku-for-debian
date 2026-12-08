# Known issues and observed failures

This page records user-visible failures found during real installs, their
current status, and the evidence needed to close each item. A mitigation marked
as pending still needs a package build and a real session check before release.

## Spatial wallpaper switch can crash Quickshell

- **Observed:** Quickshell 0.3.2 segfaulted in `QQuick3DViewport` while handling
  a hover event. The report was captured on Parrot Security 7.5, Hyprland, Qt
  6.8.2 and Intel graphics (`~/.cache/quickshell/crashes/15o59uopt/report.txt`).
- **Reproduction reported:** use `Super+Shift+W` to change wallpapers while the
  current still wallpaper has Stage Spatial enabled. A switch involving a
  live wallpaper or an image without a depth map was suspected; the crash
  report alone does not prove that media type is the cause.
- **Code path:** the wallpaper reveal and Stage's `View3D` can overlap while the
  incoming image and its depth geometry are changing. Stage mode is saved per
  wallpaper; it is not inherited by the next wallpaper. Live wallpapers are
  already excluded from Stage rendering.
- **Mitigation in this branch:** pause the spatial scene from the start of a
  wallpaper decode until its reveal commits, then recreate it only if the new
  wallpaper has a usable depth map. The scene's `View3D` is also made
  non-interactive because pointer-follow motion comes from the enclosing
  `HoverHandler`; Quick 3D picking is not needed for this background.
- **Status:** source mitigation included in the successful `1.0.1-1-2` local
  package build. A real-session reproduction check is still pending. If it
  reproduces, retain the crash report and add the matching Quickshell/Qt
  versions and wallpaper media types here.

## Debian package release workflow stopped before signing

- **Observed:** GitHub Actions run [Release Debian Packages #24](https://github.com/bigmum0a-wq/Ryoku-for-debian/actions/runs/47928628613)
  completed ShellCheck, CodeQL and Trivy successfully, then `build-debian`
  exited with status 1. Signing, APT deployment and GitHub release publication
  were skipped.
- **Cause:** the workflow rebuilt GPU Screen Recorder from source but omitted
  its declared build dependencies: `debhelper-compat (= 13)`, `meson`,
  `libxcomposite-dev`, `libxrandr-dev`, `libxfixes-dev`, `libxdamage-dev`,
  `libpulse-dev`, `libavfilter-dev`, `libva-dev`, and `libdbus-1-dev`.
- **Mitigation in this branch:** add those dependencies to the CI install step.
  The cache-restore warning about the absent root `go.sum` was unrelated.
- **Status:** workflow change prepared; needs a new GitHub run to confirm the
  Debian build proceeds to signing and publication.

## Quickshell source host returned HTTP 500 in GitHub Actions

- **Observed:** GitHub Actions run [47945532431](https://github.com/bigmum0a-wq/Ryoku-for-debian/actions/runs/47945532431)
  rebuilt the six GPU Screen Recorder packages, then failed while fetching the
  pinned Quickshell 0.3.2 archive. The upstream archive host returned HTTP 500
  on all four attempts; the job exited with curl status 22 before signing.
- **Mitigation in this branch:** fetch the same upstream 0.3.2 source tree from
  a commit-pinned GitHub mirror first, with the official archive as fallback.
  Each archive has its own SHA-256 pin. The mirror archive was compared with
  the previously verified upstream archive and contained an identical tree.
- **Status:** mitigation prepared; requires a new Actions run to confirm the
  build, isolated signing, APT deployment and release publication complete.
