#!/bin/sh
# Builds a GitHub release of CamNotch in the format CamKit's updater installs (Sources/CamKit/Updates): tag v<version>,
# asset CamNotch-<version>-macos-arm64.zip and its .sha256, signed with the Cam Group's release certificate (there is no
# Apple Developer ID), so an installed CamNotch accepts the update.
# Usage: scripts/release.sh [--adhoc]      the version is CFBundleShortVersionString in resources/Info.plist
# Output: dist/CamNotch-<version>-macos-arm64.zip and .dmg, each with its .sha256, and dist/RELEASE_NOTES-<version>.md
# The zip is what installed copies update from; the disk image (CamKit's make-dmg.sh, needs uv) is the first download.
# Without the release certificate in the keychain the build is refused. --adhoc makes a local test build instead: it is
# named -ADHOC and its notes say not to publish it. Uploading is a separate, deliberate step (printed at the end).
set -eu
cd "$(dirname "$0")/.."
CERT=F13E5527F7F83774C9AB9F60534DBEF7F2A2892B
ADHOC=0
for arg in "$@"; do
  case "$arg" in
    --adhoc) ADHOC=1 ;;
    *) echo "usage: scripts/release.sh [--adhoc]" >&2; exit 2 ;;
  esac
done
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' resources/Info.plist)"
case "$VERSION" in [0-9]*.[0-9]*.[0-9]*) ;; *) echo "bad version in resources/Info.plist: $VERSION" >&2; exit 2 ;; esac
fail() { echo "FAILED: $1" >&2; exit 1; }
# A published version is never rebuilt: its zip and checksum would change under the same tag and name.
if [ "$ADHOC" != 1 ]; then
  if git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null; then
    fail "tag v$VERSION already exists. Raise the version in resources/Info.plist; published releases are not rebuilt."
  fi
  /usr/bin/security find-identity -v -p codesigning | grep -q "$CERT" \
    || fail "the release certificate ($CERT) is not in the keychain. For a local test build that must not be published, pass --adhoc."
fi
if git rev-parse -q --verify HEAD >/dev/null; then
  COMMIT="$(git rev-parse --short HEAD)"
else
  COMMIT="no commit"
fi
if [ -n "$(git status --porcelain)" ] || [ "$COMMIT" = "no commit" ]; then
  [ "${ALLOW_DIRTY:-0}" = 1 ] || fail "the working tree has uncommitted changes; a release must come from a commit (ALLOW_DIRTY=1 to override)."
  COMMIT="$COMMIT, with uncommitted changes"
fi
SUFFIX=""
[ "$ADHOC" = 1 ] && SUFFIX="-ADHOC"
NAME="CamNotch-$VERSION-macos-arm64$SUFFIX"
[ ! -e "dist/$NAME.zip" ] || fail "dist/$NAME.zip already exists; remove it if it was never published."
BUILD="$(mktemp -d)"
APP="$BUILD/CamNotch.app"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister
trap '"$LSREGISTER" -u "$APP" >/dev/null 2>&1 || true; rm -rf "$BUILD"' EXIT
mkdir -p dist

echo "== Building $VERSION ($COMMIT)"
if [ "$ADHOC" = 1 ]; then identity=-; else identity=$CERT; fi
CONFIGURATION=release CAMNOTCH_APP="$APP" CAMNOTCH_SIGN_IDENTITY="$identity" sh scripts/build-app.sh >"$BUILD/build.log" 2>&1 \
  || { tail -30 "$BUILD/build.log" >&2; fail "build"; }

