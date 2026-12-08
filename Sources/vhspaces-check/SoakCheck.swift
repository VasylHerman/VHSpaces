// `vhspaces-check --soak [--minutes N]`: VHSpaces under steady use for an hour or so. TextEdit
// windows open and close, move between workspaces, minimize and come back, float and tile, while
// focus and workspaces change. Every minute it samples the app (memory, descriptors, threads, CPU)
// and checks that no window is lost off screen. At the end it compares the start with the end.
// With `--mixed`, Terminal and Chrome windows join in, so a slow app shows in the listing time of
// every reconcile.
import CoreGraphics
import Foundation
import VHSpacesCore

@MainActor
final class SoakCheck {
    let report = Report()
    var failures: Int { report.failures }
    private let setup: Setup
    private let cleanup: Cleanup
    private let minutes: Int
    private let mixed: Bool
    private let start = Date()
    private var random: SplitMix
    private var nextDocument = 1
    private var actions: [String: Int] = [:]
    private var samples: [Sample] = []
    private var pid: String = ""

    private static let workspaces = ["1", "2", "3", "4"]
    private static let maxWindows = 8
    private static let config = """
        # temporary config of mise run remote:check --soak
        [mode.main.binding]
        alt-h = 'focus left'
        alt-l = 'focus right'

        """

    /// An app whose windows the soak uses.
    private struct SoakApp {
        let name: String
        let process: String
        let bundleID: String
    }

    private static let textEdit = SoakApp(
        name: "TextEdit", process: "TextEdit", bundleID: "com.apple.TextEdit")
    private static let others = [
        SoakApp(name: "Terminal", process: "Terminal", bundleID: "com.apple.Terminal"),
        SoakApp(name: "Google Chrome", process: "Google Chrome", bundleID: "com.google.Chrome"),
    ]
    private var apps: [SoakApp] { mixed ? [Self.textEdit] + Self.others : [Self.textEdit] }
    private var names: Set<String> { Set(apps.map(\.name)) }

    init(_ setup: Setup, cleanup: Cleanup, minutes: Int, seed: UInt64, mixed: Bool = false) {
        self.setup = setup
        self.cleanup = cleanup
        self.minutes = minutes
        self.mixed = mixed
        random = SplitMix(seed: seed)
    }

    func run() {
        do {
            try startApp()
            report.step(
                "soak: \(minutes) minutes of \(apps.map(\.name).joined(separator: ", ")) windows, seed \(random.seed)"
            )
            let end = start.addingTimeInterval(Double(minutes) * 60)
            var nextSample = Date()
            while Date() < end {
                if Date() >= nextSample {
                    try sample()
                    nextSample = nextSample.addingTimeInterval(60)
                }
                guard isAppRunning(), shell("/usr/bin/pgrep", ["-x", "VHSpaces"]).output.trimmed == pid else {
                    report.fail("VHSpaces stopped or restarted during the soak (was pid \(pid))")
                    return
                }
                try act()
                pause(random.next(in: 0.3...1.5))
            }
            try restoreMinimized()
            pause(2)
            try sample()
            summarize()
            if mixed { for app in Self.others { shell("/usr/bin/pkill", ["-x", app.process]) } }
        } catch {
            report.fail("\(error)")
        }
    }

