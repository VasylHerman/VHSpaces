import Foundation
import VHSpacesCore

/// The smoke check: TextEdit documents tile, leave and come back with workspaces, minimizing and
/// hiding, and come back on screen when the app stops.
@MainActor
final class Check {
    private let setup: Setup
    private let cleanup: Cleanup
    private let titles = ["a.txt", "b.txt", "c.txt"]
    private(set) var failures = 0
    private var ids: [WindowID] = []
    private var workspace = ""
    private var other = "9"
    private var order = ""
    private var before: [Rect] = []
    private var displays: [Rect] = []
    private let start = Date()

    init(_ setup: Setup, cleanup: Cleanup) {
        self.setup = setup
        self.cleanup = cleanup
    }

    // MARK: Report

    private func step(_ text: String) { print("== \(text)") }
    private func ok(_ text: String) { print("  ok    \(text)") }
    private func warn(_ text: String) { print("  warn  \(text)") }
    private func fail(_ text: String) {
        print("  FAIL  \(text)")
        failures += 1
    }
    private func expect(_ condition: Bool, _ pass: String, else failure: @autoclosure () -> String) {
        if condition { ok(pass) } else { fail(failure()) }
    }

    // MARK: Run

    /// Runs every step; a step the others need stops the run with an error.
    func run() {
        do {
            try startApp()
            try openDocuments()
            try switchWorkspaces()
            try minimize()
            try hide()
            latency()
            try terminate()
        } catch {
            fail("\(error)")
        }
    }