echo "== Verifying the bundle"
# SHA-1 of the leaf certificate, from the designated requirement: what CamKit's updater compares with the running app.
leaf() { codesign -d -r- "$1" 2>&1 | sed -n 's/.*certificate leaf = H"\([0-9a-fA-F]*\)".*/\1/p' | head -1 | tr 'a-f' 'A-F'; }
verify() {
  codesign --verify --deep --strict "$1" 2>/dev/null || fail "deep signature check of $1"
  info="$(codesign -dvvv "$1" 2>&1)"
  if [ "$ADHOC" = 1 ]; then
    echo "$info" | grep -q 'flags=.*adhoc' || fail "app is not ad-hoc signed"
  else
    [ "$(leaf "$1")" = "$CERT" ] || fail "app is not signed with the release certificate"
    [ "$(leaf "$1/Contents/Frameworks/MediaRemoteAdapter.framework")" = "$CERT" ] || fail "adapter framework uses another certificate"
  fi
  echo "$info" | grep -q 'flags=.*runtime' || fail "hardened runtime is off"
  for entitlement in calendars location; do
    codesign -d --entitlements - --xml "$1" 2>/dev/null | grep -q "personal-information.$entitlement" \
      || fail "the $entitlement entitlement is missing: the hardened runtime would refuse that permission"
  done
  echo "$info" | grep -q '^Identifier=local.camnotch.app$' || fail "bundle identifier"
  [ "$(lipo -archs "$1/Contents/MacOS/CamNotch")" = arm64 ] || fail "not arm64 only"
  plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$2/Contents/Info.plist"; }
  [ "$(plist CFBundleShortVersionString "$1")" = "$VERSION" ] || fail "bundle version"
  [ "$(plist LSMinimumSystemVersion "$1")" = 15.0 ] || fail "minimum macOS"
  [ -f "$1/Contents/Resources/Assets.car" ] && [ -f "$1/Contents/Resources/AppIcon.icns" ] || fail "app icon missing"
  [ -f "$1/Contents/Resources/Licenses/mediaremote-adapter.txt" ] || fail "mediaremote-adapter licence missing"
  sh .build/checkouts/cam-kit/scripts/check-source.sh Sources >/dev/null || fail "CamKit source check"
  sh .build/checkouts/cam-kit/scripts/check-app.sh "$1" >/dev/null || fail "CamKit bundle check"
  # A published binary must not name the builder's home folder.
  for binary in "$1/Contents/MacOS/CamNotch" "$1/Contents/Frameworks/MediaRemoteAdapter.framework/MediaRemoteAdapter"; do
    ! LC_ALL=C grep -a -q "$HOME" "$binary" || fail "$binary contains $HOME"
  done
}
verify "$APP"
CDHASH="$(codesign -dvvv "$APP" 2>&1 | sed -n 's/^CDHash=//p')"
[ -n "$CDHASH" ] || fail "code hash"

echo "== Zipping"
ditto -c -k --keepParent "$APP" "dist/$NAME.zip"
( cd dist && shasum -a 256 "$NAME.zip" > "$NAME.zip.sha256" )
mkdir "$BUILD/unzipped"
ditto -x -k "dist/$NAME.zip" "$BUILD/unzipped"
verify "$BUILD/unzipped/CamNotch.app"   # the signature must survive the archive
[ "$(codesign -dvvv "$BUILD/unzipped/CamNotch.app" 2>&1 | sed -n 's/^CDHash=//p')" = "$CDHASH" ] || fail "app changed in the archive"
SHA="$(cut -d' ' -f1 "dist/$NAME.zip.sha256")"

echo "== Disk image"
rm -f "dist/$NAME.dmg" "dist/$NAME.dmg.sha256"
sh .build/checkouts/cam-kit/scripts/make-dmg.sh "$APP" "dist/$NAME.dmg" >/dev/null || fail "disk image"
( cd dist && shasum -a 256 "$NAME.dmg" > "$NAME.dmg.sha256" )
DMG_SHA="$(cut -d' ' -f1 "dist/$NAME.dmg.sha256")"
if [ "$ADHOC" = 1 ]; then CERT_TEXT="none (ad-hoc build)"; else CERT_TEXT="$CERT"; fi

BANNER=""
[ "$ADHOC" = 1 ] && BANNER="**Local test build: ad-hoc signed. Do not publish it.**

"
cat > "dist/RELEASE_NOTES-$VERSION$SUFFIX.md" <<NOTES
## CamNotch $VERSION

${BANNER}A menu bar app that turns the MacBook notch into a Dynamic Island for live activities and system notices, in
the native macOS style.

