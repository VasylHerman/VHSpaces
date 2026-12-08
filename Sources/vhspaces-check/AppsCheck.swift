import CoreGraphics
import Foundation
import VHSpacesCore

/// `vhspaces-check --apps`: the basics against real apps beyond TextEdit, each on its own empty
/// workspace so one app's minimum sizes cannot spoil another's. Apps it starts are quit at the
/// end; in apps that were already running it closes only the windows it opened.
@MainActor
final class AppsCheck {
    struct Case {
        let name: String
        let bundleID: String
        /// The process name, for `pgrep` and `pkill`.
        let process: String
        /// Arguments to `open` that bring up a new window.
        let open: [String]
        /// cmd-n opens another window.
        let newWindow: Bool
        /// cmd-o opens an Open panel.
        let openPanel: Bool
        /// With windows open already, `open` only brings the app forward, and focus follows it
        /// to their workspace (Finder): the new window comes with cmd-n there.
        var joinsExisting = false
    }

    let report = Report()
    var failures: Int { report.failures }
    private let setup: Setup
    private let cleanup: Cleanup
    private let start = Date()
    private var home = ""

    init(_ setup: Setup, cleanup: Cleanup) {
        self.setup = setup
        self.cleanup = cleanup
    }

    private var cases: [Case] {
        [
            Case(
                name: "Safari", bundleID: "com.apple.Safari", process: "Safari", open: ["-a", "Safari"],
                newWindow: true, openPanel: true),
            Case(
                name: "Terminal", bundleID: "com.apple.Terminal", process: "Terminal",
                open: ["-a", "Terminal"],
                newWindow: true, openPanel: false),
            Case(
                name: "Notes", bundleID: "com.apple.Notes", process: "Notes", open: ["-a", "Notes"],
                newWindow: false, openPanel: false),
            Case(
                name: "System Settings", bundleID: "com.apple.systempreferences", process: "System Settings",
                open: ["-a", "System Settings"], newWindow: false, openPanel: false),
            Case(
                name: "Dictionary", bundleID: "com.apple.Dictionary", process: "Dictionary",
                open: ["-a", "Dictionary"], newWindow: true, openPanel: false),
            Case(
                name: "TextEdit", bundleID: "com.apple.TextEdit", process: "TextEdit",
                open: ["-a", "TextEdit", "\(setup.docs)/apps.txt"], newWindow: true, openPanel: true),
            Case(
                name: "Finder", bundleID: "com.apple.finder", process: "Finder",
                open: ["\(setup.docs)/finder"], newWindow: true,
                openPanel: false, joinsExisting: true),
            Case(
                name: "Chrome", bundleID: "com.google.Chrome", process: "Google Chrome",
                open: ["-na", "Google Chrome", "--args", "--new-window", "about:blank"], newWindow: true,
                openPanel: false),
        ]
    }

    func run() {
        do {
            try startApp()
            for (index, app) in cases.enumerated() {
                do { try check(app, on: "app\(index + 1)") } catch { report.fail("\(app.name): \(error)") }
            }
            _ = try? App.send("workspace", [home])
            checkLatency(since: start, report)
        } catch {
            report.fail("\(error)")
        }
    }

