// A small TOML parser: the part of TOML the config file needs, with errors that name the line.
//
// Supported: `# comments`, `[table]`, `[[array of tables]]`, `key = value` with bare or quoted
// keys and dotted keys, basic ("…") and literal ('…') strings, integers, booleans, and arrays
// (on one line or several), and inline tables `{ key = value, … }` on one line. Not supported
// (an error says so): floats, dates and multi-line strings.
//
// Keys are flattened into paths: `inner = 8` under `[gaps]` is `gaps.inner`.

public enum TOMLValue: Hashable, Sendable, CustomStringConvertible {
    case string(String)
    case integer(Int)
    case boolean(Bool)
    case array([TOMLValue])
    /// An inline table `{ a.b = 1 }`: keys flattened into paths, in order.
    case table([TOMLPair])

    public var description: String {
        switch self {
        case .string(let text): "\"\(text)\""
        case .integer(let number): String(number)
        case .boolean(let flag): String(flag)
        case .array(let values): "[" + values.map(\.description).joined(separator: ", ") + "]"
        case .table(let pairs): "{ " + pairs.map { "\($0.path) = \($0.value)" }.joined(separator: ", ") + " }"
        }
    }

    /// What kind of value this is, for error messages: `a string`, `a number`, …
    public var kind: String {
        switch self {
        case .string: "a string"
        case .integer: "a number"
        case .boolean: "true or false"
        case .array: "a list"
        case .table: "a table"
        }
    }
}

/// A `key = value` of an inline table.
public struct TOMLPair: Hashable, Sendable {
    public var path: String
    public var value: TOMLValue

    public init(path: String, value: TOMLValue) {
        self.path = path
        self.value = value
    }
}

/// One `key = value`, and the line it is on.
public struct TOMLEntry: Hashable, Sendable {
    public var path: String
    public var value: TOMLValue
    public var line: Int
}

/// A group of keys: the top of the file, a `[table]`, or one `[[array]]` element.
public struct TOMLTable: Hashable, Sendable {
    /// Empty for the top of the file.
    public var name: String
    /// Line of the header; 0 for the top of the file.
    public var line: Int
    /// Keys relative to the table, in file order.
    public var entries: [TOMLEntry] = []
}

public struct TOMLDocument: Hashable, Sendable {
    /// The top of the file and every `[table]`, in file order.
    public var tables: [TOMLTable] = []
    /// `[[name]]` elements by name, in file order.
    public var arrays: [String: [TOMLTable]] = [:]

    /// Every key outside `[[arrays]]` with its full path (`gaps.inner`), in file order.
    public var entries: [TOMLEntry] {
        tables.flatMap { table in
            table.entries.map { entry in
                var entry = entry
                if !table.name.isEmpty { entry.path = table.name + "." + entry.path }
                return entry
            }
        }
    }
}

public struct TOMLError: Error, Hashable, Sendable, CustomStringConvertible {
    public var line: Int
    public var message: String

    public var description: String { "line \(line): \(message)" }
}

public enum TOML {
    public static func parse(_ text: String) throws(TOMLError) -> TOMLDocument {
        var parser = Parser(text)
        return try parser.parseDocument()
    }
}

private struct Parser {
    let characters: [Character]
    var position = 0
    var line = 1
    var document = TOMLDocument()
    /// Where each key (full path) and table was first set, to report duplicates.
    var seen: [String: Int] = [:]

    init(_ text: String) {
        characters = Array(text)
    }

    var current: Character? { position < characters.count ? characters[position] : nil }

    mutating func advance() {
        if current == "\n" { line += 1 }
        position += 1
    }

    func fail(_ message: String) -> TOMLError { TOMLError(line: line, message: message) }

    // MARK: - Structure

    mutating func parseDocument() throws(TOMLError) -> TOMLDocument {
        document.tables = [TOMLTable(name: "", line: 0)]
        var arrayName: String?
        while true {
            skipBlank(newlines: true)
            guard let character = current else { break }
            if character == "[" {
                arrayName = try header()
            } else {
                let start = line
                let key = try keyPath()
                skipBlank(newlines: false)
                guard current == "=" else { throw fail("expected `=` after `\(key)`") }
                advance()
                skipBlank(newlines: false)
                let value = try value()
                try endOfLine()
                try add(TOMLEntry(path: key, value: value, line: start), toArray: arrayName)
            }
        }
        return document
    }

    /// `[name]` or `[[name]]`; returns the array name for `[[name]]`, nil for a table.
    mutating func header() throws(TOMLError) -> String? {
        let start = line
        advance()
        let isArray = current == "["
        if isArray { advance() }
        skipBlank(newlines: false)
        let name = try keyPath()
        skipBlank(newlines: false)
        for _ in 0..<(isArray ? 2 : 1) {
            guard current == "]" else { throw fail("expected `]` to close `[\(name)`") }
            advance()
        }
        try endOfLine()
        if isArray {
            document.arrays[name, default: []].append(TOMLTable(name: name, line: start))
            return name
        }
        if let first = seen["[" + name + "]"] {
            throw TOMLError(line: start, message: "table [\(name)] appears twice (first on line \(first))")
        }
        seen["[" + name + "]"] = start
        document.tables.append(TOMLTable(name: name, line: start))
        return nil
    }

