#!/usr/bin/env bash
# Assemble and sign VHSpaces.app from built binaries. Used by `mise run bundle` (development)
# and `mise run release:build`, so both produce the same bundle.
#
# usage: scripts/make-app.sh <bin-dir> <out.app> <build-label>
#   VHS_SIGN_IDENTITY / VHS_SIGN_KEYCHAIN (from scripts/signing-env.sh) choose the identity.
set -euo pipefail
bin="$1"
app="$2"
label="$3"
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/signing-env.sh"

version="$(sed -nE 's/.*static let version = "([0-9]+\.[0-9]+\.[0-9]+)".*/\1/p' \
    "$here/../Sources/VHSpacesCore/Version.swift")"
[[ -n "$version" ]] || { echo "error: no X.Y.Z version in Version.swift" >&2; exit 1; }
build="${VHS_BUILD_NUMBER:-$(git -C "$here/.." rev-list --count HEAD 2>/dev/null || echo 0)}"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/bin"
cp "$bin/VHSpacesApp" "$app/Contents/MacOS/VHSpaces"
# The CLI lives outside Contents/MacOS: `vhspaces` and `VHSpaces` collide on
# case-insensitive file systems.
cp "$bin/vhspaces" "$app/Contents/Resources/bin/vhspaces"

cat >"$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>com.vasylherman.vhspaces</string>
    <key>CFBundleName</key><string>VHSpaces</string>
    <key>CFBundleDisplayName</key><string>VHSpaces</string>
    <key>CFBundleExecutable</key><string>VHSpaces</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${version}</string>
    <key>CFBundleVersion</key><string>${build}</string>
    <key>VHSpacesBuild</key><string>${label}</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>© Vasyl Herman</string>
</dict>
</plist>
PLIST
plutil -lint -s "$app/Contents/Info.plist"

# Hardened runtime everywhere, so development builds behave like notarized releases.
vhs_unlock_keychain
sign() {
    codesign --force --timestamp=none --options runtime \
        --keychain "$VHS_SIGN_KEYCHAIN" -s "$VHS_SIGN_IDENTITY" "$@"
}
sign --identifier com.vasylherman.vhspaces.cli "$app/Contents/Resources/bin/vhspaces"
sign "$app"
codesign --verify --deep --strict "$app"
echo "built $app ${version} (${build}, ${label}, $(lipo -archs "$app/Contents/MacOS/VHSpaces"))"
