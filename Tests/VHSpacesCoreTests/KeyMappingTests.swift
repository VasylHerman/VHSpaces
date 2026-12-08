import Testing
import VHSpacesCore

@Suite("key-mapping")
struct KeyMappingTests {
    @Test("without key-mapping the names are those of a US keyboard")
    func qwerty() throws {
        #expect(try KeyCombo.parse("alt-h").keyCode == 0x04)
        let config = try Config.parse("[mode.main.binding]\nalt-h = 'focus left'")
        #expect(config.bindings.first?.keys.keyCode == 0x04)
    }

    @Test("dvorak and colemak name the keys as those layouts type them")
    func presets() throws {
        let dvorak = try Config.parse(
            """
            key-mapping.preset = 'dvorak'
            [mode.main.binding]
            alt-h = 'focus left'
            alt-semicolon = 'focus right'
            alt-1 = 'workspace 1'
            """)
        #expect(dvorak.ignored.isEmpty)
        #expect(dvorak.bindings.map(\.keys.keyCode) == [0x26, 0x06, 0x12], "h is on j, ; on z, 1 stays")
        let colemak = try Config.parse(
            """
            [mode.main.binding]
            alt-e = 'focus up'
            [key-mapping]
            preset = 'colemak'
            """)
        #expect(colemak.bindings.first?.keys.keyCode == 0x28, "e is on k, even with key-mapping last")
        #expect(throws: ConfigError.self) { try Config.parse("key-mapping.preset = 'azerty'") }
    }

    @Test("a custom table names keys by their US place, such as Ukrainian letters")
    func custom() throws {
        let config = try Config.parse(
            """
            [key-mapping.key-notation-to-key-code]
            "й" = 'q'
            "ц" = 'w'
            bad = 'nope'
            [mode.main.binding]
            "alt-й" = 'focus left'
            "alt-shift-ц" = 'move left'
            """)
        #expect(config.bindings.map(\.keys.keyCode) == [0x0C, 0x0D])
        #expect(config.bindings.first?.keys.description == "alt-й")
        #expect(config.ignored.count == 1 && config.ignored[0].contains("key-notation-to-key-code.bad"))
    }

    @Test("the panic key stays the panic key under any name")
    func panic() throws {
        let config = try Config.parse(
            """
            [key-mapping.key-notation-to-key-code]
            escape2 = 'esc'
            [mode.main.binding]
            ctrl-alt-cmd-escape2 = 'focus left'
            """)
        #expect(config.bindings.isEmpty)
        #expect(config.ignored.first?.contains("panic") == true)
    }
}
