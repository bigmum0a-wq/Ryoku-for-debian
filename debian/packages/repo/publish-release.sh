#!/usr/bin/env bash
# publish-release.sh — Creates a version tag and pushes branch + tag to GitHub
# in a single command to trigger the release-debian.yml workflow.
#
# Usage: bash debian/packages/repo/publish-release.sh v1.2.4-8-2
set -euo pipefail

TAG="${1:-}"
if [[ -z "$TAG" || ! "$TAG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9]+)*$ ]]; then
  echo "Usage: $0 v<package-version> (e.g. $0 v1.2.4-8-2)" >&2
  exit 1
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
cd "$REPO_ROOT"

PKGVER="$(dpkg-parsechangelog -S Version)"
EXPECTED_TAG="v${PKGVER}"
if [[ "$TAG" != "$EXPECTED_TAG" ]]; then
  echo "Release tag must match debian/changelog: expected $EXPECTED_TAG, got $TAG" >&2
  exit 1
fi

BRANCH="$(git branch --show-current)"
if [[ "$BRANCH" != "debian/port" ]]; then
  echo "Release must be prepared from branch debian/port, not ${BRANCH:-detached HEAD}." >&2
  exit 1
fi

if ! git diff --quiet HEAD --; then
  echo "Tracked files differ from HEAD. Commit the release contents before tagging." >&2
  exit 1
fi

UNTRACKED_RELEASE_FILES="$(git ls-files --others --exclude-standard -- .github bin debian docs installation keys release ryoku system)"
if [[ -n "$UNTRACKED_RELEASE_FILES" ]]; then
  echo "Untracked release inputs must be committed before tagging:" >&2
  printf '%s\n' "$UNTRACKED_RELEASE_FILES" >&2
  exit 1
fi

HEAD_COMMIT="$(git rev-parse HEAD)"
if git show-ref --verify --quiet "refs/tags/$TAG"; then
  TAG_COMMIT="$(git rev-parse "${TAG}^{commit}")"
  if [[ "$TAG_COMMIT" != "$HEAD_COMMIT" ]]; then
    echo "Local tag $TAG does not point at HEAD; refusing to publish it." >&2
    exit 1
  fi
  echo ":: Local tag $TAG already points at HEAD."
else
  REMOTE_TAG="$(git ls-remote --tags myfork "refs/tags/$TAG")" || {
    echo "Could not check whether $TAG already exists on myfork." >&2
    exit 1
  }
  if [[ -n "$REMOTE_TAG" ]]; then
    echo "Remote tag $TAG already exists on myfork; use a new package version." >&2
    exit 1
  fi
  git tag -a "$TAG" -m "Ryoku Debian $PKGVER"
  echo ":: Tag $TAG created."
fi

echo ":: Pushing debian/port + $TAG to myfork (enter your SSH passphrase if prompted)..."
git push --atomic myfork debian/port "$TAG"

echo ""
echo "✅ Push complete! Follow the build and release at:"
echo "   https://github.com/bigmum0a-wq/Ryoku-for-debian/actions"
