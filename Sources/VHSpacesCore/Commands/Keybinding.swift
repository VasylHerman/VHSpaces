// Keybindings: a key combination such as `alt-shift-h` and the command it runs. The app
// registers them as global hotkeys; the config (#15) will change them. Keys are named by their
// place on a US keyboard, so `alt-h` is the same physical key whatever layout is selected.

public enum Modifier: String, CaseIterable, Hashable, Sendable, Comparable {
    case ctrl, alt, shift, cmd

    public static func < (lhs: Modifier, rhs: Modifier) -> Bool {
        allCases.firstIndex(of: lhs) ?? 0 < allCases.firstIndex(of: rhs) ?? 0
    }

    /// Other names people write: `option`, `opt`, `control`, `command`.
    static let aliases: [String: Modifier] = [
        "ctrl": .ctrl, "control": .ctrl, "alt": .alt, "option": .alt, "opt": .alt,
        "shift": .shift, "cmd": .cmd, "command": .cmd,
    ]
}

/// A key and its modifiers, written `alt-shift-h`: modifiers first, then the key, joined by `-`.
public struct KeyCombo: Hashable, Sendable, CustomStringConvertible {
    public var modifiers: Set<Modifier>
    /// The key's name, e.g. `h`, `1`, `slash`, `space`, `escape`.
    public var key: String

    /// macOS virtual key code of the key (the same numbers as `kVK_ANSI_H` and so on): the
    /// physical key, found from the name through the config's key mapping.
    public var keyCode: Int

    public var description: String {
        (modifiers.sorted().map(\.rawValue) + [key]).joined(separator: "-")
    }

    /// A key named as on a US keyboard.
    public init(_ modifiers: Set<Modifier>, _ key: String) {
        self.init(modifiers, key, keyCode: Self.keyCodes[key] ?? 0)
    }

    public init(_ modifiers: Set<Modifier>, _ key: String, keyCode: Int) {
        self.modifiers = modifiers
        self.key = key
        self.keyCode = keyCode
    }

    /// The same physical keys and modifiers, whatever the names.
    public func isSameKeys(as other: KeyCombo) -> Bool {
        keyCode == other.keyCode && modifiers == other.modifiers
    }

    /// `alt-h`; a key without modifiers, such as `esc`, only with `requireModifier: false` (in
    /// binding modes, which are on only for a moment). Key names go through `mapping`.
    public static func parse(
        _ text: String, requireModifier: Bool = true, mapping: KeyMapping = .qwerty
    ) throws(KeyComboError) -> KeyCombo {
        let parts = text.lowercased().split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard let key = parts.last, !key.isEmpty else { throw .noKey(text) }
        var modifiers: Set<Modifier> = []
        for part in parts.dropLast() {
            guard let modifier = Modifier.aliases[part] else { throw .unknownModifier(part, in: text) }
            guard modifiers.insert(modifier).inserted else { throw .repeatedModifier(part, in: text) }
        }
        guard let code = mapping.codes[key] else { throw .unknownKey(key, in: text) }
        guard !modifiers.isEmpty || !requireModifier else { throw .noModifier(text) }
        return KeyCombo(modifiers, key, keyCode: code)
    }

    /// Every key name, in the order the docs list them.
    public static let keyNames: [String] =
        (UnicodeScalar("a").value...UnicodeScalar("z").value).compactMap {
            UnicodeScalar($0).map(String.init)
        }
        + (0...9).map(String.init)
        + [
            "minus", "equal", "leftsquarebracket", "rightsquarebracket", "backslash", "semicolon", "quote",
            "comma", "period", "slash", "backtick", "space", "tab", "enter", "backspace", "esc",
            "left", "right", "up", "down",
        ]
        + (1...12).map { "f\($0)" }

