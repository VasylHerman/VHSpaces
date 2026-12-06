import Foundation
import OSLog
import VHSpacesCore

// If VHSpaces crashes, the windows it parked off screen must still come back.
//
// A crash handler may only call async-signal-safe functions: no Accessibility, no allocation,
// no locks. `execv` is one of the few allowed, so the handler replaces the crashing process with
// a fresh VHSpaces in `--restore-windows` mode, which brings the windows back and exits. The
// arguments are prepared up front; the handler only writes the signal number and calls execv.

// nonisolated(unsafe): written once by CrashGuard.install() on the main thread before any
// handler is installed, then only read, by the signal handler and the exception handler.
nonisolated(unsafe) private var restorePath: UnsafeMutablePointer<CChar>?
nonisolated(unsafe) private var restoreArguments: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?
nonisolated(unsafe) private var signalNumberSlot: UnsafeMutablePointer<CChar>?

private func restoreAfterCrash(_ signal: Int32) {
    guard let path = restorePath, let arguments = restoreArguments, let slot = signalNumberSlot else {
        return
    }
    let number = max(0, min(99, Int(signal)))
    slot[0] = CChar(48 + number / 10)
    slot[1] = CChar(48 + number % 10)
    slot[2] = 0
    execv(path, arguments)
    // execv failed. SA_RESETHAND restored the default action, so the crash proceeds as usual.
}

enum CrashGuard {
    static let fatalSignals = [SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGABRT, SIGFPE, SIGSYS]

    /// Prepare the restore command and install the handlers. `options` are passed on, so the
    /// restore touches the same apps (allowlist) and respects dry-run mode.
    @MainActor
    static func install(options: [String]) {
        guard let executable = Bundle.main.executablePath else { return }
        let slot = UnsafeMutablePointer<CChar>.allocate(capacity: 4)
        slot.initialize(repeating: 0, count: 4)
        let words = [executable, "--restore-windows"] + options + ["--after-signal"]
        let arguments = UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>.allocate(capacity: words.count + 2)
        for (index, word) in words.enumerated() {
            arguments[index] = strdup(word)
        }
        arguments[words.count] = slot
        arguments[words.count + 1] = nil
        restorePath = strdup(executable)
        restoreArguments = arguments
        signalNumberSlot = slot

        for signal in fatalSignals {
            var action = sigaction()
            action.__sigaction_u.__sa_handler = { restoreAfterCrash($0) }
            action.sa_flags = SA_RESETHAND | SA_NODEFER
            sigemptyset(&action.sa_mask)
            sigaction(signal, &action, nil)
        }
        // AppKit catches most exceptions on the main thread and logs them; one that escapes
        // anyway ends the process, so restore the windows then.
        NSSetUncaughtExceptionHandler { _ in restoreAfterCrash(SIGABRT) }
        Logger(subsystem: VHSpacesInfo.bundleIdentifier, category: "reconcile").notice(
            "crash guard installed: windows are restored if VHSpaces crashes")
    }
}
