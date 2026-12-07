// A line of the workspace list in the menu bar menu.

public struct WorkspaceEntry: Hashable, Sendable {
    public var name: String
    /// The apps with windows there, tiled or floating: sorted, each once.
    public var apps: [String]
    public var isCurrent: Bool
    /// The display showing it, nil when it is hidden.
    public var display: Rect?

    public init(name: String, apps: [String], isCurrent: Bool, display: Rect?) {
        self.name = name
        self.apps = apps
        self.isCurrent = isCurrent
        self.display = display
    }

    /// The most characters of app names a line shows.
    public static let maxDetail = 25

    /// `S – Slack, Telegram`, the apps cut with `…` when long. An empty workspace on a display
    /// shows `displayName` instead (pass nil with one display); a hidden empty one, just its name.
    public func label(displayName: String?) -> String {
        let detail = apps.isEmpty ? (display == nil ? nil : displayName) : apps.joined(separator: ", ")
        guard let detail, !detail.isEmpty else { return name }
        let shown = detail.count > Self.maxDetail ? String(detail.prefix(Self.maxDetail - 1)) + "…" : detail
        return "\(name) – \(shown)"
    }
}
