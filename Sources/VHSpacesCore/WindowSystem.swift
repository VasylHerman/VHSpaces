// The boundary between Core and the operating system.
//
// All window access goes through `WindowSystem`. The app implements it with the Accessibility
// API (#7); tests use `FakeWindowSystem` from VHSpacesTestSupport. Core logic depends only on
// this protocol, so it runs without permissions or real windows.

/// Stable identifier of a window (the window server's `CGWindowID`).
public struct WindowID: Hashable, Sendable, Comparable, Codable, CustomStringConvertible {
    public var rawValue: UInt32

    public init(_ rawValue: UInt32) {
        self.rawValue = rawValue
    }

    /// Encoded as a plain number.
    public init(from decoder: any Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(UInt32.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static func < (lhs: WindowID, rhs: WindowID) -> Bool { lhs.rawValue < rhs.rawValue }

    public var description: String { "#\(rawValue)" }
}

/// Process identifier of an app.
public typealias ProcessID = Int32

/// A running app with a user interface.
public struct AppInfo: Hashable, Sendable, Codable {
    public var pid: ProcessID
    public var bundleID: String?
    public var name: String

    public init(pid: ProcessID, bundleID: String?, name: String) {
        self.pid = pid
        self.bundleID = bundleID
        self.name = name
    }
}

/// What kind of window this is, from its Accessibility role and subrole.
public enum WindowKind: String, Hashable, Sendable, Codable {
    /// A normal document or app window (`AXWindow` / `AXStandardWindow`). Only these are tiled.
    case standard
    /// A dialog or system dialog (`AXDialog`, `AXSystemDialog`), or a panel that calls itself a
    /// standard window but has no title bar buttons, such as TextEdit's Open panel.
    case dialog
    /// A floating panel, palette or utility window (`AXFloatingWindow`, `AXSystemFloatingWindow`).
    case floating
    /// Anything else, including sheets and windows with an unknown subrole.
    case other
}

extension WindowKind {
    /// Classifies a window from its Accessibility subrole (`AXSubrole`) and whether it has any of
    /// the close, minimize and zoom buttons. Some apps show an Open or Save panel as an
    /// `AXStandardWindow`; it has none of the buttons a document window has, and it should float.
    public init(subrole: String?, hasTitleBarButtons: Bool) {
        switch subrole {
        case "AXStandardWindow": self = hasTitleBarButtons ? .standard : .dialog
        case "AXDialog", "AXSystemDialog": self = .dialog
        case "AXFloatingWindow", "AXSystemFloatingWindow": self = .floating
        default: self = .other
        }
    }
}

/// A snapshot of one window.
public struct WindowInfo: Hashable, Sendable, Codable {
    public var id: WindowID
    public var app: AppInfo
    public var title: String
    public var frame: Rect
    public var kind: WindowKind
    public var isMinimized: Bool
    public var isFullscreen: Bool

    public init(
        id: WindowID,
        app: AppInfo,
        title: String = "",
        frame: Rect,
        kind: WindowKind = .standard,
        isMinimized: Bool = false,
        isFullscreen: Bool = false
    ) {
        self.id = id
        self.app = app
        self.title = title
        self.frame = frame
        self.kind = kind
        self.isMinimized = isMinimized
        self.isFullscreen = isFullscreen
    }

    /// Whether VHSpaces should tile this window: standard, not minimized, not native fullscreen.
    public var isTileable: Bool {
        kind == .standard && !isMinimized && !isFullscreen
    }
}

/// Something that happened in the window system. Events say *what* changed; Core reads the
/// current state from `WindowSystem` when it reacts, so a missed or merged event is harmless.
public enum WindowSystemEvent: Hashable, Sendable {
    case windowCreated(WindowID)
    case windowDestroyed(WindowID)
    case windowFocused(WindowID)
    case windowMoved(WindowID)
    case windowResized(WindowID)
    case windowMinimized(WindowID)
    case windowDeminimized(WindowID)
    /// Something about this app's windows changed, without a usable window ID
    /// (e.g. a window was destroyed and can no longer be asked for its ID).
    case windowsChanged(ProcessID)
    case appLaunched(ProcessID)
    case appTerminated(ProcessID)
    case appActivated(ProcessID)
    /// The app was hidden, like with cmd-h.
    case appHidden(ProcessID)
    case screensChanged
    /// What an app made of a frame `WindowSystem.requestFrame` asked for.
    case frameSet(FrameAnswer)
}

/// What an app made of a frame write: the frame the window took, and, when it came back bigger
/// than its tile and was asked for less (`Reconciler.probe`), what it took then.
public struct FrameAnswer: Hashable, Sendable {
    public var window: WindowID
    /// The layout's frame for the window. The request may differ: on a window's size grid.
    public var target: Rect
    public var first: Rect?
    public var second: Rect?
    public var error: WindowSystemError?

    public init(
        window: WindowID, target: Rect, first: Rect? = nil, second: Rect? = nil,
        error: WindowSystemError? = nil
    ) {
        self.window = window
        self.target = target
        self.first = first
        self.second = second
        self.error = error
    }
}

public enum WindowSystemError: Error, Hashable, Sendable {
    /// The window no longer exists, for example because it was closed in the meantime.
    case windowNotFound(WindowID)
    /// The app refused or failed the operation (hung app, Accessibility error).
    case operationFailed(WindowID, reason: String)
}

/// Access to windows, focus and screens. Everything runs on the main actor, like the
/// Accessibility API it wraps.
@MainActor
public protocol WindowSystem: AnyObject {
    /// All windows of running apps on the current macOS Space, in a stable order.
    /// Apps that do not answer in time are left out and reported in `unresponsiveApps`.
    func windows() -> [WindowInfo]

    /// Apps that did not answer during the last `windows()` call. Their windows are missing
    /// from that list but still exist, so they must not be treated as closed.
    var unresponsiveApps: Set<ProcessID> { get }

    /// Windows that still exist but are on another macOS Space, so `windows()` leaves them out:
    /// one in native fullscreen, which has a Space of its own, or every other window while one in
    /// native fullscreen is shown. They must not be treated as closed.
    var windowsElsewhere: Set<WindowID> { get }

    /// The window that has keyboard focus, if any.
    func focusedWindowID() -> WindowID?

    /// The usable area of the main display: without the menu bar and the Dock.
    func visibleFrame() -> Rect

    /// The usable area of every display, the main display first.
    func visibleFrames() -> [Rect]

    /// The name of every display, such as `DELL U2720Q`, in the order of `visibleFrames()`.
    func displayNames() -> [String]

    /// Move and resize a window and wait for the app. Apps may refuse part of the request
    /// (minimum sizes, snapping), so this returns the frame the window actually has afterwards.
    /// Only for restoring windows, which must be done before VHSpaces quits: the layout uses
    /// `requestFrame`.
    @discardableResult
    func setFrame(_ frame: Rect, of window: WindowID) throws(WindowSystemError) -> Rect

    /// Ask for `frame` without waiting for the app; a newer request for the same window replaces
    /// one not made yet. With `probe`, a window that comes back bigger than `target` is asked for
    /// less (`Reconciler.probe`), which tells a size grid from a minimum size. The answer comes
    /// back as a `.frameSet` event.
    func requestFrame(_ frame: Rect, of window: WindowID, target: Rect, probe: Bool)

    /// Give a window keyboard focus and raise it, activating its app. Like the other actions
    /// below, this may not wait for the app: only a window it does not know throws.
    func focus(_ window: WindowID) throws(WindowSystemError)

    /// Put a window into the macOS fullscreen of its own Space, or take it out, like the green
    /// button.
    func setNativeFullscreen(_ window: WindowID, _ on: Bool) throws(WindowSystemError)

    /// Close a window like the user clicking its close button; the app may ask to save first.
    func close(_ window: WindowID) throws(WindowSystemError)

    /// Ask an app to quit, like choosing Quit in its menu; it may ask to save first.
    func quit(_ app: ProcessID)

    /// The apps hidden right now, like with cmd-h.
    func hiddenApps() -> Set<ProcessID>

    /// Show a hidden app again.
    func unhide(_ app: ProcessID)

    /// Where the mouse pointer is.
    func mouseLocation() -> Point

    /// Move the mouse pointer, without clicking.
    func moveMouse(to point: Point)

    /// Called on the main actor for every event. Set by the owner of the window system.
    var onEvent: (@MainActor (WindowSystemEvent) -> Void)? { get set }
}
