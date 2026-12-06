import Foundation
import OSLog
import VHSpacesCore

/// Development modes for testing the Accessibility layer on the test Mac before the IPC (#10)
/// exists. Removed once `vhspaces debug-state` can do the same.
@MainActor
enum DevCommands {
    private static let logger = Logger(subsystem: VHSpacesInfo.bundleIdentifier, category: "ax")

    struct Dump: Encodable {
        var visibleFrame: Rect
        var focused: WindowID?
        var windows: [WindowInfo]
        var tileable: [WindowID]
        var milliseconds: Double
        var frameWrites: [FrameWrite]?
    }

    struct FrameWrite: Encodable {
        var window: WindowID
        var requested: Rect
        var actual: Rect?
        var error: String?
    }

    static func run(mode: String, arguments: [String]) {
        let system = AccessibilityWindowSystem()
        switch mode {
        case "--dump-windows":
            guard let file = arguments.first else { return usage() }
            write(dump(system), to: file)
        case "--tile-once":
            guard arguments.count == 2 else { return usage() }
            write(tileOnce(system, bundleID: arguments[0]), to: arguments[1])
        case "--close-window", "--minimize-window":
            guard let raw = arguments.first.flatMap(UInt32.init) else { return usage() }
            let id = WindowID(raw)
            do {
                if mode == "--close-window" {
                    try system.close(id)
                } else {
                    try system.setMinimized(id, true)
                }
                logger.notice("\(mode, privacy: .public) \(id, privacy: .public): done")
            } catch {
                logger.error(
                    "\(mode, privacy: .public) \(id, privacy: .public): \(String(describing: error), privacy: .public)"
                )
            }
        default:
            usage()
        }
    }

    private static func dump(_ system: AccessibilityWindowSystem, writes: [FrameWrite]? = nil) -> Dump {
        let clock = ContinuousClock()
        var windows: [WindowInfo] = []
        let elapsed = clock.measure { windows = system.windows() }
        return Dump(
            visibleFrame: system.visibleFrame(),
            focused: system.focusedWindowID(),
            windows: windows,
            tileable: windows.filter(\.isTileable).map(\.id),
            milliseconds: Double(elapsed.components.attoseconds) / 1e15
                + Double(elapsed.components.seconds) * 1000,
            frameWrites: writes
        )
    }

    /// Tile the standard windows of one app with the layout engine. The bundle ID acts as an
    /// allowlist: windows of every other app are left alone.
    private static func tileOnce(_ system: AccessibilityWindowSystem, bundleID: String) -> Dump {
        let workspace = Workspace(name: "dev")
        let windows = system.windows().filter { $0.app.bundleID == bundleID && $0.isTileable }
        for window in windows {
            workspace.insert(window.id, after: workspace.windowIDs.last)
        }
        let frames = workspace.layout(in: system.visibleFrame(), gaps: Gaps(inner: 8, outer: 8))
        var writes: [FrameWrite] = []
        for id in workspace.windowIDs {
            guard let frame = frames[id] else { continue }
            do {
                let actual = try system.setFrame(frame, of: id)
                writes.append(FrameWrite(window: id, requested: frame, actual: actual))
            } catch {
                writes.append(FrameWrite(window: id, requested: frame, error: "\(error)"))
            }
        }
        logger.notice("tile-once \(bundleID, privacy: .public): \(workspace.notation, privacy: .public)")
        return dump(system, writes: writes)
    }

    private static func write(_ dump: Dump, to file: String) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try encoder.encode(dump).write(to: URL(fileURLWithPath: file))
            logger.notice("wrote \(dump.windows.count) windows to \(file, privacy: .public)")
        } catch {
            logger.error("could not write \(file, privacy: .public): \(error)")
        }
    }

    private static func usage() {
        logger.error(
            "usage: --dump-windows <file> | --tile-once <bundle-id> <file> | --close-window <id> | --minimize-window <id>"
        )
    }
}
