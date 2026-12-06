import Testing

@testable import VHSpacesCore

@Suite("VHSpacesInfo")
struct VersionTests {
    @Test("version line contains the app name and version")
    func versionLine() {
        #expect(VHSpacesInfo.versionLine == "VHSpaces \(VHSpacesInfo.version)")
    }

    @Test("bundle identifier is stable")
    func bundleIdentifier() {
        #expect(VHSpacesInfo.bundleIdentifier == "com.vasylherman.vhspaces")
    }
}
