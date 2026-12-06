import AppKit
import Foundation
import OSLog
import VHSpacesCore

/// The running window manager: observes windows and keeps them tiled.
///
/// Until the safety rails (#5) and the menu bar app (#4) land, it only runs with an allowlist
/// (`--allow <bundle-id,...>` or `VHSPACES_ALLOW`), so it never touches other apps' windows.
@MainActor
final class RunMode {
    struct Options {
        var allow: Set<String>
        var dryRun = false
        var gaps = Gaps(inner: 8, outer: 8)
        var stateFile: String?

        /// `--run --allow a,b [--dry-run] [--gaps N] [--state-file PATH]`
        static func parse(_ arguments: [String]) -> Options? {
            var allow = Set(
                (ProcessInfo.processInfo.environment["VHSPACES_ALLOW"] ?? "")
                    .split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty })
            var options = Options(allow: [])
            var rest = arguments[...]
            while let argument = rest.popFirst() {
                switch argument {
                case "--allow":
                    allow.formUnion((rest.popFirst() ?? "").split(separator: ",").map(String.init))
                case "--dry-run":
                    options.dryRun = true
                case "--gaps":
                    let value = Double(rest.popFirst() ?? "") ?? 8
                    options.gaps = Gaps(inner: value, outer: value)
                case "--state-file":
                    options.stateFile = rest.popFirst()
                default:
                    return nil
                }
            }
            guard !allow.isEmpty else { return nil }
            options.allow = allow
            return options
        }
    }

    private let logger = Logger(subsystem: VHSpacesInfo.bundleIdentifier, category: "reconcile")
    private let options: Options
    private let system = AccessibilityWindowSystem()
    private let reconciler: Reconciler
    private lazy var observer = WindowEventObserver { [weak self] event in
        self?.system.onEvent?(event)
    }
    private var nowScheduled = false
    private var settleTask: Task<Void, Never>?
    private var signalSources: [DispatchSourceSignal] = []

    /// How long moves and resizes must pause before VHSpaces snaps windows back.
    private let settleDelay: Duration = .milliseconds(300)

    init(options: Options) {
        self.options = options
        let allow = options.allow
        reconciler = Reconciler(
            system: system,
            workspace: Workspace(name: "1"),
            gaps: options.gaps,
            shouldManage: { window in window.app.bundleID.map(allow.contains) ?? false }
        )
        reconciler.dryRun = options.dryRun
    }

    func run() -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        reconciler.requestReconcile = { [weak self] urgency in self?.schedule(urgency) }
        reconciler.onReconcile = { [weak self] result in self?.report(result) }
        logger.notice(
            "running: allow=\(self.options.allow.sorted().joined(separator: ","), privacy: .public) dryRun=\(self.options.dryRun, privacy: .public)"
        )
        observer.onActivity = { [weak self] pid in self?.system.appIsResponsive(pid) }
        observer.start()
        reconciler.start()
        writeState()
        handleSignals()
        app.run()
        exit(0)
    }

    // MARK: - Scheduling

    /// `.now` runs once on the next main actor turn, however many events arrive before it.
    /// `.settle` waits until moves and resizes pause.
    private func schedule(_ urgency: ReconcileUrgency) {
        switch urgency {
        case .now:
            guard !nowScheduled else { return }
            nowScheduled = true
            Task { @MainActor [weak self] in
                guard let self else { return }
                nowScheduled = false
                reconciler.reconcileIfNeeded()
            }
        case .settle:
            settleTask?.cancel()
            settleTask = Task { @MainActor [weak self, settleDelay] in
                try? await Task.sleep(for: settleDelay)
                guard !Task.isCancelled, let self else { return }
                reconciler.reconcileIfNeeded()
            }
        }
    }

    // MARK: - Reporting

    private func report(_ result: ReconcileResult) {
        let added = result.added.map(\.description).joined(separator: " ")
        let removed = result.removed.map(\.description).joined(separator: " ")
        let ms = { (duration: Duration) in
            Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
        }
        let latency = result.latency.map { String(format: "%.1f", ms($0)) } ?? "-"
        let took = String(format: "%.1f", ms(result.duration))
        logger.notice(
            "reconcile #\(self.reconciler.reconcileCount): \(self.reconciler.workspace.notation, privacy: .public) added=[\(added, privacy: .public)] removed=[\(removed, privacy: .public)] writes=\(result.writes.count) failures=\(result.failures.count) latency=\(latency, privacy: .public)ms took=\(took, privacy: .public)ms"
        )
        writeState()
    }

    struct State: Encodable {
        var notation: String
        var reconcileCount: Int
        var dryRun: Bool
        var allow: [String]
        var windows: [WindowInfo]
        var lastFocused: WindowID?
        var writtenAt: Double
    }

    /// Debug state for testing on the test Mac until `vhspaces debug-state` (#10) exists.
    private func writeState() {
        guard let file = options.stateFile else { return }
        let managed = Set(reconciler.workspace.windowIDs)
        let state = State(
            notation: reconciler.workspace.notation,
            reconcileCount: reconciler.reconcileCount,
            dryRun: options.dryRun,
            allow: options.allow.sorted(),
            windows: system.windows().filter { managed.contains($0.id) },
            lastFocused: reconciler.lastFocused,
            writtenAt: Date().timeIntervalSince1970
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? encoder.encode(state).write(to: URL(fileURLWithPath: file), options: .atomic)
    }

    // MARK: - Signals

    private func handleSignals() {
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    self?.logger.notice("signal \(sig): quitting")
                    NSApplication.shared.terminate(nil)
                }
            }
            source.resume()
            signalSources.append(source)
        }
    }
}
