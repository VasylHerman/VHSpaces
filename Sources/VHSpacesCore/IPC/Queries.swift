// Answers to `list-windows` with filters, `list-workspaces` and `list-monitors`.

extension CommandHandler {
    func query(_ command: Command) -> IPCResponse? {
        switch command {
        case .queryWindows(let scope, let output):
            guard !reconciler.isPaused else { return .failure(Self.notManaging) }
            return respond(windowRows(scope), output, format: QueryField.windowFormat)
        case .listWorkspaces(let query):
            return respond(workspaceRows(query), query.output, format: QueryField.workspaceFormat)
        case .listMonitors(let focused, let output):
            return respond(monitorRows(focused: focused), output, format: QueryField.monitorFormat)
        default:
            return nil
        }
    }

    private typealias Row = [String: JSONValue]

    private func respond(_ rows: [Row], _ output: QueryOutput, format: String) -> IPCResponse {
        if output.json { return .success(.array(rows.map { .object($0) })) }
        let lines = rows.map { row in
            QueryOutput.render(output.format ?? format, row.mapValues(\.text))
        }
        return .success(lines.isEmpty ? .null : .string(lines.joined(separator: "\n")))
    }

    private func monitorFields(_ index: Int) -> Row {
        let numbers = reconciler.displayNumbers
        let names = reconciler.displayNames
        return [
            "monitor-id": .number(Double(numbers.indices.contains(index) ? numbers[index] : index + 1)),
            "monitor-name": .string(names.indices.contains(index) ? names[index] : ""),
        ]
    }

    /// The display with focus: the one showing the current workspace.
    private var focusedDisplay: Int {
        reconciler.displays.firstIndex { $0.workspace == reconciler.workspace.name } ?? 0
    }

    private func windowRows(_ scope: WindowScope) -> [Row] {
        let entries = reconciler.workspaceList
        let names: [String] =
            switch scope {
            case .all, .focused: entries.map(\.name)
            case .workspace("focused"): [reconciler.workspace.name]
            case .workspace("visible"): reconciler.displays.map(\.workspace)
            case .workspace(let name): [name]
            }
        let infos = Dictionary(
            reconciler.system.windows().map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let focused = reconciler.system.focusedWindowID()
        var rows: [Row] = []
        for name in names {
            guard let space = reconciler.workspace(named: name) else { continue }
            for id in space.windowIDs + space.floating {
                guard let window = infos[id], scope != .focused || id == focused else { continue }
                var row = monitorFields(reconciler.homeDisplay(of: name))
                row["window-id"] = .number(Double(id.rawValue))
                row["window-title"] = .string(window.title)
                row["app-name"] = .string(window.app.name)
                row["app-bundle-id"] = .string(window.app.bundleID ?? "")
                row["app-pid"] = .number(Double(window.app.pid))
                row["workspace"] = .string(name)
                rows.append(row)
            }
        }
        return rows
    }

    private func workspaceRows(_ query: WorkspaceQuery) -> [Row] {
        let monitor: Int? =
            switch query.monitor {
            case .all: nil
            case .focused: focusedDisplay
            case .number(let number): reconciler.displayNumbers.firstIndex(of: number) ?? -1
            }
        return reconciler.workspaceList.compactMap { entry in
            let isFocused = entry.isCurrent
            let isVisible = entry.display != nil
            let home = reconciler.homeDisplay(of: entry.name)
            let empty = reconciler.workspace(named: entry.name)?.hasNoWindows ?? true
            guard !query.focused || isFocused, monitor == nil || monitor == home,
                query.empty.map({ $0 == empty }) ?? true, query.visible.map({ $0 == isVisible }) ?? true
            else { return nil }
            var row = monitorFields(home)
            row["workspace"] = .string(entry.name)
            row["workspace-is-focused"] = .bool(isFocused)
            row["workspace-is-visible"] = .bool(isVisible)
            return row
        }
    }

    private func monitorRows(focused: Bool) -> [Row] {
        let numbers = reconciler.displayNumbers
        let indices =
            focused ? [focusedDisplay] : reconciler.displays.indices.sorted { numbers[$0] < numbers[$1] }
        return indices.filter { reconciler.displays.indices.contains($0) }.map { index in
            var row = monitorFields(index)
            row["monitor-is-main"] = .bool(index == 0)
            row["workspace"] = .string(reconciler.displays[index].workspace)
            return row
        }
    }
}

extension JSONValue {
    /// The value as `--format` prints it.
    var text: String {
        switch self {
        case .null: ""
        case .bool(let value): value ? "true" : "false"
        case .number(let value):
            value == value.rounded() && abs(value) < 1e15 ? String(Int(value)) : String(value)
        case .string(let value): value
        case .array, .object: ""
        }
    }
}