    mutating func add(_ entry: TOMLEntry, toArray arrayName: String?) throws(TOMLError) {
        if let arrayName, var elements = document.arrays[arrayName], var last = elements.popLast() {
            if let first = last.entries.first(where: { $0.path == entry.path }) {
                throw TOMLError(
                    line: entry.line, message: "`\(entry.path)` is set twice (first on line \(first.line))")
            }
            last.entries.append(entry)
            elements.append(last)
            document.arrays[arrayName] = elements
            return
        }
        let index = document.tables.count - 1
        let table = document.tables[index]
        let full = table.name.isEmpty ? entry.path : table.name + "." + entry.path
        if let first = seen[full] {
            throw TOMLError(line: entry.line, message: "`\(full)` is set twice (first on line \(first))")
        }
        seen[full] = entry.line
        document.tables[index].entries.append(entry)
    }

    // MARK: - Keys

    /// `a`, `a.b`, `"a.b".c`: segments joined with dots.
    mutating func keyPath() throws(TOMLError) -> String {
        var segments = [try key()]
        while true {
            skipBlank(newlines: false)
            guard current == "." else { break }
            advance()
            skipBlank(newlines: false)
            segments.append(try key())
        }
        return segments.joined(separator: ".")
    }

    mutating func key() throws(TOMLError) -> String {
        if current == "\"" { return try basicString() }
        if current == "'" { return try literalString() }
        var key = ""
        while let character = current, character.isBareKey {
            key.append(character)
            advance()
        }
        guard !key.isEmpty else {
            throw fail(current.map { "unexpected `\($0)`; expected a key" } ?? "expected a key")
        }
        return key
    }

    // MARK: - Values

    mutating func value() throws(TOMLError) -> TOMLValue {
        switch current {
        case "\"": return .string(try basicString())
        case "'": return .string(try literalString())
        case "[": return try array()
        case "{": return try inlineTable()
        case nil, "\n", "#": throw fail("expected a value")
        default: break
        }
        var word = ""
        while let character = current, !character.isWhitespace, !",]}#".contains(character) {
            word.append(character)
            advance()
        }
        switch word {
        case "true": return .boolean(true)
        case "false": return .boolean(false)
        default: break
        }
        let digits = word.replacing("_", with: "")
        if let number = Int(digits.hasPrefix("+") ? String(digits.dropFirst()) : digits) {
            return .integer(number)
        }
        if Double(digits) != nil {
            throw fail("`\(word)`: only whole numbers are supported")
        }
        throw fail("`\(word)` is not a value: write text in quotes, such as \"\(word)\"")
    }

    mutating func inlineTable() throws(TOMLError) -> TOMLValue {
        advance()
        var pairs: [TOMLPair] = []
        while true {
            skipBlank(newlines: false)
            if current == "}", pairs.isEmpty {
                advance()
                return .table(pairs)
            }
            let path = try keyPath()
            skipBlank(newlines: false)
            guard current == "=" else { throw fail("expected `=` after `\(path)`") }
            advance()
            skipBlank(newlines: false)
            if pairs.contains(where: { $0.path == path }) { throw fail("`\(path)` is set twice in `{ … }`") }
            pairs.append(TOMLPair(path: path, value: try value()))
            skipBlank(newlines: false)
            switch current {
            case ",": advance()
            case "}":
                advance()
                return .table(pairs)
            default: throw fail("expected `,` or `}` in the inline table")
            }
        }
    }

    mutating func array() throws(TOMLError) -> TOMLValue {
        let start = line
        advance()
        var values: [TOMLValue] = []
        while true {
            skipBlank(newlines: true)
            guard let character = current else {
                throw TOMLError(line: start, message: "the list is not closed with `]`")
            }
            if character == "]" {
                advance()
                return .array(values)
            }
            values.append(try value())
            skipBlank(newlines: true)
            if current == nil {
                throw TOMLError(line: start, message: "the list is not closed with `]`")
            } else if current == "," {
                advance()
            } else if current != "]" {
                throw fail("expected `,` or `]` in the list")
            }
        }
    }

    mutating func basicString() throws(TOMLError) -> String {
        advance()
        if current == "\"", position + 1 < characters.count, characters[position + 1] == "\"" {
            throw fail("multi-line strings `\"\"\"` are not supported")
        }
        var text = ""
        while let character = current {
            switch character {
            case "\"":
                advance()
                return text
            case "\n":
                throw fail("the text is not closed with `\"`")
            case "\\":
                advance()
                switch current {
                case "\"": text.append("\"")
                case "\\": text.append("\\")
                case "n": text.append("\n")
                case "t": text.append("\t")
                default: throw fail("unknown escape `\\\(current.map(String.init) ?? "")`")
                }
                advance()
            default:
                text.append(character)
                advance()
            }
        }
        throw fail("the text is not closed with `\"`")
    }

    mutating func literalString() throws(TOMLError) -> String {
        advance()
        var text = ""
        while let character = current, character != "\n" {
            advance()
            if character == "'" { return text }
            text.append(character)
        }
        throw fail("the text is not closed with `'`")
    }

    // MARK: - Blanks

    mutating func skipBlank(newlines: Bool) {
        while let character = current {
            if character == "#" {
                while let next = current, next != "\n" { advance() }
            } else if character == " " || character == "\t" || character == "\r"
                || (newlines && character == "\n")
            {
                advance()
            } else {
                return
            }
        }
    }

    mutating func endOfLine() throws(TOMLError) {
        skipBlank(newlines: false)
        guard let character = current else { return }
        guard character == "\n" else { throw fail("unexpected `\(character)` after the value") }
        advance()
    }
}

extension Character {
    fileprivate var isBareKey: Bool {
        isASCII && (isLetter || isNumber || self == "-" || self == "_")
    }
}