    private func startApp() throws {
        report.step(
            "start VHSpaces with a temporary config, only \(apps.map(\.name).joined(separator: ", ")) allowed"
        )
        stopApp()
        cleanup.restoreConfig()
        let files = FileManager.default
        try files.createDirectory(
            atPath: (setup.config as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        if cleanup.exists(setup.config) { try files.moveItem(atPath: setup.config, toPath: setup.backup) }
        try Self.config.write(toFile: setup.config, atomically: true, encoding: .utf8)
        for app in apps { shell("/usr/bin/pkill", ["-x", app.process]) }
        try? files.removeItem(atPath: setup.docs)
        try files.createDirectory(atPath: setup.docs, withIntermediateDirectories: true)
        try launchApp(setup, allow: apps.map(\.bundleID))
        pid = shell("/usr/bin/pgrep", ["-x", "VHSpaces"]).output.trimmed
        _ = try App.send("workspace", ["1"])
        for _ in 0..<3 { try openDocument() }
        if mixed { for app in Self.others { openWindow(of: app) } }
        pause(mixed ? 5 : 2)
        let count = try App.state().windows.filter { names.contains($0.app.name) && $0.managed }.count
        report.ok("VHSpaces \(try App.state().version) answers (pid \(pid)), \(count) windows open")
    }

    // MARK: - Use

    private func act() throws {
        let state = try App.state()
        let windows = state.windows.filter { names.contains($0.app.name) && $0.kind == .standard }
        let open = windows.filter { !$0.isMinimized }
        // From the app, not from memory: Terminal reports a minimized window as a dialog.
        let minimized = state.windows.filter { names.contains($0.app.name) && $0.isMinimized }
        var choices: [(String, Int)] = [
            ("workspace", 4), ("move", 3), ("focus", 3), ("keys", 2), ("resize", 1), ("float", 1),
            ("swap", 1),
        ]
        if windows.count < (mixed ? 12 : Self.maxWindows) { choices.append(("open", 3)) }
        if open.count > 2 { choices.append(("close", 2)) }
        if open.count > 2 && minimized.count < 2 { choices.append(("minimize", 1)) }
        if !minimized.isEmpty { choices.append(("restore", 2)) }
        let action = random.pick(choices)
        actions[action, default: 0] += 1
        switch action {
        case "open":
            let app = random.element(apps)
            if app.name == Self.textEdit.name { try openDocument() } else { openWindow(of: app) }
        case "close": _ = try? App.send("close")
        case "workspace": _ = try App.send("workspace", [random.element(Self.workspaces)])
        case "move": _ = try? App.send("move-node-to-workspace", [random.element(Self.workspaces)])
        case "focus": _ = try? App.send("focus", [random.element(["left", "right", "up", "down"])])
        case "keys": press(random.element([Key.h, Key.l]), .maskAlternate)
        case "resize": _ = try? App.send("resize", ["width", random.element(["+40", "-40"])])
        case "float": _ = try? App.send("toggle-floating")
        case "swap": _ = try? App.send("swap", [random.element(["left", "right"])])
        case "minimize":
            setMinimized(random.element(open), true)
        case "restore":
            setMinimized(random.element(minimized), false)
        default: break
        }
    }

    private func openDocument() throws {
        let path = "\(setup.docs)/soak-\(nextDocument).txt"
        nextDocument += 1
        try "soak\n".write(toFile: path, atomically: true, encoding: .utf8)
        shell("/usr/bin/open", ["-F", "-a", "TextEdit", path])
    }

    /// A new window with a title of its own, since System Events finds windows by title:
    /// Terminal opens one per folder, named after it; Chrome one per `--new-window`.
    private func openWindow(of app: SoakApp) {
        let name = "\(app.process == "Terminal" ? "term" : "chrome")-\(nextDocument)"
        nextDocument += 1
        switch app.process {
        case "Terminal":
            let folder = "\(setup.docs)/\(name)"
            try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            shell("/usr/bin/open", ["-F", "-a", "Terminal", folder])
        default:
            shell(
                "/usr/bin/open",
                ["-F", "-na", app.name, "--args", "--new-window", "data:text/html,<title>\(name)</title>"])
        }
    }

    private func setMinimized(_ window: WindowState, _ on: Bool) {
        let process = apps.first { $0.name == window.app.name }?.process ?? window.app.name
        let title = window.title.replacingOccurrences(of: "\"", with: "\\\"")
        _ = systemEvents(
            "tell process \"\(process)\" to set value of attribute \"AXMinimized\" of window \"\(title)\" to \(on)"
        )
    }

    private func restoreMinimized() throws {
        for window in try App.state().windows where names.contains(window.app.name) && window.isMinimized {
            setMinimized(window, false)
        }
    }

    // MARK: - Samples

    private struct Sample {
        let minute: Int
        let rss: Int  // KiB
        let cpu: Double  // seconds
        let descriptors: Int
        let threads: Int
        let windows: Int
    }

    private func sample() throws {
        let minute = Int(Date().timeIntervalSince(start) / 60)
        let ps = shell("/bin/ps", ["-o", "rss=,time=", "-p", pid]).output.split(
            whereSeparator: \.isWhitespace)
        let rss = ps.first.flatMap { Int($0) } ?? 0
        let cpu = ps.dropFirst().first.map { cpuSeconds(String($0)) } ?? 0
        let descriptors = shell("/usr/sbin/lsof", ["-p", pid]).output.split(separator: "\n").count - 1
        let threads = shell("/bin/ps", ["-M", "-p", pid]).output.split(separator: "\n").count - 1
        let lost = try lostWindows()
        let count = try App.state().windows.filter { names.contains($0.app.name) }.count
        samples.append(
            Sample(
                minute: minute, rss: rss, cpu: cpu, descriptors: descriptors, threads: threads, windows: count
            ))
        report.note(
            "minute \(minute): \(rss / 1024) MiB, cpu \(String(format: "%.1f", cpu)) s, \(descriptors) files, "
                + "\(threads) threads, \(count) windows")
        if !lost.isEmpty { report.fail("minute \(minute): \(lost.joined(separator: "; "))") }
    }

    /// Windows that are not where they belong: on a shown workspace but off screen, or on a hidden
    /// one but still on screen. Asked twice, a second apart, so a window on its way is not counted.
    private func lostWindows() throws -> [String] {
        func check() throws -> [String] {
            let state = try App.state()
            let shown = Set(state.displays.map(\.workspace))
            return state.windows.compactMap { window in
                guard names.contains(window.app.name), window.managed, !window.isMinimized,
                    let workspace = window.workspace
                else { return nil }
                let onScreen = state.displays.contains {
                    $0.frame.overlap(with: window.frame) * 2 > window.frame.area
                }
                if shown.contains(workspace) && !onScreen {
                    return
                        "\(window.id) \(window.title) on shown workspace \(workspace) is off screen at \(window.frame)"
                }
                // A parked window keeps a corner on screen, so macOS lets it stay there.
                let parked = Parking.isParked(window.frame, on: state.displays.map(\.frame))
                if !shown.contains(workspace) && !window.floating && !parked {
                    return
                        "\(window.id) \(window.title) on hidden workspace \(workspace) is not parked, at \(window.frame)"
                }
                return nil
            }
        }
        guard try !check().isEmpty else { return [] }
        pause(1)
        return try check()
    }

    private func cpuSeconds(_ text: String) -> Double {
        // `ps` gives minutes:seconds.hundredths, or hours:minutes:seconds.
        text.split(separator: ":").reduce(0) { $0 * 60 + (Double($1) ?? 0) }
    }

    // MARK: - Verdict

    private func summarize() {
        report.step("after \(minutes) minutes")
        report.note(
            actions.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        let window = max(1, min(10, samples.count / 3))
        let first = samples.prefix(window)
        let last = samples.suffix(window)
        func median(_ values: [Int]) -> Int { values.sorted()[values.count / 2] }
        guard !first.isEmpty, !last.isEmpty else { return report.fail("no samples") }

        let rssStart = median(first.map(\.rss))
        let rssEnd = median(last.map(\.rss))
        let allowed = rssStart + max(10 * 1024, rssStart / 4)
        report.expect(
            rssEnd <= allowed, "memory steady: \(rssStart / 1024) → \(rssEnd / 1024) MiB",
            else: "memory grew: \(rssStart / 1024) → \(rssEnd / 1024) MiB (allowed \(allowed / 1024))")
        let filesStart = median(first.map(\.descriptors))
        let filesEnd = median(last.map(\.descriptors))
        report.expect(
            filesEnd <= filesStart + 10, "open files steady: \(filesStart) → \(filesEnd)",
            else: "open files grew: \(filesStart) → \(filesEnd)")
        let threadsStart = median(first.map(\.threads))
        let threadsEnd = median(last.map(\.threads))
        report.expect(
            threadsEnd <= threadsStart + 5, "threads steady: \(threadsStart) → \(threadsEnd)",
            else: "threads grew: \(threadsStart) → \(threadsEnd)")
        if let cpu = samples.last?.cpu {
            report.note("cpu: \(String(format: "%.1f", cpu)) s in \(minutes) min")
        }

        let reconciles = loggedReconciles(since: start)
        guard !reconciles.isEmpty else { return report.fail("no reconcile latency in the logs") }
        let span = Double(window) * 60
        let early = reconciles.filter { $0.at < start.addingTimeInterval(span) }.map { $0.latency - $0.apps }
        let late = reconciles.filter { $0.at > (reconciles.last?.at ?? start).addingTimeInterval(-span) }
            .map { $0.latency - $0.apps }
        func percentile(_ values: [Double], _ p: Double) -> Double {
            guard !values.isEmpty else { return 0 }
            let sorted = values.sorted()
            return sorted[min(sorted.count - 1, Int(Double(sorted.count) * p))]
        }
        let earlyP95 = percentile(early, 0.95)
        let lateP95 = percentile(late, 0.95)
        let text = { (values: [Double]) in
            "p50 \(Int(percentile(values, 0.5))) ms, p95 \(Int(percentile(values, 0.95))) ms (\(values.count))"
        }
        report.expect(
            // Under 50 ms, half the goal, a change is noise: a quiet start made 15 → 42 ms fail.
            lateP95 <= max(earlyP95 * 1.5, earlyP95 + 20, 50),
            "latency steady, without busy apps: first \(window) min \(text(early)), last \(text(late))",
            else: "latency grew: first \(window) min \(text(early)), last \(text(late))")
        let slow = reconciles.filter(\.isSlow)
        let share = Double(slow.count) / Double(reconciles.count)
        report.expect(
            share <= 0.01,
            "\(slow.count) of \(reconciles.count) reconciles over 100 ms, not counting busy apps",
            else: "\(slow.count) of \(reconciles.count) reconciles over 100 ms: \(slow.first?.line ?? "")")
        for reconcile in slow.prefix(5) { report.note(reconcile.line) }

        // Listing: every reconcile asks each app in turn, so the slowest apps add up.
        let listings = reconciles.compactMap { reconcile in
            reconcile.line.firstMatch(of: /listing=([0-9.]+)ms/).flatMap { Double($0.output.1) }
        }
        report.note("listing per reconcile: \(text(listings))")
        for (app, times) in slowListings(since: start).sorted(by: { $0.value.count > $1.value.count }) {
            report.note(
                "\(app): \(times.count) listings over 20 ms, p50 \(Int(percentile(times, 0.5))) ms, "
                    + "max \(Int(times.max() ?? 0)) ms")
        }

        // Commands: from the key to the frames written, apps' waits included.
        let commands = loggedCommands(since: start)
        guard !commands.isEmpty else { return report.fail("no commands in the logs") }
        let earlyCommands = commands.filter { $0.at < start.addingTimeInterval(span) }.map(\.took)
        let lateCommands = commands.filter { $0.at > (commands.last?.at ?? start).addingTimeInterval(-span) }
            .map(\.took)
        let earlyCommandsP95 = percentile(earlyCommands, 0.95)
        report.expect(
            percentile(lateCommands, 0.95) <= max(earlyCommandsP95 * 1.5, earlyCommandsP95 + 20, 50),
            "commands steady: first \(window) min \(text(earlyCommands)), last \(text(lateCommands))",
            else:
                "commands got slower: first \(window) min \(text(earlyCommands)), last \(text(lateCommands))")
        let all = commands.map(\.took)
        report.note("commands: \(text(all))")
        for command in commands.sorted(by: { $0.took > $1.took }).prefix(5) {
            report.note("command \(command.name) took \(String(format: "%.1f", command.took)) ms")
        }
    }
}

/// A small seeded random generator, so a soak run can be repeated with `--seed`.
struct SplitMix: RandomNumberGenerator {
    let seed: UInt64
    private var state: UInt64

    init(seed: UInt64) {
        self.seed = seed
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func next(in range: ClosedRange<Double>) -> Double { Double.random(in: range, using: &self) }

    mutating func element<T>(_ values: [T]) -> T { values[Int.random(in: 0..<values.count, using: &self)] }

    /// One of the names, as likely as its weight.
    mutating func pick(_ weighted: [(String, Int)]) -> String {
        var roll = Int.random(in: 0..<weighted.reduce(0) { $0 + $1.1 }, using: &self)
        for (name, weight) in weighted {
            if roll < weight { return name }
            roll -= weight
        }
        return weighted[0].0
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
