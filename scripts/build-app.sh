#!/bin/sh
# Builds build/CamNotch.app (or CAMNOTCH_APP). Signs with the Cam Group's stable identity when it is in the keychain, so
# permission grants (Accessibility, Bluetooth, Calendar) survive rebuilds; otherwise ad hoc. Never installs, launches or
# grants anything. CONFIGURATION=release (scripts/release.sh) also keeps this checkout's paths out of the binaries.
set -eu
cd "$(dirname "$0")/.."
configuration="${CONFIGURATION:-debug}"
case "$configuration" in debug|release) ;; *) printf '%s\n' 'CONFIGURATION must be debug or release' >&2; exit 2;; esac
app="${CAMNOTCH_APP:-$PWD/build/CamNotch.app}"
if [ -f "$app/Contents/MacOS/CamNotch" ] && /usr/sbin/lsof -t "$app/Contents/MacOS/CamNotch" >/dev/null 2>&1; then
    printf '%s\n' 'Close the local CamNotch build before replacing its signed bundle.' >&2
    exit 1
fi
# SwiftPM stamps the deployment target as the SDK version, and macOS then draws SwiftUI in its old compatibility style.
# Stamp the real SDK, as Xcode does (cam-kit DESIGN.md › Build).
sdk_flags="-Xlinker -platform_version -Xlinker macos -Xlinker 15.0 -Xlinker $(xcrun --show-sdk-version)"
# QA builds only: CAMNOTCH_SWIFT_FLAGS=-DCAMNOTCH_QA compiles Sources/CamNotch/QAScene.swift (staged states for screenshots).
for flag in ${CAMNOTCH_SWIFT_FLAGS:-}; do sdk_flags="$sdk_flags -Xswiftc $flag"; done
clang_paths=""
icon_flags=""
if [ "$configuration" = release ]; then
    # A published binary must not carry the builder's home folder: map this checkout to "." and drop local symbols.
    sdk_flags="$sdk_flags -Xswiftc -file-prefix-map -Xswiftc $PWD=. -Xlinker -oso_prefix -Xlinker $PWD -Xlinker -S -Xlinker -x"
    clang_paths="-ffile-prefix-map=$PWD=."
    # Smaller Assets.car for the published ZIP; Debug keeps the default compile.
    icon_flags="--optimization space"
fi
swift build -c "$configuration" $sdk_flags
bin_dir="$(swift build -c "$configuration" $sdk_flags --show-bin-path)"
mkdir -p build "$(dirname "$app")"
stage="$(mktemp -d "$PWD/build/.package.XXXXXX")"
trap 'rm -rf "$stage"' EXIT HUP INT TERM
staged="$stage/CamNotch.app"
mkdir -p "$staged/Contents/MacOS" "$staged/Contents/Resources"
cp "$bin_dir/CamNotch" "$staged/Contents/MacOS/CamNotch"
cp resources/Info.plist "$staged/Contents/Info.plist"
# Localized text (en, vi) for CamNotch and CamKit; Bundle.module finds them in Contents/Resources.
for bundle in CamNotch_CamNotch.bundle CamKit_CamKit.bundle; do
    /usr/bin/ditto "$bin_dir/$bundle" "$staged/Contents/Resources/$bundle"
done
chmod 755 "$staged/Contents/MacOS/CamNotch"
# App icon: a Liquid Glass Assets.car plus an AppIcon.icns fallback, from icon/AppIcon.icon (icon/make-app-icon.swift).
xcrun actool icon/AppIcon.icon --compile "$staged/Contents/Resources" --platform macosx --minimum-deployment-target 15.0 \
    --app-icon AppIcon $icon_flags --output-partial-info-plist "$stage/icon.plist" >/dev/null
# Now Playing: the vendored mediaremote-adapter (ThirdParty/mediaremote-adapter/README.md). /usr/bin/perl loads this
# framework; CamNotch never links it. Its BSD licence ships in Resources/Licenses.
adapter=ThirdParty/mediaremote-adapter
framework="$staged/Contents/Frameworks/MediaRemoteAdapter.framework"
mkdir -p "$framework/Versions/A/Resources" "$staged/Contents/Resources/Licenses"
xcrun clang -dynamiclib -arch arm64 -mmacosx-version-min=15.0 -fobjc-arc -fvisibility=default -w $clang_paths \
    -I"$adapter/include" -I"$adapter/src" "$adapter"/src/adapter/*.m "$adapter/src/private/MediaRemote.m" "$adapter"/src/utility/*.m \
    -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
    -install_name @rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter \
    -o "$framework/Versions/A/MediaRemoteAdapter"
cat > "$framework/Versions/A/Resources/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleIdentifier</key><string>local.camnotch.MediaRemoteAdapter</string>
    <key>CFBundleName</key><string>MediaRemoteAdapter</string>
    <key>CFBundleExecutable</key><string>MediaRemoteAdapter</string>
    <key>CFBundlePackageType</key><string>FMWK</string>
    <key>CFBundleShortVersionString</key><string>0.9.1</string>
    <key>CFBundleVersion</key><string>0.9.1</string>
</dict></plist>
PLIST
ln -sfh A "$framework/Versions/Current"
ln -sfh Versions/Current/MediaRemoteAdapter "$framework/MediaRemoteAdapter"
ln -sfh Versions/Current/Resources "$framework/Resources"
cp "$adapter/bin/mediaremote-adapter.pl" "$staged/Contents/Resources/mediaremote-adapter.pl"
cp "$adapter/LICENSE" "$staged/Contents/Resources/Licenses/mediaremote-adapter.txt"
plutil -lint "$staged/Contents/Info.plist"
identity=${CAMNOTCH_SIGN_IDENTITY:-}
if [ -z "$identity" ] && /usr/bin/security find-identity -v -p codesigning | grep -q F13E5527F7F83774C9AB9F60534DBEF7F2A2892B; then
    identity=F13E5527F7F83774C9AB9F60534DBEF7F2A2892B
fi
if [ -z "$identity" ]; then
    printf '%s\n' 'WARNING: no stable signing identity; ad-hoc signing resets permission grants on every rebuild' >&2
    identity=-
fi
# The hardened runtime refuses Calendar and Location without these: no prompt appears and the request never succeeds
# (a Mac that granted access before keeps it, which hid the problem).
cat > "$stage/app.entitlements" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>com.apple.security.personal-information.calendars</key><true/>
    <key>com.apple.security.personal-information.location</key><true/>
</dict></plist>
PLIST
/usr/bin/xattr -cr "$staged"
codesign --force --sign "$identity" --options runtime --timestamp=none "$framework"
codesign --force --sign "$identity" --options runtime --timestamp=none --identifier local.camnotch.app \
    --entitlements "$stage/app.entitlements" "$staged"
codesign --verify --deep --strict "$staged"
# The Cam Group rules the compiler cannot see (menu bar app, x.y.z version, CamKit resources, current SDK stamp).
sh .build/checkouts/cam-kit/scripts/check-source.sh Sources
sh .build/checkouts/cam-kit/scripts/check-app.sh "$staged"
if [ -e "$app" ]; then mv "$app" "$stage/previous.app"; fi
if ! mv "$staged" "$app"; then
    if [ -e "$stage/previous.app" ]; then
        if ! mv "$stage/previous.app" "$app"; then
            trap - EXIT HUP INT TERM
            printf 'Restore failed; previous build preserved at %s\n' "$stage/previous.app" >&2
        fi
    fi
    exit 1
fi
printf '\nBuilt %s\n' "$app"
