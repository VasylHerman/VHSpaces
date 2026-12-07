import Testing
import VHSpacesCore

@Suite("TOML")
struct TOMLTests {
    @Test("tables, arrays of tables, keys, values and comments")
    func parse() throws {
        let document = try TOML.parse(
            """
            # a comment
            top = "value"  # trailing
            dotted.key = 'literal \\n stays'

            [gaps]
            inner = 12
            outer = -3

            [bindings]
            alt-shift-h = "move left"
            "quoted key" = true

            [[rule]]
            app = "a"
            list = [
              "x",  # comment in a list
              "y\\t\\"z\\"",
            ]

            [[rule]]
            app = "b"
            empty = []
            per = [{ monitor.main = 16, 'x' = "y" }, 24, {}]
            """)
        let entries = Dictionary(uniqueKeysWithValues: document.entries.map { ($0.path, $0.value) })
        #expect(entries["top"] == .string("value"))
        #expect(entries["dotted.key"] == .string("literal \\n stays"))
        #expect(entries["gaps.inner"] == .integer(12))
        #expect(entries["gaps.outer"] == .integer(-3))
        #expect(entries["bindings.alt-shift-h"] == .string("move left"))
        #expect(entries["bindings.quoted key"] == .boolean(true))
        let rules = try #require(document.arrays["rule"])
        #expect(rules.count == 2)
        #expect(rules[0].line == 13)
        #expect(rules[0].entries.map(\.path) == ["app", "list"])
        #expect(rules[0].entries[1].value == .array([.string("x"), .string("y\t\"z\"")]))
        #expect(rules[1].entries[1].value == .array([]))
        #expect(
            rules[1].entries[2].value
                == .array([
                    .table([
                        .init(path: "monitor.main", value: .integer(16)),
                        .init(path: "x", value: .string("y")),
                    ]),
                    .integer(24), .table([]),
                ]))
        #expect(document.entries.first { $0.path == "gaps.inner" }?.line == 6)
    }

    @Test(
        "errors name the line",
        arguments: [
            ("a = 1\nb = \n", 2, "expected a value"),
            ("a = 1\na = 2", 2, "`a` is set twice (first on line 1)"),
            ("[x]\n[x]", 2, "table [x] appears twice (first on line 1)"),
            ("\n\na = \"open", 3, "not closed"),
            ("a = 1.5", 1, "only whole numbers"),
            ("a = hello", 1, "write text in quotes"),
            ("a = { b = 1 c = 2 }", 1, "expected `,` or `}`"),
            ("a = 1 2", 1, "unexpected `2`"),
            ("a 1", 1, "expected `=`"),
            ("[x\na = 1", 1, "expected `]`"),
            ("a = [1,\n2", 1, "not closed with `]`"),
            ("a = \"\\q\"", 1, "unknown escape"),
            ("= 1", 1, "expected a key"),
            ("[[r]]\na = 1\na = 2", 3, "set twice"),
        ])
    func errors(text: String, line: Int, message: String) {
        #expect {
            _ = try TOML.parse(text)
        } throws: { error in
            guard let error = error as? TOMLError else { return false }
            return error.line == line && error.message.contains(message)
        }
    }
}
