# Sourced by release tasks. vhs_version <ref> prints the X.Y.Z version in Version.swift at <ref>.
vhs_version() {
    git show "${1}:Sources/VHSpacesCore/Version.swift" \
        | sed -nE 's/.*static let version = "([0-9]+\.[0-9]+\.[0-9]+)".*/\1/p'
}
