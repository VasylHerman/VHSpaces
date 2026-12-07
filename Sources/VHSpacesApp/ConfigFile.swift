import Foundation
import OSLog
import VHSpacesCore

/// The config file on disk: where it is, reading it, and noticing when it changes.
@MainActor
final class ConfigFile {
    let path: String
    private let logger = Logger(subsystem: VHSpacesInfo.bundleIdentifier, category: "config")
    /// Modification time, size and inode as last loaded; editors that save by replacing the
    /// file change the inode. Nil before the first load.
    private var fingerprint: [Int]?

    init(path: String = ConfigFile.defaultPath()) {
        self.path = path
    }

    /// `VHSPACES_CONFIG`, else `$XDG_CONFIG_HOME/vhspaces/vhspaces.toml`, else
    /// `~/.config/vhspaces/vhspaces.toml`.
    static func defaultPath() -> String {
        let environment = ProcessInfo.processInfo.environment
        if let path = environment["VHSPACES_CONFIG"], !path.isEmpty { return path }
        let base =
            environment["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : $0 }
            ?? (NSHomeDirectory() as NSString).appendingPathComponent(".config")
        return (base as NSString).appendingPathComponent("vhspaces/vhspaces.toml")
    }

    /// Whether the file was created, changed or deleted since the last load. Cheap: one stat.
    var hasChanged: Bool { currentFingerprint() != fingerprint }

    /// Read and check the file. Nil config on an error: the caller keeps its settings.
    func load() -> (config: Config?, status: ConfigStatus) {
        fingerprint = currentFingerprint()
        guard FileManager.default.fileExists(atPath: path) else {
            logger.notice("no config file at \(self.path, privacy: .public); using the defaults")
            return (.defaults, ConfigStatus(path: path, exists: false))
        }
        let text: String
        do {
            text = try String(contentsOfFile: path, encoding: .utf8)
        } catch {
            let message = "could not read the file: \(error.localizedDescription)"
            logger.error("config: \(message, privacy: .public)")
            return (nil, ConfigStatus(path: path, exists: true, error: message))
        }
        do {
            let config = try Config.parse(text)
            logger.notice(
                "config loaded from \(self.path, privacy: .public): \(config.bindings.count) keybindings, \(config.rules.count) rules"
            )
            return (config, ConfigStatus(path: path, exists: true, ignored: config.ignored))
        } catch {
            logger.error("config \(self.path, privacy: .public): \(error.description, privacy: .public)")
            return (nil, ConfigStatus(path: path, exists: true, error: error.description))
        }
    }

    private func currentFingerprint() -> [Int] {
        var info = stat()
        guard stat(path, &info) == 0 else { return [] }
        return [
            Int(info.st_mtimespec.tv_sec), Int(info.st_mtimespec.tv_nsec), Int(info.st_size),
            Int(info.st_ino),
        ]
    }
}
