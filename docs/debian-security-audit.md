# Debian port security review

**Reviewed:** 2026-12-08

**Release:** `1.0.1-1-3`

**Scope:** source-level review of the Debian package build, signed-release
workflow, online installer, user-permission model, session helpers, and selected
IPC paths.

This is a targeted source review, not a formal security audit or a review of a
running installation. It did not inspect kernel settings, device ACLs, active
services, backups, or third-party applications on a target computer.

## Current controls

### Release and package integrity

- `.github/workflows/release-debian.yml` requires ShellCheck, CodeQL, and Trivy
  jobs to pass before `build-debian` runs. The build job has read-only repository
  permission. A separate protected signing job imports the release secret and
  checks the pinned fingerprint `B52B1647EDDCDD6B8801697B13CE090A4EE44ADB`.
- The signer checks the generated `Release` signatures and signed package
  manifest before upload, then signs the release installer. The installer
  verifies its own detached signature when run. APT metadata is deployed
  separately; the GitHub release is published only after deployment succeeds.
- `install-online.sh` verifies its own detached signature and the signed package
  manifest against the pinned fingerprint, checks package names and versions,
  validates each package SHA-256, then invokes APT. It requires a saved script
  file; piping an unsigned copy into a shell is not the supported path.
- GitHub Actions in the Debian release workflow are referenced by commit SHA.
- The local `1.0.1-1-3` APT `InRelease` signature and package checksums were
  verified, and GitHub published the release. See the
  [release](https://github.com/bigmum0a-wq/Ryoku-for-debian/releases/tag/v1.0.1-1-3)
  and [release workflow](https://github.com/bigmum0a-wq/Ryoku-for-debian/actions/runs/47950536817).

The package-build script has an explicit unsigned staging mode for CI. That
output is not a release artifact; only the protected signing job makes it
publishable. Do not deploy or install unsigned staging output.

### Privileged account and device permissions

The current account-permission catalogue offers administrator, camera/graphics,
audio, virtualization, and container permissions only when their host groups
exist. The camera/graphics permission maps to `video`; the current source does
not add a user to the raw-device `input` group. Permissions are selected
explicitly rather than being added to every new account. Docker access is
labelled as potentially equivalent to root in the permission UI.

### Fingerprint support

The Debian package index includes pinned Validity-RS daemon and keyring
packages. Their versions and package hashes are fixed in the repository build
script. The separate fingerprint setup helper fails closed instead of cloning
mutable Git branches and executing their code as root. Package presence still
does not guarantee compatibility with every sensor.

### Session and local IPC

Ryogami refuses to create its socket unless `XDG_RUNTIME_DIR` is an absolute,
normalized, real directory, owned by the current user, with mode `0700`. It
also refuses to replace an existing path unless it is a socket owned by that
user. Several Ryoku helpers and the bundled GPU Screen Recorder user service
require `RYOKU_SESSION_KEY`, which limits them to a Ryoku session.

## Remaining limitations and risks

- **Clipboard privacy:** clipboard history is stored locally and is not
  application-encrypted. File permissions and retention reduce exposure but do
  not protect data from the same user, backups, or an unencrypted disk. Users
  should avoid copying secrets if they do not want them retained.
- **Application isolation:** native applications run with the logged-in user's
  normal access. The Debian port does not impose per-application AppArmor or
  Firejail profiles. Flatpak permissions apply only to Flatpak applications
  and depend on each application's effective portal and sandbox permissions.
- **Host hardening:** Ryoku does not install a universal sysctl or kernel-module
  hardening profile. Secure Boot, AppArmor, kernel settings, and device ACLs
  remain the host distribution's responsibility and need target-specific
  verification.
- **Bundled upstream packages:** fixed SHA-256 values make the selected
  third-party package bytes reproducible, but a hash alone does not prove who
  authored them. Source provenance, signing metadata, and update ownership
  should be reviewed before changing those pins.
- **Parrot APT update refusal:** the updater requires a trusted APT index with a
  codename matching `/etc/os-release`. The user has seen it refuse an `echo`
  upgrade even with Parrot sources configured. This is an unresolved functional
  report; it should not be fixed by disabling the trusted-index check.

## Previous audit snapshot

The earlier audit dated 2026-12-01 examined a different checkout and release.
Its claims that release signing was optional, the updater installed unverified
manifests, users were added to `input`, and the fingerprint helper ran mutable
Git branches are superseded by the current source described above. Historical
notes in that review must not be read as the status of release `1.0.1-1-3`.

## Verification still needed

A source review cannot establish the runtime state of a user's computer. Before
making broader security claims, inspect a clean Debian 13/Parrot install for
trusted APT index metadata, active user services, account groups, device ACLs,
clipboard retention, and installed application confinement. These checks were
not part of the documentation update.
