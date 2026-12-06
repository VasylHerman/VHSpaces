# Sourced by mise tasks. Sets SWIFT_FLAGS shared by `swift build` and `swift test`,
# so both reuse the same build cache.
#
# With only the Command Line Tools installed, SwiftPM does not find the Swift Testing
# macro plugin (`plugin for module 'TestingMacros' not found`). Point the compiler at the
# toolchain's own plugin directory when it exists; with Xcode it is harmless.
SWIFT_FLAGS=()
_vhs_plugins="$(dirname "$(xcrun --find swift)")/../lib/swift/host/plugins/testing"
if [[ -d "$_vhs_plugins" ]]; then
    SWIFT_FLAGS+=(-Xswiftc -plugin-path -Xswiftc "$(cd "$_vhs_plugins" && pwd)")
fi
unset _vhs_plugins
