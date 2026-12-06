/// Identity of the VHSpaces build, shared by the app and the CLI.
public enum VHSpacesInfo {
    /// Marketing version. The app bundle script (#2) stamps the git version into Info.plist.
    public static let version = "0.1.0-dev"

    /// Bundle identifier and logging subsystem.
    public static let bundleIdentifier = "com.vasylherman.vhspaces"

    /// One line describing the build, e.g. `VHSpaces 0.1.0-dev`.
    public static var versionLine: String {
        "VHSpaces \(version)"
    }
}