### What is in this release
- **Live activities beside the camera.** Now Playing with its waveform, the next event with the minutes left, calls
  (FaceTime and other apps) and screen recording with their time, the app using the microphone or camera, downloads
  and AirDrop with their progress, and held files with their count. A second activity shows as a bubble, +N when more
  are under way. Hover or swipe down to open the island.
- **Pages.** Now Playing with artwork and controls, the live event with Join for meetings, a Live page for calls,
  capture and transfers, the File Tray, and an Open-Meteo forecast once you turn Weather on.
- **Notices.** Volume and brightness, audio output and Bluetooth devices, Mac and peripheral battery, Focus and
  calendar notices.
- **Lock screen.** Optional widgets below the clock: the player, battery, Bluetooth batteries, Focus, weather and the
  next event.
- **Compact island.** Settings › General can show only the icon beside the camera.
- **Vietnamese interface.** Settings › General › Language: System, English or Tiếng Việt.
- **Updates.** Settings › Updates checks GitHub once a day (or when you click), verifies the checksum and signature,
  and replaces the app only when you click Update.

### Known limits
- **Not notarized by Apple.** The project has no Apple Developer account, so the first launch needs the steps below.
- Now Playing uses the bundled mediaremote-adapter, which relies on private MediaRemote behaviour; a macOS update can
  break it until the adapter is updated.
- Weather sends your location to Open-Meteo rounded to 2 decimals (about 1 km). It stays off until you turn it on.
- Trackpad swipes, haptics, full-screen hiding and file drag were checked in code and tests, not yet by hand on every Mac.
- Calls are recognised from the app holding the microphone; screen recording from macOS's own indicator.
- Lock screen widgets were checked through the preview only; on the real lock screen they rely on private SkyLight
  behaviour and are off until you turn them on in Settings › Lock Screen.
- Apple silicon only, macOS 15 or later. Checked on macOS 27.

### Build and signing
| Item | Value |
| --- | --- |
| Signing certificate (SHA-1) | $CERT_TEXT |
| App CDHash | \`$CDHASH\` |
| Disk image SHA-256 | \`$DMG_SHA\` |
| Zip SHA-256 (in-app updates) | \`$SHA\` |

### Install
1. Download \`$NAME.dmg\` and open it. In the window that appears, drag **CamNotch** onto **Applications**.
2. Open CamNotch **from Applications**, not from the disk image or Downloads: a copy opened elsewhere runs from a
   read-only place and cannot update itself.
3. **macOS will refuse the first launch** because the app is not notarized. Open it once, then go to
   *System Settings › Privacy & Security* and choose **Open Anyway** for CamNotch. Or, in Terminal:
   \`xattr -dr com.apple.quarantine /Applications/CamNotch.app\`
4. Open CamNotch from the menu bar icon. Calendar, location and Bluetooth are asked for only when you turn those
   features on.

### Verify
\`\`\`sh
shasum -a 256 $NAME.dmg      # must print: $DMG_SHA
codesign -dvvv /Applications/CamNotch.app 2>&1 | grep CDHash    # $CDHASH
\`\`\`
Updates from inside the app are accepted only when they carry this same certificate.

### Credits
- [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter), BSD 3-Clause; the licence is in
  \`CamNotch.app/Contents/Resources/Licenses\`.
- Weather data by [Open-Meteo](https://open-meteo.com/), CC BY 4.0.

Built from commit \`$COMMIT\`. Requires macOS 15 or later, Apple silicon.
NOTES

echo
echo "Built     dist/$NAME.zip"
echo "SHA-256   $SHA"
echo "Built     dist/$NAME.dmg"
echo "SHA-256   $DMG_SHA"
echo "CDHash    $CDHASH"
echo "Notes     dist/RELEASE_NOTES-$VERSION$SUFFIX.md"
if [ "$ADHOC" != 1 ]; then
  echo
  echo "To publish (after committing and pushing):"
  echo "  git tag v$VERSION && git push origin v$VERSION"
  echo "  gh release create v$VERSION dist/$NAME.zip dist/$NAME.zip.sha256 dist/$NAME.dmg dist/$NAME.dmg.sha256 --repo vdqvinh2004/cam-notch --title 'CamNotch $VERSION' --notes-file dist/RELEASE_NOTES-$VERSION.md"
fi
