import Foundation
import Testing
import VHSpacesCore

/// The reference pages generated from code must match the files in docs/.
/// `mise run docs:generate` (VHSPACES_UPDATE_DOCS=1) rewrites them.
@Suite("Generated docs")
struct GeneratedDocsTests {
    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    @Test("the Commands reference is up to date", arguments: DocsLanguage.allCases)
    func commands(language: DocsLanguage) throws {
        try check(CommandReference.path(language), CommandReference.markdown(language))
    }

    @Test("the Keybindings reference is up to date", arguments: DocsLanguage.allCases)
    func keybindings(language: DocsLanguage) throws {
        try check(KeybindingReference.path(language), KeybindingReference.markdown(language))
    }

    @Test("the Config reference is up to date", arguments: DocsLanguage.allCases)
    func config(language: DocsLanguage) throws {
        try check(ConfigReference.path(language), ConfigReference.markdown(language))
    }

    private func check(_ path: String, _ expected: String) throws {
        let url = Self.root.appendingPathComponent(path)
        if ProcessInfo.processInfo.environment["VHSPACES_UPDATE_DOCS"] == "1" {
            try expected.write(to: url, atomically: true, encoding: .utf8)
            return
        }
        let actual = try String(contentsOf: url, encoding: .utf8)
        #expect(
            actual == expected,
            "\(path) is out of date: run `mise run docs:generate`")
    }
}
