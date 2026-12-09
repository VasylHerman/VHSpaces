import ApplicationServices
import Foundation

/// Accessibility attribute, action and role names.
///
/// Spelled out as strings: Swift 6 rejects the C globals (`kAXWindowsAttribute`, ...) as shared
/// mutable state. The values are the documented constants from `AXAttributeConstants.h`,
/// `AXActionConstants.h` and `AXRoleConstants.h`.
enum AX {
    enum Attribute {
        static let windows = "AXWindows"
        static let focusedWindow = "AXFocusedWindow"
        static let role = "AXRole"
        static let subrole = "AXSubrole"
        static let title = "AXTitle"
        static let position = "AXPosition"
        static let size = "AXSize"
        static let minimized = "AXMinimized"
        static let fullScreen = "AXFullScreen"
        static let main = "AXMain"
        static let enhancedUserInterface = "AXEnhancedUserInterface"
        static let closeButton = "AXCloseButton"
        static let minimizeButton = "AXMinimizeButton"
        static let zoomButton = "AXZoomButton"
    }

    enum Action {
        static let raise = "AXRaise"
        static let press = "AXPress"
    }

    enum Role {
        static let window = "AXWindow"
    }

    /// How long one Accessibility call may wait for an app. A hung app then costs at most this
    /// much per call instead of freezing VHSpaces (the system default is about 6 seconds).
    static let messagingTimeout: Float = 0.25
}

/// Private but long-stable API that returns the window server ID of an AX window element.
/// There is no public way to match AX windows with `CGWindowID`s.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>)
    -> AXError

/// The window server's number of a window element, from any thread: an app worker reads it for
/// each notification.
nonisolated func windowNumber(of element: AXUIElement) -> CGWindowID? {
    var id = CGWindowID(0)
    return _AXUIElementGetWindow(element, &id) == .success && id != 0 ? id : nil
}

/// Private but long-stable API that makes an element from a remote token: the app's pid, a
/// marker and the element's number in the app. The only way to reach a window on another Space
/// (native fullscreen), which `AXWindows` leaves out.
@_silgen_name("_AXUIElementCreateWithRemoteToken")
private func _AXUIElementCreateWithRemoteToken(_ token: CFData) -> Unmanaged<AXUIElement>?

/// The element numbered `number` in the app `pid`, if there is one.
nonisolated func remoteElement(pid: pid_t, number: UInt64) -> AXUIElement? {
    var token = Data(count: 20)
    token.withUnsafeMutableBytes { raw in
        raw.storeBytes(of: pid, toByteOffset: 0, as: Int32.self)
        raw.storeBytes(of: Int32(0), toByteOffset: 4, as: Int32.self)
        raw.storeBytes(of: Int32(0x636f_636f), toByteOffset: 8, as: Int32.self)
        raw.storeBytes(of: number, toByteOffset: 12, as: UInt64.self)
    }
    return _AXUIElementCreateWithRemoteToken(token as CFData)?.takeRetainedValue()
}

