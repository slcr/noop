#!/usr/bin/env bash
#
# release-ios.sh — build the iPhone app, package it as a sideloadable .ipa (Sideloadly, AltStore,
# SideStore) and publish it as a GitHub release of this repo.
#
#   Tools/release-ios.sh              build + tag + publish the current commit
#   Tools/release-ios.sh --no-publish only build the .ipa into build/release/
#
# The build number is the commit count, so every release is newer than the one before it without a
# manual bump. The tag is v<version>-b<build>. Re-running on the same commit refreshes the asset.
# Each release also carries altstore-source.json, so AltStore and SideStore can subscribe to
# https://github.com/slcr/noop/releases/latest/download/altstore-source.json.
# The .ipa uses your own BUNDLE_ID_PREFIX from Config/BundleIdSecrets.xcconfig.
# The Watch app is left out: sideloaders cannot provision it reliably. Install it from Xcode.
set -euo pipefail
cd "$(dirname "$0")/.."

PUBLISH=1
case "${1:-}" in
  "") ;;
  --no-publish) PUBLISH=0 ;;
  *) echo "usage: $0 [--no-publish]" >&2; exit 2 ;;
esac

if [ "$PUBLISH" = 1 ] && [ -n "$(git status --porcelain)" ]; then
  echo "✗ uncommitted changes: commit first, so the release matches its tag" >&2; exit 1
fi

VERSION=$(sed -nE 's/^ *MARKETING_VERSION: "([^"]+)".*/\1/p' project.yml | head -1)
SHA=$(git rev-parse HEAD)   # pinned: the branch may move while this builds
BUILD=$(git rev-list --count "$SHA")
TAG="v${VERSION}-b${BUILD}"
OUT="$PWD/build/release"
IPA="$OUT/NOOP-${TAG}-ios.ipa"
SOURCE="$OUT/altstore-source.json"
LOG="$OUT/xcodebuild.log"
mkdir -p "$OUT"

# Builds of this project must not overlap (shared build database and package cache).
waited=0
while pgrep -f 'xcodebuild .*-project Strand\.xcodeproj' >/dev/null; do
  [ "$waited" -gt 0 ] || echo "→ waiting for another build of this project"
  [ "$waited" -lt 600 ] || { echo "✗ another build is still running after 10 minutes" >&2; exit 1; }
  sleep 5; waited=$((waited + 5))
done

echo "→ building $TAG (log: $LOG)"
xcodegen generate >/dev/null
xcodebuild -project Strand.xcodeproj -scheme NOOPiOS -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build \
  CURRENT_PROJECT_VERSION="$BUILD" NOOP_RELEASE_TAG="$TAG" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  build >"$LOG" 2>&1 || { grep -E "error:" "$LOG" | head -20 >&2; tail -5 "$LOG" >&2; exit 1; }

# Work on a copy, so the next incremental build starts from an untouched product.
STAGE=$(mktemp -d "${TMPDIR:-/tmp}/noop-ipa.XXXXXX")
trap 'rm -rf "$STAGE"' EXIT
mkdir "$STAGE/Payload"
APP="$STAGE/Payload/NOOP.app"
ditto build/Build/Products/Release-iphoneos/NOOP.app "$APP"
rm -rf "$APP/Watch" "$APP/embedded.mobileprovision" "$APP/PlugIns/NOOPWidgets.appex/embedded.mobileprovision"

Tools/anonymize-ios-app.sh "$APP"
Tools/prepare-ios-sideload-app.sh "$APP"

for plist in "$APP/Info.plist" "$APP/PlugIns/NOOPWidgets.appex/Info.plist"; do
  got=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist")
  [ "$got" = "$BUILD" ] || { echo "✗ $plist has build $got, expected $BUILD" >&2; exit 1; }
done

rm -f "$IPA"
(cd "$STAGE" && zip -qry "$IPA" Payload)
echo "✓ $IPA ($(du -h "$IPA" | cut -f1))"
python3 Tools/altstore-source.py "$APP/Info.plist" "$IPA" "$TAG" > "$SOURCE"
echo "✓ $SOURCE"
[ "$PUBLISH" = 1 ] || exit 0

if [ "$(git rev-parse HEAD)" != "$SHA" ] || [ -n "$(git status --porcelain)" ]; then
  echo "✗ the checkout changed during the build: run again" >&2; exit 1
fi

PREV=$(git describe --tags --abbrev=0 --match 'v*-b*' "$SHA^" 2>/dev/null || true)
NOTES="$STAGE/notes.md"
{
  echo "Open \`$(basename "$IPA")\` in Sideloadly, AltStore or SideStore and sign it with your Apple ID."
  echo "Keep the app extension (widgets, Live Activities). The Watch app is not included."
  echo
  echo "### Changes"
  if [ -n "$PREV" ]; then git log --no-merges --format='- %s' "$PREV..$SHA"
  else git log --no-merges --format='- %s' -10 "$SHA"; fi
} > "$NOTES"

git rev-parse -q --verify "refs/tags/$TAG" >/dev/null || git tag "$TAG" "$SHA"
[ "$(git rev-parse "$TAG^{commit}")" = "$SHA" ] || {
  echo "✗ tag $TAG already exists on another commit" >&2; exit 1; }
git push origin "refs/tags/$TAG"
if gh release view "$TAG" >/dev/null 2>&1; then
  gh release upload "$TAG" "$IPA" "$SOURCE" --clobber
else
  gh release create "$TAG" "$IPA" "$SOURCE" --verify-tag --title "NOOP $VERSION (build $BUILD)" --notes-file "$NOTES" --latest
fi