    private func startApp() throws {
        report.step("start VHSpaces with a temporary config, managing the apps of the check")
        stopApp()
        cleanup.restoreConfig()
        let files = FileManager.default
        try files.createDirectory(
            atPath: (setup.config as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        if cleanup.exists(setup.config) { try files.moveItem(atPath: setup.config, toPath: setup.backup) }
        try "# temporary config of mise run remote:check --apps\n".write(
            toFile: setup.config, atomically: true, encoding: .utf8)
        try? files.removeItem(atPath: setup.docs)
        try files.createDirectory(atPath: setup.docs, withIntermediateDirectories: true)
        try "".write(toFile: "\(setup.docs)/apps.txt", atomically: true, encoding: .utf8)
        // A folder no Finder window shows yet, so opening it makes a new window.
        try files.createDirectory(atPath: "\(setup.docs)/finder", withIntermediateDirectories: true)
        try launchApp(setup, allow: cases.map(\.bundleID))
        home = try App.state().currentWorkspace
        report.ok("VHSpaces \(try App.state().version) answers, on workspace \(home)")
    }

    private func check(_ app: Case, on space: String) throws {
        let launched = shell("/usr/bin/pgrep", ["-x", app.process]).status != 0
        if launched { cleanup.quitOnExit(app.process) }
        var known = Set(try windows(of: app).map(\.id))
        if app.joinsExisting, !known.isEmpty {
            shell("/usr/bin/open", ["-a", app.process])
            _ = waitFor(5) {
                guard let focused = try? App.state().focusedWindow else { return false }
                return known.contains(focused)
            }
            pause(0.5)
            let landed = try App.state().currentWorkspace
            report.step("\(app.name): cmd-n by its windows on workspace \(landed), moved to \(space)")
            press(Key.n, .maskCommand)
            if waitForTiledWindow(of: app, on: landed, excluding: known, seconds: 10) != nil {
                _ = try App.send("move-node-to-workspace", [space])
                _ = try App.send("workspace", [space])
                pause(0.5)
            }
        } else {
            report.step("\(app.name) on workspace \(space)")
            _ = try App.send("workspace", [space])
            pause(0.5)
            // -F: without the windows of an earlier run, which macOS restores after a kill.
            shell("/usr/bin/open", (launched ? ["-F"] : []) + app.open)
        }
        guard let first = waitForTiledWindow(of: app, on: space, excluding: known, seconds: 20) else {
            report.fail("no new \(app.name) window tiles on workspace \(space)")
            if launched {
                quit(app)
            } else {
                for window in try windows(of: app) where !known.contains(window.id) {
                    try close(window.id, of: app)
                }
            }
            return
        }
        known.insert(first.id)
        pause(1.5)
        try checkTiled(space, "its window tiles inside the display")
        let alone = try frame(of: first.id)

        if app.newWindow {
            press(Key.n, .maskCommand)
            if let second = waitForTiledWindow(of: app, on: space, excluding: known, seconds: 10) {
                known.insert(second.id)
                pause(1)
                try checkTiled(space, "cmd-n: a second window tiles beside it")
                try close(second.id, of: app)
                pause(1)
                let back = try frame(of: first.id)
                report.expect(
                    back.map { alone?.isClose(to: $0, tolerance: 2) ?? false } ?? false,
                    "closing it gives the space back",
                    else: "the first window is at \(String(describing: back))")
            } else {
                report.fail("cmd-n opened no window that tiles")
            }
        }

        if app.openPanel {
            try focus(first.id, of: app)
            press(Key.o, .maskCommand)
            let panel = waitForValue(5) {
                try? self.windows(of: app).first { !known.contains($0.id) }
            }
            if let panel {
                let state = try App.state()
                let tiled = state.workspaces.contains { windowNumbers(in: $0.notation).contains(panel.id) }
                let onScreen = state.displays.contains {
                    $0.frame.overlap(with: panel.frame) * 2 > panel.frame.area
                }
                report.expect(
                    !tiled && onScreen, "cmd-o: the Open panel (\(panel.kind)) floats on screen",
                    else: "the Open panel is tiled: \(tiled), on screen: \(onScreen), at \(panel.frame)")
                press(Key.escape)
                _ = waitFor(5) { (try? self.windows(of: app).contains { $0.id == panel.id }) == false }
                pause(0.5)
            } else {
                report.fail("cmd-o opened no panel")
            }
        }

        let tiles = try tiledFrames(on: space)
        _ = try App.send("workspace", [home])
        pause(1)
        let parked = try tiledFrames(on: space).allSatisfy { frame in
            !(try App.state().displays.contains {
                $0.frame.overlap(with: frame.value) * 20 > frame.value.area
            })
        }
        report.expect(
            parked, "its windows leave the screen on workspace \(home)", else: "a window stays on screen")
        _ = try App.send("workspace", [space])
        pause(1)
        let again = try tiledFrames(on: space)
        report.expect(
            tiles.allSatisfy { again[$0.key]?.isClose(to: $0.value, tolerance: 2) == true },
            "and come back to their frames", else: "frames were \(tiles), now \(again)")

        if launched {
            quit(app)
        } else {
            try close(first.id, of: app)
        }
    }

    // MARK: Helpers

    private func windows(of app: Case) throws -> [WindowState] {
        try App.state().windows.filter { $0.app.bundleID == app.bundleID }
    }

    private func waitForTiledWindow(
        of app: Case, on space: String, excluding known: Set<WindowID>, seconds: Double
    )
        -> WindowState?
    {
        waitForValue(seconds) {
            guard let state = try? App.state() else { return nil }
            let tiled = windowNumbers(in: state.workspaces.first { $0.name == space }?.notation ?? "")
            return state.windows.first {
                $0.app.bundleID == app.bundleID && !known.contains($0.id) && tiled.contains($0.id)
            }
        }
    }

    private func frame(of id: WindowID) throws -> Rect? {
        try App.state().windows.first { $0.id == id }?.frame
    }

    private func tiledFrames(on space: String) throws -> [WindowID: Rect] {
        let state = try App.state()
        let tiled = windowNumbers(in: state.workspaces.first { $0.name == space }?.notation ?? "")
        return Dictionary(
            uniqueKeysWithValues: state.windows.filter { tiled.contains($0.id) }.map { ($0.id, $0.frame) })
    }

    /// Every tiled window of the workspace is inside its display, none overlapping.
    private func checkTiled(_ space: String, _ label: String) throws {
        let state = try App.state()
        guard let display = state.displays.first(where: { $0.workspace == space })?.frame else {
            return report.fail("\(label): workspace \(space) is on no display")
        }
        let frames = try tiledFrames(on: space).sorted { $0.key < $1.key }
        var problems: [String] = []
        for (index, window) in frames.enumerated() {
            if !window.value.isInside(display) {
                problems.append("\(window.key) at \(window.value) is outside")
            }
            for other in frames.dropFirst(index + 1) where window.value.overlap(with: other.value) > 4 {
                problems.append("\(window.key) and \(other.key) overlap")
            }
        }
        report.expect(
            problems.isEmpty && !frames.isEmpty, "\(label) (\(frames.count) tiled)",
            else: "\(label): \(problems.isEmpty ? "nothing tiled" : problems.joined(separator: "; "))")
    }

    /// Brings the app forward if the window is not focused, and waits until it is.
    private func focus(_ id: WindowID, of app: Case) throws {
        if (try App.state().focusedWindow) == id { return }
        shell("/usr/bin/open", ["-a", app.process])
        _ = waitFor(3) { (try? App.state().focusedWindow) == id }
    }

    /// Closes a window the check opened with VHSpaces' own `close`, which acts on the focused
    /// window: only when that is the one.
    private func close(_ id: WindowID, of app: Case) throws {
        guard (try App.state().focusedWindow) == id else {
            return report.warn("\(id) is not focused: left open")
        }
        _ = try App.send("close")
        let closed = waitFor(5) { (try? self.windows(of: app).contains { $0.id == id }) == false }
        if !closed { report.warn("\(id) did not close") }
    }

    private func quit(_ app: Case) {
        shell("/usr/bin/pkill", ["-x", app.process])
        _ = waitFor(5) { shell("/usr/bin/pgrep", ["-x", app.process]).status != 0 }
    }
}

/// Retries `value` every quarter second for up to `seconds` until it is not nil.
func waitForValue<T>(_ seconds: Double, _ value: () -> T?) -> T? {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        if let found = value() { return found }
        pause(0.25)
    }
    return value()
}