    /// Virtual key codes of the ANSI (US) keyboard, from Carbon's `Events.h`.
    static let keyCodes: [String: Int] = [
        "a": 0x00, "s": 0x01, "d": 0x02, "f": 0x03, "h": 0x04, "g": 0x05, "z": 0x06, "x": 0x07,
        "c": 0x08, "v": 0x09, "b": 0x0B, "q": 0x0C, "w": 0x0D, "e": 0x0E, "r": 0x0F, "y": 0x10,
        "t": 0x11, "1": 0x12, "2": 0x13, "3": 0x14, "4": 0x15, "6": 0x16, "5": 0x17, "equal": 0x18,
        "9": 0x19, "7": 0x1A, "minus": 0x1B, "8": 0x1C, "0": 0x1D, "rightsquarebracket": 0x1E, "o": 0x1F,
        "u": 0x20, "leftsquarebracket": 0x21, "i": 0x22, "p": 0x23, "enter": 0x24, "l": 0x25, "j": 0x26,
        "quote": 0x27, "k": 0x28, "semicolon": 0x29, "backslash": 0x2A, "comma": 0x2B,
        "slash": 0x2C, "n": 0x2D, "m": 0x2E, "period": 0x2F, "tab": 0x30, "space": 0x31,
        "backtick": 0x32, "backspace": 0x33, "esc": 0x35,
        "f1": 0x7A, "f2": 0x78, "f3": 0x63, "f4": 0x76, "f5": 0x60, "f6": 0x61, "f7": 0x62,
        "f8": 0x64, "f9": 0x65, "f10": 0x6D, "f11": 0x67, "f12": 0x6F,
        "left": 0x7B, "right": 0x7C, "down": 0x7D, "up": 0x7E,
    ]
}

/// `key-mapping` in the config: which physical key each key name means. Key names are those of
/// a US (QWERTY) keyboard unless a preset or the custom table says otherwise.
public struct KeyMapping: Hashable, Sendable {
    public var codes: [String: Int]

    public static let qwerty = KeyMapping(codes: KeyCombo.keyCodes)

    public static let presets = ["qwerty", "dvorak", "colemak"]

    /// A preset: the letters and signs as that layout types them, on their physical keys.
    public static func preset(_ name: String) -> KeyMapping? {
        let moved: [String: String]
        switch name {
        case "qwerty": moved = [:]
        case "dvorak": moved = dvorak
        case "colemak": moved = colemak
        default: return nil
        }
        var codes = KeyCombo.keyCodes
        for (name, place) in moved { codes[name] = KeyCombo.keyCodes[place] }
        return KeyMapping(codes: codes)
    }

    /// `[key-mapping.key-notation-to-key-code]`: a name for the key at a US key name's place,
    /// such as `й = 'q'`.
    public func adding(_ names: [String: String]) -> KeyMapping {
        var codes = self.codes
        for (name, place) in names {
            if let code = KeyCombo.keyCodes[place] { codes[name.lowercased()] = code }
        }
        return KeyMapping(codes: codes)
    }

    /// The Dvorak name → the US name of the same physical key.
    static let dvorak: [String: String] = [
        "quote": "q", "comma": "w", "period": "e", "p": "r", "y": "t", "f": "y", "g": "u", "c": "i",
        "r": "o", "l": "p", "slash": "leftsquarebracket", "equal": "rightsquarebracket",
        "o": "s", "e": "d", "u": "f", "i": "g", "d": "h", "h": "j", "t": "k", "n": "l",
        "s": "semicolon", "minus": "quote", "semicolon": "z", "q": "x", "j": "c", "k": "v", "x": "b",
        "b": "n", "w": "comma", "v": "period", "z": "slash", "leftsquarebracket": "minus",
        "rightsquarebracket": "equal",
    ]

    /// The Colemak name → the US name of the same physical key.
    static let colemak: [String: String] = [
        "f": "e", "p": "r", "g": "t", "j": "y", "l": "u", "u": "i", "y": "o", "semicolon": "p",
        "r": "s", "s": "d", "t": "f", "d": "g", "n": "j", "e": "k", "i": "l", "o": "semicolon",
        "k": "n",
    ]
}

public enum KeyComboError: Error, Hashable, Sendable, CustomStringConvertible {
    case noKey(String)
    case noModifier(String)
    case unknownModifier(String, in: String)
    case repeatedModifier(String, in: String)
    case unknownKey(String, in: String)

