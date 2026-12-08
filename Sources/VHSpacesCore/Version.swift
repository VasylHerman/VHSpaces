/// Identity of the VHSpaces build, shared by the app and the CLI.
public enum VHSpacesInfo {
    /// Marketing version (SemVer). A release tag `vX.Y.Z` must match it; see `mise run release:build`.
    public static let version = "0.27.12"

    /// Bundle identifier and logging subsystem.
    public static let bundleIdentifier = "com.vasylherman.vhspaces"

    /// One line describing the build, e.g. `VHSpaces 0.1.0-dev`.
    public static var versionLine: String {
        "VHSpaces \(version)"
    }
}
