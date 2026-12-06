import Carbon
import OSLog
import VHSpacesCore

/// A global hotkey through Carbon's `RegisterEventHotKey`, which needs no permission and works
/// whatever app is in front.
@MainActor
final class HotKey {
    private static var actions: [UInt32: @MainActor () -> Void] = [:]
    private static var handlerInstalled = false
    private static var nextID: UInt32 = 1
    /// `VHSp`: marks our hotkeys among the app's Carbon events.
    private static let signature: OSType = 0x5648_5370
    private static let logger = Logger(subsystem: VHSpacesInfo.bundleIdentifier, category: "hotkey")

    private var ref: EventHotKeyRef?
    private let id: UInt32

    /// `keyCode` is a virtual key code (`kVK_…`), `modifiers` Carbon flags (`cmdKey | …`).
    /// Nil if the combination is taken by another app.
    init?(keyCode: Int, modifiers: Int, name: String, action: @escaping @MainActor () -> Void) {
        Self.installHandler()
        id = Self.nextID
        Self.nextID += 1
        var hotKeyRef: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(keyCode), UInt32(modifiers), EventHotKeyID(signature: Self.signature, id: id),
            GetApplicationEventTarget(), 0, &hotKeyRef)
        guard status == noErr, let hotKeyRef else {
            Self.logger.error("could not register \(name, privacy: .public): OSStatus \(status)")
            return nil
        }
        ref = hotKeyRef
        Self.actions[id] = action
        Self.logger.notice("registered \(name, privacy: .public)")
    }

    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        Self.actions[id] = nil
    }

    private static func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        // The handler runs on the main thread (the app's event loop) but is a C callback, so it
        // is not isolated: hop with assumeIsolated.
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ in
                var hotKey = EventHotKeyID()
                let status = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout<EventHotKeyID>.size, nil, &hotKey)
                guard status == noErr, hotKey.signature == HotKey.signature else {
                    return OSStatus(eventNotHandledErr)
                }
                MainActor.assumeIsolated { HotKey.actions[hotKey.id]?() }
                return noErr
            }, 1, &spec, nil, nil)
    }
}
