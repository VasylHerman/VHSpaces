import Foundation
import Synchronization
import VHSpacesCore

/// Where things are on the test Mac.
struct Setup: Sendable {
    let app: String
    let config: String
    let docs: String
    /// This program: it removes itself when it is done, as it was copied over for one run.
    let executable: String

    var backup: String { config + ".check-backup" }
    var cli: String { app + "/Contents/Resources/bin/vhspaces" }

    static func current() -> Setup {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return Setup(
            app: home + "/Applications/VHSpaces.app",
            config: ProcessInfo.processInfo.environment["VHSPACES_CONFIG"]
                ?? home + "/.config/vhspaces/vhspaces.toml",
            docs: "/tmp/vhs-check",
            executable: CommandLine.arguments.first ?? "")
    }
}

// MARK: - Processes

/// Runs a program and returns its exit status and standard output.
@discardableResult
func shell(_ executable: String, _ arguments: [String]) -> (status: Int32, output: String) {
    // The checks run without a run loop, so nothing drains autoreleased objects: without a pool
    // and an explicit close, each call leaves its pipe open, and a soak test runs out of files.
    autoreleasepool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        defer {
            try? pipe.fileHandleForReading.close()
            try? pipe.fileHandleForWriting.close()
        }
        do { try process.run() } catch { return (-1, "") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}

/// Tells System Events to do something, like scripts/test-mac.sh does.
@discardableResult
func systemEvents(_ script: String) -> String {
    shell("/usr/bin/osascript", ["-e", "tell application \"System Events\" to " + script])
        .output.trimmingCharacters(in: .whitespacesAndNewlines)
}

func isAppRunning() -> Bool { shell("/usr/bin/pgrep", ["-x", "VHSpaces"]).status == 0 }

/// Retries `condition` every quarter second for up to `seconds`.
func waitFor(_ seconds: Double, _ condition: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        if condition() { return true }
        Thread.sleep(forTimeInterval: 0.25)
    }
    return condition()
}

func pause(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

func stopApp() {
    shell("/usr/bin/pkill", ["-TERM", "-x", "VHSpaces"])
    if !waitFor(10, { !isAppRunning() }) {
        shell("/usr/bin/pkill", ["-KILL", "-x", "VHSpaces"])
        pause(1)
    }
}

// MARK: - The app

struct AppError: Error, CustomStringConvertible {
    var description: String
}

/// Talks to the running app over its socket, like the CLI.
enum App {
    static func send(_ command: String, _ arguments: [String] = []) throws -> JSONValue? {
        let response = try IPCClient.send(IPCRequest(command: command, args: arguments), timeoutSeconds: 5)
        guard response.ok else { throw AppError(description: response.error ?? "\(command) failed") }
        return response.result
    }

    static func state() throws -> DebugState {
        let data = try JSONEncoder().encode(send("debug-state"))
        return try JSONDecoder().decode(DebugState.self, from: data)
    }
}

// MARK: - Cleanup

/// Puts the real config and the app back, once, from the end of the run or a signal.
final class Cleanup: Sendable {
    private let done = Mutex(false)
    private let mirrored = Mutex(false)
    /// Apps the check started, quit at the end even when it is cut off.
    private let started = Mutex<[String]>([])
    let setup: Setup

    init(_ setup: Setup) { self.setup = setup }

    /// Mirrors the displays (as if the others were unplugged) or stops, and remembers it, so
    /// cleanup always plugs them back.
    @discardableResult
    func mirror(_ on: Bool) -> Bool {
        mirrored.withLock { mirrored in
            mirrored = on
            return mirrorDisplays(on)
        }
    }

    /// Quit this app (a process name) when the check ends.
    func quitOnExit(_ process: String) { started.withLock { $0.append(process) } }

    /// Cleans up once. A second caller (the end of the run while a signal handler cleans up)
    /// waits until it is done, so the program never exits halfway through.
    func perform() {
        done.withLock { done in
            guard !done else { return }
            done = true
            print("== cleanup")
            let files = FileManager.default
            shell("/usr/bin/pkill", ["-x", "TextEdit"])
            shell("/usr/bin/pkill", ["-x", "Calculator"])
            for process in started.withLock({ $0 }) { shell("/usr/bin/pkill", ["-x", process]) }
            try? files.removeItem(atPath: setup.docs)
            try? files.removeItem(atPath: setup.executable)
            if mirrored.withLock({ $0 }) { mirror(false) }
            stopApp()
            restoreConfig()
            shell("/usr/bin/open", [setup.app])
            print("  real config back, VHSpaces restarted as before")
        }
    }

    /// Puts a backup back over the temporary config. A backup left by a run that was cut off is
    /// the real config too, so the next run calls this before making its own.
    func restoreConfig() {
        let files = FileManager.default
        guard exists(setup.backup) else { return }
        try? files.removeItem(atPath: setup.config)
        try? files.moveItem(atPath: setup.backup, toPath: setup.config)
    }

    /// True for a file or a symlink, even one whose target is missing.
    func exists(_ path: String) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: path)) != nil
    }
}

/// Losing the SSH connection must not stop the run halfway: with the output gone, the next print
/// would end it before cleanup, so the run finishes and cleans up instead. SIGINT and SIGTERM
/// clean up and stop. Not in main.swift: a closure there runs on the main actor, and the
/// handler runs on a background queue while the main thread is busy with the check.
func cleanUpOnSignals(_ cleanup: Cleanup) -> [any DispatchSourceSignal] {
    signal(SIGHUP, SIG_IGN)
    signal(SIGPIPE, SIG_IGN)
    return [SIGINT, SIGTERM].map { number in
        signal(number, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
        source.setEventHandler {
            cleanup.perform()
            exit(1)
        }
        source.resume()
        return source
    }
}

// MARK: - Geometry

extension Rect {
    /// Inside `other`, give or take two points.
    func isInside(_ other: Rect) -> Bool {
        minX >= other.minX - 2 && minY >= other.minY - 2 && maxX <= other.maxX + 2
            && maxY <= other.maxY + 2
    }

    func overlap(with other: Rect) -> Double { intersection(other)?.area ?? 0 }
}