    public var description: String {
        switch self {
        case .noKey(let text):
            "'\(text)' has no key: write modifiers and a key, such as alt-h"
        case .noModifier(let text):
            "'\(text)' needs a modifier (ctrl, alt, shift or cmd), such as alt-\(text)"
        case .unknownModifier(let word, let text):
            "unknown modifier '\(word)' in '\(text)': use ctrl, alt, shift or cmd"
        case .repeatedModifier(let word, let text):
            "'\(word)' appears twice in '\(text)'"
        case .unknownKey(let key, let text):
            "unknown key '\(key)' in '\(text)': use a letter, a digit, or a key name such as slash or space"
        }
    }
}

public struct Keybinding: Hashable, Sendable {
    public var keys: KeyCombo
    /// What the key runs, in order; never empty.
    public private(set) var commands: [Command]
    /// The first command.
    public var command: Command { commands[0] }

    public init(_ keys: KeyCombo, _ command: Command) {
        self.keys = keys
        self.commands = [command]
    }

    /// Nil without commands.
    public init?(_ keys: KeyCombo, commands: [Command]) {
        guard !commands.isEmpty else { return nil }
        self.keys = keys
        self.commands = commands
    }

    /// `focus left`, or `reload-config; mode main` for several.
    public var commandsDescription: String { commands.map(\.description).joined(separator: "; ") }

    /// The i3-style defaults. A binding whose command is still planned is not registered, so its
    /// keys keep working as usual until the command ships.
    public static let defaults: [Keybinding] = {
        let vim: [(String, Direction)] = [("h", .left), ("j", .down), ("k", .up), ("l", .right)]
        return vim.map { Keybinding(KeyCombo([.alt], $0.0), .focus($0.1)) }
            + vim.map { Keybinding(KeyCombo([.alt, .shift], $0.0), .move($0.1)) }
            + Command.defaultWorkspaces.map { Keybinding(KeyCombo([.alt], $0.raw), .workspace($0)) }
            + Command.defaultWorkspaces.map {
                Keybinding(KeyCombo([.alt, .shift], $0.raw), .moveNodeToWorkspace($0))
            }
            + vim.map {
                Keybinding(
                    KeyCombo([.alt, .ctrl, .shift], $0.0),
                    .moveWorkspaceToMonitor(.direction($0.1), wrapAround: false))
            }
            + [
                Keybinding(KeyCombo([.alt], "tab"), .workspaceBackAndForth),
                Keybinding(
                    KeyCombo([.alt, .shift], "tab"), .moveWorkspaceToMonitor(.next, wrapAround: true)),
            ]
            + Command.defaultWorkspaces.map {
                Keybinding(KeyCombo([.alt, .ctrl], $0.raw), .summonWorkspace($0))
            }
            + vim.map {
                Keybinding(KeyCombo([.alt, .ctrl], $0.0), .focusMonitor(.direction($0.1), wrapAround: false))
            }
            + [
                Keybinding(KeyCombo([.alt], "slash"), .layout([.tiles, .set(.horizontal), .set(.vertical)])),
                Keybinding(
                    KeyCombo([.alt], "comma"), .layout([.accordion, .set(.horizontal), .set(.vertical)])),
                Keybinding(KeyCombo([.alt], "minus"), .resize(.smart, -50)),
                Keybinding(KeyCombo([.alt], "equal"), .resize(.smart, 50)),
                Keybinding(KeyCombo([.alt, .shift], "minus"), .resize(.smartOpposite, -50)),
                Keybinding(KeyCombo([.alt, .shift], "equal"), .resize(.smartOpposite, 50)),
                Keybinding(KeyCombo([.ctrl, .alt], "b"), .balance),
                Keybinding(KeyCombo([.alt, .shift], "space"), .toggleFloating),
                Keybinding(KeyCombo([.ctrl, .alt], "r"), .reloadConfig),
            ]
    }()

    /// Brings every window back and quits VHSpaces. Always registered and cannot be changed.
    public static let panic = KeyCombo([.ctrl, .alt, .cmd], "esc")
}
