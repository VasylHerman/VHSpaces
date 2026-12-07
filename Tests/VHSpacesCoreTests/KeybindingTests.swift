import Testing
import VHSpacesCore

@Suite("Keybindings")
struct KeybindingTests {
    @Test("parses modifiers and keys in any order of modifiers and with aliases")
    func parse() throws {
        let combo = try KeyCombo.parse("shift-alt-h")
        #expect(combo == KeyCombo([.alt, .shift], "h"))
        #expect(combo.description == "alt-shift-h")
        #expect(combo.keyCode == 0x04)
        #expect(try KeyCombo.parse("Option-Command-Slash") == KeyCombo([.alt, .cmd], "slash"))
        #expect(try KeyCombo.parse("ctrl-alt-cmd-escape") == Keybinding.panic)
        #expect(Keybinding.panic.keyCode == 0x35)
        #expect(try KeyCombo.parse("alt-1").keyCode == 0x12)
        #expect(try KeyCombo.parse("alt-shift-space").keyCode == 0x31)
    }

    @Test(
        "rejects mistakes with a reason",
        arguments: [
            ("alt-", "has no key"),
            ("h", "needs a modifier"),
            ("hyper-h", "unknown modifier 'hyper'"),
            ("alt-option-h", "'option' appears twice"),
            ("alt-ä", "unknown key 'ä'"),
        ])
    func errors(text: String, message: String) {
        #expect {
            _ = try KeyCombo.parse(text)
        } throws: { error in
            (error as? KeyComboError)?.description.contains(message) == true
        }
    }

    @Test("every key name has a key code, and they are all different")
    func keyCodes() throws {
        let codes = try KeyCombo.keyNames.map { try KeyCombo.parse("alt-\($0)").keyCode }
        #expect(Set(codes).count == KeyCombo.keyNames.count)
    }

    @Test("the defaults are i3-style, unique, and round-trip through their text")
    func defaults() throws {
        let bindings = Keybinding.defaults
        #expect(Set(bindings.map(\.keys)).count == bindings.count)
        #expect(!bindings.contains { $0.keys == Keybinding.panic })
        for binding in bindings {
            #expect(try KeyCombo.parse(binding.keys.description) == binding.keys)
        }
        let byKeys = Dictionary(uniqueKeysWithValues: bindings.map { ($0.keys.description, $0.command) })
        #expect(byKeys["alt-h"] == .focus(.left))
        #expect(byKeys["alt-j"] == .focus(.down))
        #expect(byKeys["alt-k"] == .focus(.up))
        #expect(byKeys["alt-l"] == .focus(.right))
        #expect(byKeys["alt-shift-l"] == .move(.right))
        #expect(byKeys["alt-3"] == .workspace(3))
        #expect(byKeys["alt-shift-9"] == .moveNodeToWorkspace(9))
        #expect(byKeys["alt-slash"] == .layout([.tiles, .set(.horizontal), .set(.vertical)]))
        #expect(byKeys["alt-shift-space"] == .toggleFloating)
        #expect(byKeys["ctrl-alt-r"] == .reloadConfig)
        #expect(byKeys["ctrl-alt-b"] == .balance)
        #expect(byKeys["alt-comma"] == .layout([.accordion, .set(.horizontal), .set(.vertical)]))
        // Letters other than h, j, k, l are free for workspaces.
        let letters = "abcdefgimnopqrstuvwxyz".map(String.init)
        for letter in letters {
            #expect(byKeys["alt-\(letter)"] == nil, "alt-\(letter)")
            #expect(byKeys["alt-shift-\(letter)"] == nil, "alt-shift-\(letter)")
        }
        #expect(bindings.count == 4 + 4 + 9 + 9 + 4 + 2 + 9 + 4 + 2 + 5 + 2)
    }
}
