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

    @Test("every English page has a Ukrainian twin at the same path, and the other way round")
    func translations() throws {
        let docs = Self.root.appendingPathComponent("docs/src/content/docs")
        func pages(_ folder: URL, skipping: String? = nil) -> Set<String> {
            let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
            var result: Set<String> = []
            while let url = files?.nextObject() as? URL {
                let path = url.path.replacingOccurrences(of: folder.path + "/", with: "")
                if let skipping, path.hasPrefix(skipping) { continue }
                if path.hasSuffix(".md") || path.hasSuffix(".mdx") { result.insert(path) }
            }
            return result
        }
        let english = pages(docs, skipping: "uk/")
        let ukrainian = pages(docs.appendingPathComponent("uk"))
        #expect(english.count >= 10, "the docs folder was not found")
        #expect(english.subtracting(ukrainian).sorted() == [], "English pages with no uk/ twin")
        #expect(ukrainian.subtracting(english).sorted() == [], "uk/ pages with no English original")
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
