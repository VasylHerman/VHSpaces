import AppKit
import Darwin

/// Whether this launch is the login item starting VHSpaces when the user logs in.
@MainActor
enum LoginLaunch {
    /// Set once the launch finished; read by `after-login-command`.
    private(set) static var isLoginLaunch = false

    /// How soon after the user logged in a launch still counts as at login, for launches whose
    /// Apple Event does not say.
    static let window: TimeInterval = 120

    /// Call before `NSApplication.run()`: reads the launch event when launching finishes.
    static func watch(then done: @escaping @MainActor () -> Void) {
        // Posted once per launch, so the observer is never removed.
        _ = NotificationCenter.default.addObserver(
            forName: NSApplication.didFinishLaunchingNotification, object: nil, queue: nil
        ) { _ in
            MainActor.assumeIsolated {
                isLoginLaunch = launchEventSaysLogin() || loggedInRecently()
                done()
            }
        }
    }

    /// The open-application event carries `keyAEPropData = keyAELaunchedAsLogInItem` when a
    /// login item launches the app ('prdt' and 'lgit', spelled out: the C constants are not
    /// usable from Swift 6).
    private static func launchEventSaysLogin() -> Bool {
        let propData: AEKeyword = 0x7072_6474  // 'prdt'
        let loginItem: OSType = 0x6C67_6974  // 'lgit'
        let event = NSAppleEventManager.shared().currentAppleEvent
        return event?.paramDescriptor(forKeyword: propData)?.enumCodeValue == loginItem
    }

    /// The console session of this user started less than `window` ago.
    private static func loggedInRecently() -> Bool {
        let user = NSUserName()
        var loginTime: TimeInterval?
        setutxent()
        defer { endutxent() }
        while let entry = getutxent() {
            let record = entry.pointee
            guard record.ut_type == USER_PROCESS else { continue }
            let name = withUnsafeBytes(of: record.ut_user) {
                String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
            }
            let line = withUnsafeBytes(of: record.ut_line) {
                String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
            }
            guard name == user, line == "console" else { continue }
            loginTime = TimeInterval(record.ut_tv.tv_sec)
        }
        guard let loginTime else { return false }
        return Date().timeIntervalSince1970 - loginTime < window
    }
}
