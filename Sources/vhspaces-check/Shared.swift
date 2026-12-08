import CoreGraphics
import Foundation
import VHSpacesCore

/// Prints the steps and results of a check and counts the failures.
@MainActor
final class Report {
    private(set) var failures = 0

    func step(_ text: String) { print("== \(text)") }
    func ok(_ text: String) { print("  ok    \(text)") }
    func warn(_ text: String) { print("  warn  \(text)") }
    func note(_ text: String) { print("        \(text)") }
    func fail(_ text: String) {
        print("  FAIL  \(text)")
        failures += 1
    }
    func expect(_ condition: Bool, _ pass: String, else failure: @autoclosure () -> String) {
        if condition { ok(pass) } else { fail(failure()) }
    }
}

// MARK: - Input, like a keyboard and a mouse

enum Key {
    static let digits: [String: CGKeyCode] = [
        "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28, "9": 25, "0": 29,
    ]
    static let h: CGKeyCode = 4
    static let l: CGKeyCode = 37
    static let n: CGKeyCode = 45
    static let o: CGKeyCode = 31
    static let w: CGKeyCode = 13
    static let escape: CGKeyCode = 53
}

/// Presses and releases a key with modifiers, then lets go of the modifiers: otherwise macOS
/// keeps them as held, and a later drag becomes an Option-drag.
func press(_ key: CGKeyCode, _ flags: CGEventFlags = []) {
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
        pause(0.03)
    }
    releaseModifiers()
}

func releaseModifiers() {
    let release = CGEvent(source: nil)
    release?.type = .flagsChanged
    release?.flags = []
    release?.post(tap: .cghidEventTap)
    pause(0.03)
}

/// A mouse event in global coordinates (top left of the main display), without modifiers: an
/// Option-drag makes macOS tile the window itself.
func postMouse(_ type: CGEventType, at point: CGPoint) {
    let event = CGEvent(
        mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
    event?.flags = []
    event?.post(tap: .cghidEventTap)
    pause(0.02)
}

// MARK: - The app

/// Starts VHSpaces.app managing only `allow` (bundle IDs) and waits until it answers.
func launchApp(_ setup: Setup, allow: [String]) throws {
    shell("/usr/bin/open", [setup.app, "--args", "--allow", allow.joined(separator: ",")])
    guard waitFor(15, { (try? App.state()) != nil }) else {
        throw AppError(description: "the app does not answer")
    }
}

/// The windows in a notation such as `h[12 v[13 14]]`.
func windowNumbers(in notation: String) -> Set<WindowID> {
    Set(notation.matches(of: /[0-9]+/).compactMap { UInt32($0.output).map(WindowID.init) })
}

/// The app's log lines of one category since `since`.
func logLines(since: Date, predicate: String) -> [Substring] {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
    return shell(
        "/usr/bin/log",
        [
            "show", "--start", formatter.string(from: since), "--style", "compact", "--info", "--predicate",
            "subsystem == \"com.vasylherman.vhspaces\" AND (\(predicate))",
        ]
    ).output.split(separator: "\n")
}

/// A reconcile from the log: when it ended, its latency (event to frames written) and how much
/// of that was spent waiting for apps.
struct LoggedReconcile {
    let at: Date
    let latency: Double
    let apps: Double
    let line: String

    /// Over the 100 ms goal by VHSpaces' own time, not counting busy apps.
    var isSlow: Bool { latency - apps > 100 }
}

/// The reconciles since `since` that have a latency. The app logs each listing or frame write
/// that waits for an app (`listing TextEdit took 0.17 seconds`, `write Terminal #12 took 0.03
/// seconds`), which VHSpaces cannot shorten; the waits within a reconcile's span, by their
/// timestamps, count as the apps' time.
func loggedReconciles(since: Date) -> [LoggedReconcile] {
    let lines = logLines(since: since, predicate: "category == \"reconcile\" OR category == \"ax\"")
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
    let time = { (line: Substring) in formatter.date(from: String(line.prefix(23))) }
    var waits: [(at: Date, seconds: Double)] = []
    for line in lines {
        if let match = line.firstMatch(of: /(?:listing|write) .+ took ([0-9.]+) seconds/), let at = time(line)
        {
            waits.append((at, Double(match.output.1) ?? 0))
        }
    }
    var reconciles: [LoggedReconcile] = []
    for line in lines {
        guard let match = line.firstMatch(of: /latency=([0-9.]+)ms took=([0-9.]+)ms listing=[0-9.]+ms/),
            let latency = Double(match.output.1), let took = Double(match.output.2), let end = time(line)
        else { continue }
        // The app waits between the event and the frames written: during the reconcile, and
        // before it while the main thread lists a busy app for another reason. A wait is logged
        // when it ends, so only its part after the event counts.
        let start = end.addingTimeInterval(-max(latency, took) / 1000 - 0.002)
        let apps = waits.filter { $0.at >= start && $0.at <= end }
            .reduce(0) { $0 + min($1.seconds, $1.at.timeIntervalSince(start)) * 1000 }
        reconciles.append(
            LoggedReconcile(at: end, latency: latency, apps: apps, line: String(match.output.0)))
    }
    return reconciles
}

/// A command the app ran (a key, the CLI), from `command move left took=12.3ms`.
struct LoggedCommand {
    let at: Date
    let name: String
    let took: Double
}

/// The commands since `since` other than queries, which the app does not log.
func loggedCommands(since: Date) -> [LoggedCommand] {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
    return logLines(since: since, predicate: "category == \"reconcile\"").compactMap { line in
        guard let match = line.firstMatch(of: /command (.+) took=([0-9.]+)ms/),
            let at = formatter.date(from: String(line.prefix(23))), let took = Double(match.output.2)
        else { return nil }
        return LoggedCommand(at: at, name: String(match.output.1), took: took)
    }
}

/// Every reconcile since `since` within 100 ms of its event, not counting busy apps.
@MainActor
func checkLatency(since: Date, _ report: Report) {
    report.step("latency")
    let reconciles = loggedReconciles(since: since)
    guard let slowest = reconciles.max(by: { $0.latency < $1.latency }) else {
        return report.warn("no reconcile latency in the logs")
    }
    let slow = reconciles.filter(\.isSlow)
    if let first = slow.first {
        report.fail("\(slow.count) of \(reconciles.count) reconciles over the 100 ms goal: \(first.line)")
        for reconcile in slow.dropFirst() { report.note(reconcile.line) }
    } else {
        report.ok(
            "\(reconciles.count) reconciles within 100 ms, not counting busy apps; slowest \(slowest.line)")
    }
    for reconcile in reconciles where reconcile.latency > 100 && reconcile.latency - reconcile.apps <= 100 {
        report.note("\(Int(reconcile.apps)) ms of \(Int(reconcile.latency)) ms waiting for a busy app")
    }
}
