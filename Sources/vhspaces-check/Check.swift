import CoreGraphics
import Foundation
import VHSpacesCore

/// The smoke check: TextEdit documents tile, leave and come back with workspaces, minimizing,
/// hiding, moving to another workspace or display, floating and unplugging a display, and come
/// back on screen when the app stops.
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
            try moveToWorkspace()
            try float()
            try drag()
            try secondDisplay()
            try shortcuts()
            try configReload()
            try fixedSize()
            latency()
            try panic()
            try terminate()
        } catch {
            fail("\(error)")
        }
    }

    private func startApp() throws {
        step("start VHSpaces with a temporary config, TextEdit and Calculator only")
        shell("/usr/bin/pkill", ["-x", "TextEdit"])
        shell("/usr/bin/pkill", ["-x", "Calculator"])
        stopApp()
        cleanup.restoreConfig()
        let files = FileManager.default
        try files.createDirectory(
            atPath: (setup.config as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        if cleanup.exists(setup.config) {
            try files.moveItem(atPath: setup.config, toPath: setup.backup)
        }
        try writeConfig(Self.config)
        try launchApp()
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
        print("  workspace \(workspace): \(named(order))")
        try checkTiled("tiling", [0, 1, 2])
        before = try frames()
    }

    private func switchWorkspaces() throws {
        step("switch to workspace \(other) and back")
        _ = try App.send("workspace", [other])
        pause(1)
        let shown = try frames().filter { !isOffScreen($0) }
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
            else: "still laid out: \(named(now))")
        systemEvents(
            "tell process \"TextEdit\" to set value of attribute \"AXMinimized\" of window \"\(title)\" to false"
        )
        pause(1.5)
        now = notation(try App.state())
        expect(
            now == order, "back in its place: \(named(order))",
            else: "layout is \(named(now)), was \(named(order))")
        try checkSameFrames("unminimized")
    }

    private func hide() throws {
        step("hide TextEdit and show it")
        systemEvents("set visible of process \"TextEdit\" to false")
        pause(1.5)
        var now = notation(try App.state())
        let laidOut = ids.filter(windows(in: now).contains)
        expect(
            laidOut.isEmpty, "hidden windows left the layout",
            else: "hidden windows still laid out: \(named(now))")
        systemEvents("set visible of process \"TextEdit\" to true")
        pause(1.5)
        now = notation(try App.state())
        expect(
            now == order, "back in the same order: \(named(order))",
            else: "layout is \(named(now)), was \(named(order))")
        try checkSameFrames("shown again")
    }

    private func moveToWorkspace() throws {
        step("move \(titles[2]) to workspace \(other) and back")
        try focus(2)
        _ = try App.send("move-node-to-workspace", [other])
        pause(1)
        let moved = try window(2)
        expect(
            moved.workspace == other, "it is on workspace \(other)",
            else: "it is on workspace \(moved.workspace ?? "none")")
        expect(isOffScreen(moved.frame), "it left the screen", else: "it stays on screen at \(moved.frame)")
        try checkTiled("the others close the gap", [0, 1])
        _ = try App.send("workspace", [other])
        pause(1)
        try checkTiled("on workspace \(other)", [2], on: other)
        try focus(2)
        _ = try App.send("move-node-to-workspace", [workspace])
        _ = try App.send("workspace", [workspace])
        pause(1)
        try checkTiled("back on workspace \(workspace)", [0, 1, 2])
        try rebase()
    }

    private func float() throws {
        step("float \(titles[1]), move it by hand, tile it again")
        try focus(1)
        _ = try App.send("toggle-floating")
        pause(1)
        var state = try App.state()
        let space = state.workspaces.first { $0.name == workspace }
        expect(
            space?.floating.contains(ids[1]) == true && !windows(in: notation(state)).contains(ids[1]),
            "it floats", else: "not floating: \(named(notation(state)))")
        try checkTiled("the others close the gap", [0, 2])
        let display = try displayFrame(of: workspace)
        let spot = Point(x: display.minX + 120, y: display.minY + 80)
        systemEvents(
            "tell process \"TextEdit\" to set position of window \"\(titles[1])\" to {\(Int(spot.x)), \(Int(spot.y))}"
        )
        pause(1.5)
        let origin = try window(1).frame.origin
        expect(
            abs(origin.x - spot.x) <= 2 && abs(origin.y - spot.y) <= 2, "it stays where it was put",
            else: "moved to \(origin), was put at \(spot)")
        try focus(1)
        _ = try App.send("toggle-floating")
        pause(1)
        state = try App.state()
        expect(
            windows(in: notation(state)).contains(ids[1]), "tiled again: \(named(notation(state)))",
            else: "still floating: \(named(notation(state)))")
        try checkTiled("tiling", [0, 1, 2])
        try rebase()
    }

    private func drag() throws {
        step("drag \(titles[0]) by its title bar, hold it, let go")
        try focus(0)
        releaseModifiers()  // a modifier left held by an earlier run turns this into an Option-drag
        let start = try window(0).frame
        // The empty part of the title bar: right of the window buttons, left of the title,
        // which opens a menu or drags the document when pressed.
        let from = CGPoint(x: start.minX + 100, y: start.minY + 14)
        let offset = CGPoint(x: 160, y: 120)
        mouse(.mouseMoved, at: from)
        mouse(.leftMouseDown, at: from)
        for step in 1...12 {
            let fraction = Double(step) / 12
            mouse(
                .leftMouseDragged,
                at: CGPoint(x: from.x + offset.x * fraction, y: from.y + offset.y * fraction))
            pause(0.02)
        }
        pause(0.6)
        let held = try window(0).frame
        // The window trails the pointer a little; clearly moved is enough.
        expect(
            held.minX - start.minX > offset.x / 2 && held.minY - start.minY > offset.y / 2,
            "it stays where it is dragged while the button is down",
            else: "it is at \(held) while held, dragged from \(start)")
        mouse(.leftMouseUp, at: CGPoint(x: from.x + offset.x, y: from.y + offset.y))
        pause(0.6)
        let after = try window(0).frame
        expect(
            after.isClose(to: start, tolerance: 2), "it snaps back when let go",
            else: "it is at \(after), its tile is \(start)")
    }

    /// Posts a mouse event like a real mouse, in global coordinates (top left of the main display).
    private func mouse(_ type: CGEventType, at point: CGPoint) {
        let event = CGEvent(
            mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
        // No modifiers: an Option-drag makes macOS tile the window itself.
        event?.flags = []
        event?.post(tap: .cghidEventTap)
        pause(0.02)
    }

    private func secondDisplay() throws {
        let initial = try App.state()
        guard initial.displays.count >= 2 else { return step("second display: none, skipped") }
        step("move \(titles[0]) to the other display, unplug it, plug it back")
        try focus(0)
        _ = try App.send("move-node-to-monitor", ["--wrap-around", "next"])
        pause(1)
        let there = try window(0).workspace ?? ""
        expect(
            there != workspace && !there.isEmpty, "it is on workspace \(there)",
            else: "it stays on \(workspace)")
        try checkTiled("inside the other display", [0], on: there)
        try checkTiled("the others close the gap", [1, 2])

        guard cleanup.mirror(true) else { return fail("could not mirror the displays") }
        let unplugged = waitFor(10) { (try? App.state().displays.count) == 1 }
        pause(1.5)
        expect(unplugged, "unplugged: one display left", else: "the app still sees several displays")
        try refreshDisplays()
        let waiting = try window(0)
        expect(
            waiting.workspace == there && isOffScreen(waiting.frame),
            "it waits off screen on workspace \(there)",
            else: "it is on \(waiting.workspace ?? "none") at \(waiting.frame)")
        try checkTiled("the others stay tiled", [1, 2])
        _ = try App.send("workspace", [there])
        pause(1)
        try checkTiled("workspace \(there) shows on the main display", [0], on: there)
        _ = try App.send("workspace", [workspace])
        pause(1)

        guard cleanup.mirror(false) else { return fail("could not stop mirroring") }
        let plugged = waitFor(10) { (try? App.state().displays.count) == initial.displays.count }
        pause(1.5)
        expect(
            plugged, "plugged back: \(initial.displays.count) displays", else: "a display is still missing")
        try refreshDisplays()
        try checkTiled("workspace \(there) is back on its display", [0], on: there)
        try focus(0)
        _ = try App.send("move-node-to-workspace", [workspace])
        pause(1)
        try checkTiled("back on workspace \(workspace)", [0, 1, 2])
        try rebase()
    }

    /// Every reconcile within 100 ms of its event, not counting the time an app itself took to
    /// answer (the app logs each app slower than 20 ms: `listing TextEdit took 0.17 seconds`),
    /// which VHSpaces cannot shorten: an app that opens documents answers only when done.
    private func fixedSize() throws {
        step("a window with a fixed size: Calculator")
        let since = Date()
        shell("/usr/bin/open", ["-a", "Calculator"])
        let opened = waitFor(10) { (try? self.calculator())?.workspace == self.workspace }
        guard opened else { return fail("Calculator is not managed on workspace \(workspace)") }
        pause(1.5)
        let size = try calculator()?.frame.size
        for space in [other, workspace] {
            _ = try App.send("workspace", [space])
            pause(1)
        }
        let display = try displayFrame(of: workspace)
        guard let calculator = try calculator() else { return fail("Calculator is gone") }
        expect(
            calculator.frame.size == size && calculator.frame.isInside(display),
            "it keeps its size (\(calculator.frame.size)) inside the display",
            else: "it is at \(calculator.frame), was \(size.map(\.description) ?? "?")")
        let overlapping = try frames().filter { $0.overlap(with: calculator.frame) > 4 }
        expect(
            overlapping.isEmpty, "the documents do not overlap it",
            else: "\(overlapping.count) documents overlap it")
        try checkTiled("the documents still tile", [0, 1, 2])
        let fixed = logLines(since: since, category: "ax").filter {
            $0.contains("\(calculator.id) has a fixed size")
        }
        expect(
            fixed.count == 1, "asked to resize once, then only moved",
            else: "\(fixed.count) fixed-size lines in the log")
        shell("/usr/bin/pkill", ["-x", "Calculator"])
        _ = waitFor(5) { (try? self.calculator()) == nil }
        pause(1)
        try checkTiled("without it", [0, 1, 2])
        try rebase()
    }

    private func calculator() throws -> WindowState? {
        try App.state().windows.first { $0.app.bundleID == Self.calculator && $0.kind == .standard }
    }

    private func logLines(since: Date, category: String) -> [Substring] {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return shell(
            "/usr/bin/log",
            [
                "show", "--start", formatter.string(from: since), "--style", "compact", "--info",
                "--predicate", "subsystem == \"com.vasylherman.vhspaces\" AND category == \"\(category)\"",
            ]
        ).output.split(separator: "\n")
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
                "subsystem == \"com.vasylherman.vhspaces\" AND (category == \"reconcile\" OR category == \"ax\")",
            ]
        ).output
        var reconciles: [(latency: Double, apps: Double, line: String)] = []
        var apps = 0.0
        for line in log.split(separator: "\n") {
            if let match = line.firstMatch(of: /listing (.+) took ([0-9.]+) seconds/) {
                apps += (Double(match.output.2) ?? 0) * 1000
            } else if let match = line.firstMatch(of: /latency=([0-9.]+)ms took=[0-9.]+ms listing=[0-9.]+ms/)
            {
                if let latency = Double(match.output.1) {
                    reconciles.append((latency, apps, String(match.output.0)))
                }
                apps = 0
            } else if line.contains("latency=") {
                apps = 0  // a reconcile with no latency: nothing waited for it
            }
        }
        guard let slowest = reconciles.max(by: { $0.latency < $1.latency }) else {
            return warn("no reconcile latency in the logs")
        }
        let slow = reconciles.filter { $0.latency - $0.apps > 100 }
        let busy = reconciles.filter { $0.latency > 100 && $0.latency - $0.apps <= 100 }
        let summary = "slowest \(slowest.line)"
        if let first = slow.first {
            fail("\(slow.count) of \(reconciles.count) reconciles over the 100 ms goal: \(first.line)")
        } else {
            ok("\(reconciles.count) reconciles within 100 ms, not counting busy apps; \(summary)")
        }
        for reconcile in busy {
            print("        \(Int(reconcile.apps)) ms of \(Int(reconcile.latency)) ms waiting for a busy app")
        }
    }

    private func shortcuts() throws {
        step("keyboard shortcuts")
        guard let awayKey = Self.digitKeys[other], let home = Self.digitKeys[workspace] else {
            return warn("workspace names are not digits: skipped")
        }
        try focus(0)
        press(awayKey, .maskAlternate)
        pause(1)
        var state = try App.state()
        let away = try frames().allSatisfy(isOffScreen)
        expect(
            state.currentWorkspace == other && away,
            "alt-\(other) shows workspace \(other)", else: "current workspace is \(state.currentWorkspace)")
        press(home, .maskAlternate)
        pause(1)
        state = try App.state()
        expect(
            state.currentWorkspace == workspace, "alt-\(workspace) comes back",
            else: "current workspace is \(state.currentWorkspace)")
        try checkSameFrames("alt-\(workspace)")

        // Left to right as tiled now.
        let shown = try frames()
        let leftToRight = ids.indices.sorted { shown[$0].minX < shown[$1].minX }
        try focus(leftToRight[0])
        press(Self.keyL, .maskAlternate)
        pause(0.6)
        state = try App.state()
        expect(
            state.focusedWindow == ids[leftToRight[1]],
            "alt-l focuses \(titles[leftToRight[1]]), to the right",
            else: "focus is on \(name(of: state.focusedWindow))")
        press(Self.keyH, .maskAlternate)
        pause(0.6)
        state = try App.state()
        expect(
            state.focusedWindow == ids[leftToRight[0]],
            "alt-h focuses \(titles[leftToRight[0]]), to the left",
            else: "focus is on \(name(of: state.focusedWindow))")

        let moving = leftToRight[1]
        try focus(moving)
        press(Self.keyH, [.maskAlternate, .maskShift])
        pause(1)
        let moved = try frames()
        expect(
            moved.indices.allSatisfy { moved[moving].minX <= moved[$0].minX },
            "alt-shift-h moves \(titles[moving]) to the left end",
            else: "\(titles[moving]) is at \(moved[moving])")
        try checkTiled("after the move", [0, 1, 2])
        try rebase()
    }

    private func configReload() throws {
        step("edit the config while the app runs")
        try writeConfig(Self.config + "[gaps]\ninner.horizontal = 20\nouter.left = 30\n")
        let applied = waitFor(5) { (try? App.state().gaps.innerHorizontal) == 20 }
        pause(1)
        expect(applied, "new gaps apply within seconds", else: "the gaps did not change")
        let display = try displayFrame(of: workspace)
        var sorted = try frames().sorted { $0.minX < $1.minX }
        expect(
            abs(sorted[0].minX - display.minX - 30) <= 2, "30 points at the left edge",
            else: "the left window starts at \(sorted[0].minX), the display at \(display.minX)")
        expect(
            abs(sorted[1].minX - sorted[0].maxX - 20) <= 2, "20 points between windows",
            else: "\(sorted[1].minX - sorted[0].maxX) points between windows")

        try writeConfig(Self.config + "[gaps\n")
        let reported = waitFor(5) { (try? App.state().config?.error) != nil }
        let state = try App.state()
        expect(
            reported, "a broken config is reported: \(state.config?.error ?? "")",
            else: "no error in debug-state")
        expect(
            state.gaps.innerHorizontal == 20, "the previous settings stay",
            else: "gaps are \(state.gaps.innerHorizontal) now")

        try writeConfig(Self.config)
        let restored = waitFor(5) {
            guard let state = try? App.state() else { return false }
            return state.gaps.innerHorizontal == 0 && state.config?.error == nil
        }
        pause(1)
        sorted = try frames().sorted { $0.minX < $1.minX }
        expect(
            restored && abs(sorted[0].minX - display.minX) <= 2, "the config without gaps applies again",
            else: "gaps or error stay: \(String(describing: try? App.state().config?.error))")
        try checkTiled("tiling", [0, 1, 2])
        try rebase()
    }

    private func panic() throws {
        step("panic key ctrl-alt-cmd-esc while the windows are on another workspace")
        try parkDocuments()
        press(Self.keyEscape, [.maskControl, .maskAlternate, .maskCommand])
        expect(waitFor(10) { !isAppRunning() }, "the app quits", else: "the app still runs")
        checkOnScreen()

        // Start it again for the SIGTERM step.
        try launchApp()
        let managed = waitFor(15) {
            guard let windows = try? self.documents() else { return false }
            return windows.count == self.titles.count && windows.allSatisfy { $0.workspace != nil }
        }
        guard managed else { throw AppError(description: "the documents are not managed after a restart") }
        pause(1.5)
        workspace = try window(0).workspace ?? workspace
        other = workspace == "9" ? "8" : "9"
        ok("started again, the documents are on workspace \(workspace)")
    }

    private func terminate() throws {
        step("SIGTERM while the windows are on another workspace")
        try parkDocuments()
        stopApp()
        pause(0.5)
        checkOnScreen()
    }

    /// Shows the other workspace, so the documents wait off screen.
    private func parkDocuments() throws {
        _ = try App.send("workspace", [other])
        pause(1)
        let parked = try frames().allSatisfy(isOffScreen)
        expect(parked, "the documents wait off screen", else: "a document stays on screen")
    }

    /// With the app gone: every document is mostly on a display.
    private func checkOnScreen() {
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

    /// A config file replaces the default keys, so it binds the ones the check presses.
    private static let config = """
        # temporary config of mise run remote:check
        [mode.main.binding]
        alt-h = 'focus left'
        alt-l = 'focus right'
        alt-shift-h = 'move left'

        """ + digitKeys.keys.sorted().map { "alt-\($0) = 'workspace \($0)'\n" }.joined()
    private static let digitKeys: [String: CGKeyCode] = [
        "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28, "9": 25, "0": 29,
    ]
    private static let calculator = "com.apple.calculator"
    private static let keyH: CGKeyCode = 4
    private static let keyL: CGKeyCode = 37
    private static let keyEscape: CGKeyCode = 53

    private func writeConfig(_ text: String) throws {
        try text.write(toFile: setup.config, atomically: true, encoding: .utf8)
    }

    private func launchApp() throws {
        shell("/usr/bin/open", [setup.app, "--args", "--allow", "com.apple.TextEdit,\(Self.calculator)"])
        guard waitFor(15, { (try? App.state()) != nil }) else {
            throw AppError(description: "the app does not answer")
        }
    }

    /// Presses and releases a key with modifiers, like the keyboard does, then lets go of the
    /// modifiers: otherwise macOS keeps them as held, and a later drag becomes an Option-drag.
    private func press(_ key: CGKeyCode, _ flags: CGEventFlags) {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
            pause(0.03)
        }
        releaseModifiers()
    }

    private func releaseModifiers() {
        let release = CGEvent(source: nil)
        release?.type = .flagsChanged
        release?.flags = []
        release?.post(tap: .cghidEventTap)
        pause(0.03)
    }

    private func name(of id: WindowID?) -> String {
        id.flatMap { ids.firstIndex(of: $0) }.map { titles[$0] } ?? id.map(\.description) ?? "nothing"
    }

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

    /// A notation with document names for window numbers: `h[a.txt c.txt b.txt]`.
    private func named(_ notation: String) -> String {
        notation.replacing(/[0-9]+/) { match in
            ids.firstIndex(of: WindowID(UInt32(match.output) ?? 0)).map { titles[$0] } ?? String(match.output)
        }
    }

    private func notation(_ state: DebugState) -> String {
        state.workspaces.first { $0.name == workspace }?.notation ?? ""
    }

    /// The documents at `indices` are tiled on `space` (the check's workspace by default):
    /// all there, inside its display, none overlapping.
    private func checkTiled(_ label: String, _ indices: [Int], on space: String? = nil) throws {
        let space = space ?? workspace
        let state = try App.state()
        guard let display = state.displays.first(where: { $0.workspace == space })?.frame else {
            return fail("\(label): workspace \(space) is on no display")
        }
        let laidOut = windows(in: state.workspaces.first { $0.name == space }?.notation ?? "")
        var good = true
        var shown: [(index: Int, frame: Rect)] = []
        for index in indices {
            guard let window = state.windows.first(where: { $0.id == ids[index] }),
                laidOut.contains(ids[index])
            else {
                fail("\(label): \(titles[index]) is not tiled on workspace \(space)")
                good = false
                continue
            }
            if !window.frame.isInside(display) {
                fail("\(label): \(titles[index]) (\(window.frame)) is outside the display (\(display))")
                good = false
            }
            for earlier in shown where earlier.frame.overlap(with: window.frame) > 4 {
                fail("\(label): \(titles[earlier.index]) and \(titles[index]) overlap")
                good = false
            }
            shown.append((index, window.frame))
        }
        let names = indices.map { titles[$0] }.joined(separator: ", ")
        if good { ok("\(label): \(names) tiled inside the display, no overlap") }
    }

    /// Focuses a document the way a user can, by opening it again, and waits for the app to see it.
    private func focus(_ index: Int) throws {
        shell("/usr/bin/open", ["-a", "TextEdit", "\(setup.docs)/\(titles[index])"])
        guard waitFor(5, { (try? App.state().focusedWindow) == self.ids[index] }) else {
            throw AppError(description: "could not focus \(titles[index])")
        }
        pause(0.3)
    }

    private func window(_ index: Int) throws -> WindowState {
        guard let window = try App.state().windows.first(where: { $0.id == ids[index] }) else {
            throw AppError(description: "\(titles[index]) is gone")
        }
        return window
    }

    private func displayFrame(of space: String) throws -> Rect {
        guard let frame = try App.state().displays.first(where: { $0.workspace == space })?.frame else {
            throw AppError(description: "workspace \(space) is on no display")
        }
        return frame
    }

    /// Less than a twentieth of the window is on any display.
    private func isOffScreen(_ frame: Rect) -> Bool {
        !displays.contains { $0.overlap(with: frame) * 20 > frame.area }
    }

    private func refreshDisplays() throws { displays = try App.state().displays.map(\.frame) }

    /// The layout after a step that may reorder it is the one later steps expect.
    private func rebase() throws {
        let state = try App.state()
        order = notation(state)
        displays = state.displays.map(\.frame)
        before = try frames()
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
