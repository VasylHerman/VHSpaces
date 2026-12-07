import Carbon
import OSLog
import VHSpacesCore

/// The keybindings as global hotkeys. They are registered only while VHSpaces manages windows,
/// so `alt-h` types as usual when it is disabled or has no permission.
@MainActor
final class HotKeyBindings {
    private let logger = Logger(subsystem: VHSpacesInfo.bundleIdentifier, category: "hotkey")
    private let run: (Command) -> IPCResponse
    private var hotKeys: [HotKey] = []
    private(set) var status = KeybindingStatus()

    init(run: @escaping (Command) -> IPCResponse) {
        self.run = run
    }

    var isRegistered: Bool { !hotKeys.isEmpty || !status.failed.isEmpty }

    /// Register every binding whose command works; one that another app has taken is logged and
    /// reported in `status.failed`, and the others still work.
    func register(_ bindings: [Keybinding], mode: String) {
        unregister()
        status.mode = mode
        for binding in bindings where binding.commands.allSatisfy({ $0.spec.plannedIn == nil }) {
            let name = binding.keys.description
            let commands = binding.commands
            let hotKey = HotKey(
                keyCode: binding.keys.keyCode, modifiers: Self.carbonFlags(binding.keys.modifiers),
                name: "\(name) → \(binding.commandsDescription)"
            ) { [weak self] in self?.pressed(name, commands) }
            if let hotKey {
                hotKeys.append(hotKey)
                status.registered[name] = binding.commandsDescription
            } else {
                status.failed.append(name)
            }
        }
        logger.notice(
            "keybindings (mode \(mode, privacy: .public)): \(self.status.registered.count) registered, \(self.status.failed.count) taken by other apps"
        )
    }

    func unregister() {
        guard isRegistered else { return }
        hotKeys.forEach { $0.unregister() }
        hotKeys = []
        status = KeybindingStatus()
        logger.notice("keybindings unregistered")
    }

    /// Run the key's commands in order; one that fails does not stop the others.
    private func pressed(_ keys: String, _ commands: [Command]) {
        for command in commands { pressed(keys, command) }
    }

    private func pressed(_ keys: String, _ command: Command) {
        let response = run(command)
        if let error = response.error {
            logger.error(
                "\(keys, privacy: .public) → \(command, privacy: .public): \(error, privacy: .public)")
        } else {
            logger.debug("\(keys, privacy: .public) → \(command, privacy: .public)")
        }
    }

    static func carbonFlags(_ modifiers: Set<Modifier>) -> Int {
        modifiers.reduce(0) { flags, modifier in
            switch modifier {
            case .ctrl: flags | controlKey
            case .alt: flags | optionKey
            case .shift: flags | shiftKey
            case .cmd: flags | cmdKey
            }
        }
    }
}
