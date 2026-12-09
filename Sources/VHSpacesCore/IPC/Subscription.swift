// `vhspaces subscribe <event>...`: the connection stays open and the app writes one JSON line per
// event, so a status bar follows VHSpaces without starting a program for every change. The first
// line, the answer to the request, carries the current state as events, so the bar starts right.
//
//   → {"command":"subscribe","args":["all"]}
//   ← {"ok":true,"result":[{"event":"workspace-changed","workspace":"1",...},...]}
//   ← {"event":"focus-changed","window-id":42,"app-name":"Safari","workspace":"1"}

/// What a subscriber can follow.
public enum SubscriptionEvent: String, CaseIterable, Hashable, Sendable {
    case workspaceChanged = "workspace-changed"
    case focusChanged = "focus-changed"
    case modeChanged = "mode-changed"

    /// The events `words` name; `all` names every one.
    static func parse(_ words: [String]) -> Set<SubscriptionEvent>? {
        var events: Set<SubscriptionEvent> = []
        for word in words {
            if word == "all" {
                events.formUnion(allCases)
            } else if let event = SubscriptionEvent(rawValue: word) {
                events.insert(event)
            } else {
                return nil
            }
        }
        return events
    }
}

extension ArgumentSpec {
    static let event = ArgumentSpec(
        name: "event", values: SubscriptionEvent.allCases.map(\.rawValue) + ["all"], isVariadic: true)
}

extension CommandHandler {
    /// The events that describe how things are now: the current workspace, the focused window,
    /// the binding mode.
    func currentState(_ events: Set<SubscriptionEvent>) -> [JSONValue] {
        SubscriptionEvent.allCases.filter(events.contains).compactMap { event in
            switch event {
            case .workspaceChanged: workspaceEvent(from: nil, to: reconciler.workspace.name)
            case .focusChanged: focusEvent(reconciler.system.focusedWindowID())
            case .modeChanged: control.map { modeEvent($0.mode) }
            }
        }
    }

    func workspaceEvent(from: String?, to: String) -> JSONValue {
        .object([
            "event": .string(SubscriptionEvent.workspaceChanged.rawValue),
            "workspace": .string(to),
            "previous-workspace": from.map(JSONValue.string) ?? .null,
        ])
    }

    /// The focused window, as last listed; nil fields when no window has focus.
    func focusEvent(_ window: WindowID?) -> JSONValue {
        let info = window.flatMap(reconciler.lastSeenWindow)
        return .object([
            "event": .string(SubscriptionEvent.focusChanged.rawValue),
            "window-id": window.map { .number(Double($0.rawValue)) } ?? .null,
            "app-name": info.map { .string($0.app.name) } ?? .null,
            "app-bundle-id": info?.app.bundleID.map(JSONValue.string) ?? .null,
            "window-title": info.map { .string($0.title) } ?? .null,
            "workspace": .string(reconciler.workspace.name),
        ])
    }

    func modeEvent(_ mode: String) -> JSONValue {
        .object(["event": .string(SubscriptionEvent.modeChanged.rawValue), "mode": .string(mode)])
    }
}
