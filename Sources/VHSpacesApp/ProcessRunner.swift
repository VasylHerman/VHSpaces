import Foundation
import OSLog
import VHSpacesCore

/// Starts the programs of `exec-and-forget` and `exec-on-workspace-change` as child processes,
/// never waiting for them. Their output goes nowhere; a failure to start is logged.
@MainActor
final class ProcessRunner: ProgramRunner {
    private let logger = Logger(subsystem: VHSpacesInfo.bundleIdentifier, category: "exec")

    /// Apps started from the Dock or at login get a minimal `PATH`; add Homebrew's folders so
    /// commands such as `sketchybar` are found as in a terminal.
    static func environment(adding extra: [String: String]) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        let path = environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        let missing = ["/opt/homebrew/bin", "/usr/local/bin"].filter {
            !path.split(separator: ":").contains(Substring($0))
        }
        environment["PATH"] = (missing + [path]).joined(separator: ":")
        environment.merge(extra) { _, new in new }
        return environment
    }

    func run(_ arguments: [String], environment: [String: String], timeout: Duration?) {
        guard let program = arguments.first else { return }
        let process = Process()
        if program.hasPrefix("/") {
            process.executableURL = URL(fileURLWithPath: program)
            process.arguments = Array(arguments.dropFirst())
        } else {
            // A bare name is looked up on PATH, like a shell does.
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = arguments
        }
        process.environment = Self.environment(adding: environment)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            logger.error(
                "could not run \(program, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return
        }
        logger.debug("started \(program, privacy: .public) (pid \(process.processIdentifier))")
        if let timeout {
            Task { @MainActor in
                try? await Task.sleep(for: timeout)
                if process.isRunning {
                    self.logger.notice("\(program, privacy: .public) ran longer than \(timeout), stopping it")
                    process.terminate()
                }
            }
        }
    }
}