    private func startApp() throws {
        step("start VHSpaces with a temporary config, TextEdit only")
        shell("/usr/bin/pkill", ["-x", "TextEdit"])
        stopApp()
        cleanup.restoreConfig()
        let files = FileManager.default
        try files.createDirectory(
            atPath: (setup.config as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        if cleanup.exists(setup.config) {
            try files.moveItem(atPath: setup.config, toPath: setup.backup)
        }
        try "# temporary config of mise run remote:check\n".write(
            toFile: setup.config, atomically: true, encoding: .utf8)
        shell("/usr/bin/open", [setup.app, "--args", "--allow", "com.apple.TextEdit"])
        guard waitFor(15, { (try? App.state()) != nil }) else {
            throw AppError(description: "the app does not answer")
        }
        let state = try App.state()
        ok("VHSpaces \(state.version) answers")
        expect(
            state.config?.path == setup.config, "uses the temporary config",
            else: "config in use: \(state.config?.path ?? "none")")
    }

    private func openDocuments() throws {
        step("open TextEdit documents")
        let files = FileManager.default
        try? files.removeItem(atPath: setup.docs)
        try files.createDirectory(atPath: setup.docs, withIntermediateDirectories: true)
        for title in titles {
            try "".write(toFile: "\(setup.docs)/\(title)", atomically: true, encoding: .utf8)
        }
        shell("/usr/bin/open", ["-a", "TextEdit"] + titles.map { "\(setup.docs)/\($0)" })
        let managed = waitFor(15) {
            guard let windows = try? self.documents() else { return false }
            return windows.count == self.titles.count && windows.allSatisfy { $0.workspace != nil }
        }
        guard managed else { throw AppError(description: "the documents are not managed") }
        pause(1.5)
        let windows = try documents()
        ok("the app manages \(windows.count) documents")
        ids = windows.map(\.id)
        workspace = windows[0].workspace ?? ""
        other = workspace == "9" ? "8" : "9"
        for window in windows where window.workspace != workspace {
            fail("\(window.title) is on workspace \(window.workspace ?? "none"), not \(workspace)")
        }
        let state = try App.state()
        order = notation(state)
        displays = state.displays.map(\.frame)
        print("  workspace \(workspace): \(order)")
        try checkTiled()
        before = try frames()
    }

    private func switchWorkspaces() throws {
        step("switch to workspace \(other) and back")
        _ = try App.send("workspace", [other])
        pause(1)
        let shown = try frames().filter { frame in
            displays.contains { $0.overlap(with: frame) * 20 > frame.area }
        }
        expect(shown.isEmpty, "the windows left the screen", else: "\(shown.count) windows stay on screen")
        _ = try App.send("workspace", [workspace])
        pause(1)
        try checkSameFrames("workspace back")
    }

    private func minimize() throws {
        let title = titles[1]
        step("minimize \(title) and bring it back")
        systemEvents(
            "tell process \"TextEdit\" to set value of attribute \"AXMinimized\" of window \"\(title)\" to true"
        )
        pause(1.5)
        var now = notation(try App.state())
        expect(
            !windows(in: now).contains(ids[1]), "left the layout while minimized",
            else: "still laid out: \(now)")
        systemEvents(
            "tell process \"TextEdit\" to set value of attribute \"AXMinimized\" of window \"\(title)\" to false"
        )
        pause(1.5)
        now = notation(try App.state())
        expect(now == order, "back in its place: \(order)", else: "layout is \(now), was \(order)")
        try checkSameFrames("unminimized")
    }

    private func hide() throws {
        step("hide TextEdit and show it")
        systemEvents("set visible of process \"TextEdit\" to false")
        pause(1.5)
        var now = notation(try App.state())
        let laidOut = ids.filter(windows(in: now).contains)
        expect(
            laidOut.isEmpty, "hidden windows left the layout", else: "hidden windows still laid out: \(now)")
        systemEvents("set visible of process \"TextEdit\" to true")
        pause(1.5)
        now = notation(try App.state())
        expect(now == order, "back in the same order: \(order)", else: "layout is \(now), was \(order)")
        try checkSameFrames("shown again")
    }

    private func latency() {
        step("latency")
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let log = shell(
            "/usr/bin/log",
            [
                "show", "--start", formatter.string(from: start), "--style", "compact", "--info",
                "--predicate",
                "subsystem == \"com.vasylherman.vhspaces\" AND category == \"reconcile\"",
            ]
        ).output
        let values = log.matches(of: /latency=([0-9.]+)ms/).compactMap { Double($0.output.1) }
        guard let highest = values.max() else { return warn("no reconcile latency in the logs") }
        let slow = values.filter { $0 > 100 }.count
        let summary = "highest \(highest) ms"
        if slow > 0 {
            warn("\(slow) of \(values.count) reconciles over 100 ms, \(summary)")
        } else {
            ok("\(values.count) reconciles, \(summary)")
        }
    }

    private func terminate() throws {
        step("SIGTERM while the windows are on another workspace")
        _ = try App.send("workspace", [other])
        pause(1)
        stopApp()
        pause(0.5)
        for title in titles {
            let numbers = systemEvents(
                "tell process \"TextEdit\" to get {position, size} of window \"\(title)\""
            )
            .split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            guard numbers.count == 4 else {
                fail("\(title): no frame from System Events")
                continue
            }
            let frame = Rect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
            let seen = displays.contains { $0.overlap(with: frame) * 2 > frame.area }
            expect(
                seen, "\(title) is back on screen (\(frame))", else: "\(title) stays off screen (\(frame))")
        }
    }

    // MARK: Helpers

    /// The documents, in title order.
    private func documents() throws -> [WindowState] {
        let windows = try App.state().windows.filter { $0.app.bundleID == "com.apple.TextEdit" }
        return titles.compactMap { title in windows.first { $0.title == title } }
    }

    private func frames() throws -> [Rect] {
        let windows = try App.state().windows
        return ids.compactMap { id in windows.first { $0.id == id }?.frame }
    }

    /// The windows in a notation such as `h[12 v[13 14]]`.
    private func windows(in notation: String) -> Set<WindowID> {
        Set(notation.matches(of: /[0-9]+/).compactMap { UInt32($0.output).map(WindowID.init) })
    }

    private func notation(_ state: DebugState) -> String {
        state.workspaces.first { $0.name == workspace }?.notation ?? ""
    }

    private func checkTiled() throws {
        let state = try App.state()
        guard let display = state.displays.first(where: { $0.workspace == workspace })?.frame else {
            return fail("workspace \(workspace) is on no display")
        }
        let shown = try frames()
        var good = true
        for (index, frame) in shown.enumerated() {
            if !frame.isInside(display) {
                fail("\(titles[index]) (\(frame)) is outside the display (\(display))")
                good = false
            }
            for later in shown.indices.dropFirst(index + 1) where frame.overlap(with: shown[later]) > 4 {
                fail("\(titles[index]) and \(titles[later]) overlap")
                good = false
            }
        }
        if good { ok("\(shown.count) windows tiled inside the display, no overlap") }
    }

    private func checkSameFrames(_ label: String) throws {
        let now = try frames()
        var good = now.count == before.count
        for (index, frame) in zip(now, before).enumerated() where !frame.0.isClose(to: frame.1, tolerance: 2)
        {
            fail("\(label): \(titles[index]) is at \(frame.0), was \(frame.1)")
            good = false
        }
        if good { ok("\(label): every window is back at its frame") }
    }
}