/// Thin typed helpers over the C Accessibility API. Each call waits for the app: make them on
/// the app's `AppWorker` thread, not on the main thread.
extension AXUIElement {
    static func application(_ pid: pid_t) -> AXUIElement {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, AX.messagingTimeout)
        return element
    }

    func attribute(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success else {
            return nil
        }
        return value
    }

    /// Elements of an array attribute, plus the error, to tell "none" from "app did not answer"
    /// (`.cannotComplete` is the messaging timeout).
    func elementsWithError(_ name: String) -> ([AXUIElement], AXError) {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(self, name as CFString, &value)
        guard error == .success, let value, CFGetTypeID(value) == CFArrayGetTypeID() else {
            return ([], error)
        }
        return ((value as? [AnyObject])?.compactMap(Self.cast) ?? [], error)
    }

    func string(_ name: String) -> String? {
        attribute(name) as? String
    }

    func bool(_ name: String) -> Bool? {
        attribute(name) as? Bool
    }

    func elements(_ name: String) -> [AXUIElement] {
        guard let value = attribute(name), CFGetTypeID(value) == CFArrayGetTypeID() else { return [] }
        return (value as? [AnyObject])?.compactMap(Self.cast) ?? []
    }

    func element(_ name: String) -> AXUIElement? {
        attribute(name).flatMap(Self.cast)
    }

    var point: CGPoint? {
        var point = CGPoint.zero
        guard let value = attribute(AX.Attribute.position).flatMap(Self.axValue),
            AXValueGetValue(value, .cgPoint, &point)
        else { return nil }
        return point
    }

    var size: CGSize? {
        var size = CGSize.zero
        guard let value = attribute(AX.Attribute.size).flatMap(Self.axValue),
            AXValueGetValue(value, .cgSize, &size)
        else { return nil }
        return size
    }

    /// Several attributes in one round trip to the app instead of one each: listing windows
    /// asks every app about every window, and each round trip waits for the app.
    func attributes(_ names: [String]) -> AXAttributes {
        var result: CFArray?
        guard
            AXUIElementCopyMultipleAttributeValues(
                self, names as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &result) == .success,
            let values = result as? [AnyObject], values.count == names.count
        else { return AXAttributes(values: [:]) }
        // An attribute the element lacks comes back as an AXValue holding its error.
        let found = zip(names, values).filter { _, value in
            guard let value = Self.axValue(value) else { return true }
            return AXValueGetType(value) != .axError
        }
        return AXAttributes(values: Dictionary(found, uniquingKeysWith: { first, _ in first }))
    }

    // CF types cannot be checked with `as?`; compare the CF type ID, then reinterpret.
    private static func cast(_ value: AnyObject) -> AXUIElement? {
        CFGetTypeID(value) == AXUIElementGetTypeID() ? unsafeDowncast(value, to: AXUIElement.self) : nil
    }

    static func axValue(_ value: AnyObject) -> AXValue? {
        CFGetTypeID(value) == AXValueGetTypeID() ? unsafeDowncast(value, to: AXValue.self) : nil
    }

    /// Whether the app lets the attribute be changed at all.
    func isSettable(_ name: String) -> Bool {
        var settable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(self, name as CFString, &settable) == .success
            && settable.boolValue
    }

    func set(_ name: String, _ value: CFTypeRef) -> AXError {
        AXUIElementSetAttributeValue(self, name as CFString, value)
    }

    func setPoint(_ point: CGPoint) -> AXError {
        var point = point
        guard let value = AXValueCreate(.cgPoint, &point) else { return .failure }
        return set(AX.Attribute.position, value)
    }

    func setSize(_ size: CGSize) -> AXError {
        var size = size
        guard let value = AXValueCreate(.cgSize, &size) else { return .failure }
        return set(AX.Attribute.size, value)
    }

    func perform(_ action: String) -> AXError {
        AXUIElementPerformAction(self, action as CFString)
    }

    var windowID: CGWindowID? { windowNumber(of: self) }
}

/// Attribute values read together with `AXUIElement.attributes(_:)`.
struct AXAttributes {
    let values: [String: AnyObject]

    func string(_ name: String) -> String? { values[name] as? String }

    func bool(_ name: String) -> Bool? { values[name] as? Bool }

    /// Whether the attribute has a value: an element such as a title bar button exists.
    func has(_ name: String) -> Bool { values[name] != nil }

    func point(_ name: String) -> CGPoint? {
        var point = CGPoint.zero
        guard let value = values[name].flatMap(AXUIElement.axValue), AXValueGetValue(value, .cgPoint, &point)
        else { return nil }
        return point
    }

    func size(_ name: String) -> CGSize? {
        var size = CGSize.zero
        guard let value = values[name].flatMap(AXUIElement.axValue), AXValueGetValue(value, .cgSize, &size)
        else { return nil }
        return size
    }
}
