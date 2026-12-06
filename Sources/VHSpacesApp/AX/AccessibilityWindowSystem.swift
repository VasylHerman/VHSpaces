import AppKit
import ApplicationServices
import OSLog
import VHSpacesCore

/// `WindowSystem` backed by the macOS Accessibility API.
///
/// Every call goes to the apps over AX, with a short messaging timeout per app, so a hung app
/// costs at most `AX.messagingTimeout` per call. Events (#9) are not wired up yet.
@MainActor
final class AccessibilityWindowSystem: WindowSystem {
    var onEvent: (@MainActor (WindowSystemEvent) -> Void)?

    private let logger = Logger(subsystem: VHSpacesInfo.bundleIdentifier, category: "ax")
    private var appElements: [pid_t: AXUIElement] = [:]
    /// Window elements by ID, refreshed by `windows()`.
    private var windowElements: [WindowID: (element: AXUIElement, pid: pid_t)] = [:]

    // MARK: - WindowSystem

    func windows() -> [WindowInfo] {
        var result: [WindowInfo] = []
        var elements: [WindowID: (element: AXUIElement, pid: pid_t)] = [:]
        for app in regularApps() {
            let appElement = element(for: app.processIdentifier)
            let info = AppInfo(
                pid: app.processIdentifier,
                bundleID: app.bundleIdentifier,
                name: app.localizedName ?? app.bundleIdentifier ?? "pid \(app.processIdentifier)"
            )
            for window in appElement.elements(AX.Attribute.windows) {
                guard let rawID = window.windowID,
                    let snapshot = snapshot(of: window, id: WindowID(rawID), app: info)
                else { continue }
                result.append(snapshot)
                elements[snapshot.id] = (window, app.processIdentifier)
            }
        }
        windowElements = elements
        // Stable order: by app, then by window ID.
        return result.sorted { ($0.app.pid, $0.id) < ($1.app.pid, $1.id) }
    }

    func focusedWindowID() -> WindowID? {
        guard let app = NSWorkspace.shared.frontmostApplication,
            let window = element(for: app.processIdentifier).element(AX.Attribute.focusedWindow),
            let id = window.windowID
        else { return nil }
        return WindowID(id)
    }

    func visibleFrame() -> Rect {
        guard let screen = NSScreen.screens.first else { return .zero }
        return ScreenGeometry.axRect(fromAppKit: screen.visibleFrame)
    }

    @discardableResult
    func setFrame(_ frame: Rect, of window: WindowID) throws(WindowSystemError) -> Rect {
        let element = try windowElement(window)
        // Size, position, size: some apps clamp a new size against the old position (or the
        // other way round), so setting the size again after moving lands on the requested frame.
        let size = CGSize(width: frame.width, height: frame.height)
        let origin = CGPoint(x: frame.minX, y: frame.minY)
        _ = element.setSize(size)
        let moved = element.setPoint(origin)
        let resized = element.setSize(size)
        try check(moved, window, "set position")
        try check(resized, window, "set size")
        guard let point = element.point, let actual = element.size else {
            throw .operationFailed(window, reason: "could not read the frame back")
        }
        return Rect(x: point.x, y: point.y, width: actual.width, height: actual.height)
    }

    func focus(_ window: WindowID) throws(WindowSystemError) {
        let element = try windowElement(window)
        guard let pid = windowElements[window]?.pid,
            let app = NSRunningApplication(processIdentifier: pid)
        else { throw .windowNotFound(window) }
        _ = element.set(AX.Attribute.main, kCFBooleanTrue)
        try check(element.perform(AX.Action.raise), window, "raise")
        app.activate()
    }

    // MARK: - Private

    private func regularApps() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { app in
            app.activationPolicy == .regular && !app.isTerminated
                && app.processIdentifier != ProcessInfo.processInfo.processIdentifier
        }
    }

    private func element(for pid: pid_t) -> AXUIElement {
        if let cached = appElements[pid] { return cached }
        let element = AXUIElement.application(pid)
        appElements[pid] = element
        return element
    }

    private func snapshot(of window: AXUIElement, id: WindowID, app: AppInfo) -> WindowInfo? {
        guard window.string(AX.Attribute.role) == AX.Role.window,
            let point = window.point, let size = window.size
        else { return nil }
        return WindowInfo(
            id: id,
            app: app,
            title: window.string(AX.Attribute.title) ?? "",
            frame: Rect(x: point.x, y: point.y, width: size.width, height: size.height),
            kind: Self.kind(subrole: window.string(AX.Attribute.subrole)),
            isMinimized: window.bool(AX.Attribute.minimized) ?? false,
            isFullscreen: window.bool(AX.Attribute.fullScreen) ?? false
        )
    }

    static func kind(subrole: String?) -> WindowKind {
        switch subrole {
        case AX.Subrole.standardWindow: .standard
        case AX.Subrole.dialog, AX.Subrole.systemDialog: .dialog
        case AX.Subrole.floatingWindow, AX.Subrole.systemFloatingWindow: .floating
        default: .other
        }
    }

    private func windowElement(_ window: WindowID) throws(WindowSystemError) -> AXUIElement {
        if windowElements[window] == nil {
            _ = windows()  // the window may be new since the last refresh
        }
        guard let element = windowElements[window]?.element else { throw .windowNotFound(window) }
        return element
    }

    private func check(_ error: AXError, _ window: WindowID, _ operation: String) throws(WindowSystemError) {
        switch error {
        case .success:
            return
        case .invalidUIElement:
            windowElements[window] = nil
            throw .windowNotFound(window)
        default:
            logger.error(
                "\(operation, privacy: .public) failed for \(window, privacy: .public): AXError \(error.rawValue)"
            )
            throw .operationFailed(window, reason: "\(operation): AXError \(error.rawValue)")
        }
    }
}

/// Conversions between AppKit screen coordinates (origin bottom-left of the primary display,
/// y up) and Accessibility coordinates (origin top-left of the primary display, y down).
enum ScreenGeometry {
    @MainActor
    static func axRect(fromAppKit rect: CGRect) -> Rect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return Rect(
            x: rect.minX,
            y: primaryHeight - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }
}
