#!/usr/bin/env bash
# Compute the version to build with, and export it to $GITHUB_ENV:
#   VERSION_NAME   e.g. 0.5.3
#   VERSION_CODE   e.g. 14
#   APP_VERSION    e.g. 0.5.3-14   (for artifact file names)
#   RELEASE_TAG    e.g. v0.5.3+14  (only meaningful for a main release)
#   IS_RELEASE     true on a push to main, false otherwise
#
# Release rule: merging dev into main bumps the patch version by 1
# (first release 0.0.1+1, then 0.0.2+2 -> 0.0.3+3 ...). main is
# locked, so CI never
# commits the bumped version back; instead a successful release build is
# tagged v<version>+<code> and the next release bumps from that tag.
# Only v<version>+<code> tags count; old upstream tags (v0.5.1 etc.)
# from before the version reset are ignored.
# If pubspec.yaml was manually bumped past the latest tag (e.g. a minor
# bump to 0.6.0 on dev), the pubspec version is used as-is.
# Manual workflow_dispatch runs (test builds on dev) use the pubspec
# version unchanged and never consume a release version or tag.
set -euo pipefail

PUBSPEC_VERSION="$(grep '^version:' pubspec.yaml | awk '{print $2}')"
PUB_NAME="${PUBSPEC_VERSION%%+*}"
PUB_CODE="${PUBSPEC_VERSION##*+}"
if [ "$PUB_CODE" = "$PUBSPEC_VERSION" ]; then PUB_CODE=1; fi

IS_RELEASE=false
if [ "${GITHUB_EVENT_NAME:-}" = "push" ] && [ "${GITHUB_REF_NAME:-}" = "main" ]; then
  IS_RELEASE=true
fi
# A dev -> main release PR previews the upcoming release version
# (same computation, but IS_RELEASE stays false so nothing is tagged).
COMPUTE_RELEASE="$IS_RELEASE"
if [ "${GITHUB_EVENT_NAME:-}" = "pull_request" ] && [ "${GITHUB_BASE_REF:-}" = "main" ]; then
  COMPUTE_RELEASE=true
fi

if [ "$COMPUTE_RELEASE" != "true" ]; then
  VERSION_NAME="$PUB_NAME"
  VERSION_CODE="$PUB_CODE"
else
  git fetch --tags --quiet origin 2>/dev/null || true
  LATEST_TAG="$(git tag --list 'v[0-9]*.[0-9]*.[0-9]*+*' --sort=-v:refname | head -n 1 || true)"

  if [ -z "$LATEST_TAG" ]; then
    # First release ever: pubspec version is the release version as-is
    # (0.0.1+1), the +1 rule applies from the second release on.
    BASE_NAME="$PUB_NAME"
    BASE_CODE="$PUB_CODE"
    MANUAL_BUMP=true
  else
    TAG_VERSION="${LATEST_TAG#v}"
    TAG_NAME="${TAG_VERSION%%+*}"
    TAG_CODE="${TAG_VERSION##*+}"
    if [ "$TAG_CODE" = "$TAG_VERSION" ]; then TAG_CODE=0; fi
    # MANUAL_BUMP when pubspec version is strictly greater than the tag's.
    MANUAL_BUMP="$(awk -v pub="$PUB_NAME" -v tag="$TAG_NAME" 'BEGIN {
      split(pub, p, "."); split(tag, t, ".");
      for (i = 1; i <= 3; i++) {
        if (p[i] + 0 > t[i] + 0) { print "true"; exit }
        if (p[i] + 0 < t[i] + 0) { print "false"; exit }
      }
      print "false"
    }')"
    if [ "$MANUAL_BUMP" = "true" ]; then
      BASE_NAME="$PUB_NAME"
      BASE_CODE="$PUB_CODE"
      if [ "$BASE_CODE" -le "$TAG_CODE" ]; then BASE_CODE=$((TAG_CODE + 1)); fi
    else
      BASE_NAME="$TAG_NAME"
      BASE_CODE="$TAG_CODE"
    fi
  fi

  if [ "$MANUAL_BUMP" = "true" ]; then
    VERSION_NAME="$BASE_NAME"
    VERSION_CODE="$BASE_CODE"
  else
    VERSION_NAME="$(awk -v v="$BASE_NAME" 'BEGIN {
      split(v, p, "."); printf "%d.%d.%d", p[1], p[2], p[3] + 1
    }')"
    VERSION_CODE=$((BASE_CODE + 1))
  fi
fi

APP_VERSION="${VERSION_NAME}-${VERSION_CODE}"
RELEASE_TAG="v${VERSION_NAME}+${VERSION_CODE}"

echo "Version: pubspec=$PUBSPEC_VERSION release=$IS_RELEASE -> $VERSION_NAME+$VERSION_CODE (tag $RELEASE_TAG)"

if [ -n "${GITHUB_ENV:-}" ]; then
  {
    echo "VERSION_NAME=$VERSION_NAME"
    echo "VERSION_CODE=$VERSION_CODE"
    echo "APP_VERSION=$APP_VERSION"
    echo "RELEASE_TAG=$RELEASE_TAG"
    echo "IS_RELEASE=$IS_RELEASE"
  } >> "$GITHUB_ENV"
fi
