import AppKit
import VHSpacesCore

/// The menu bar item: the workspace of every display, left to right, the current one
/// highlighted; and a menu to enable or disable VHSpaces, restore windows, fix the Accessibility
/// permission and quit.
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    private unowned let controller: AppController
    private var item: NSStatusItem?
    private let menu = NSMenu()

    /// Privacy & Security → Accessibility in System Settings.
    static let accessibilitySettings = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")

    init(controller: AppController) {
        self.controller = controller
    }

    func install() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.toolTip = "VHSpaces"
        menu.delegate = self
        // Items are enabled or disabled here, not by AppKit's validation, which would turn
        // every item with an action back on (Restore All Windows without the permission).
        menu.autoenablesItems = false
        item.menu = menu
        self.item = item
        update()
    }

    /// Refresh the menu bar title; the menu itself is rebuilt each time it opens.
    func update() {
        guard let button = item?.button else { return }
        if !controller.isTrusted {
            button.title = ""
            button.image = NSImage(
                systemSymbolName: "exclamationmark.triangle",
                accessibilityDescription: "VHSpaces needs permission")
        } else {
            button.image = nil
            button.attributedTitle = Self.title(controller.displayStatus, mode: controller.mode)
            button.appearsDisabled = !controller.isEnabled
        }
    }

    /// The workspaces of the displays, left to right, separated by a bar: the current one bold,
    /// the others dimmed. With one display, just its workspace. A binding mode other than `main`
    /// follows in brackets, as its keys work instead of the usual ones.
    ///
    /// In the menu bar's own font, like the clock next to it. Each name gets the room of its
    /// widest letter, `W`, centred in it: switching from `I` to `W` moves nothing beside it.
    static func title(_ status: [DisplayStatus], mode: String = "main") -> NSAttributedString {
        let size = NSFont.menuBarFont(ofSize: 0).pointSize
        let bold = NSFont.systemFont(ofSize: size, weight: .bold)
        let title = NSMutableAttributedString()
        for (index, display) in status.enumerated() {
            if index > 0 {
                title.append(
                    NSAttributedString(
                        string: " \u{2502} ",
                        attributes: [
                            .font: NSFont.systemFont(ofSize: size),
                            .foregroundColor: NSColor.tertiaryLabelColor,
                        ]))
            }
            let current = display.isCurrent || status.count == 1
            let name = String(display.workspace.prefix(3))
            title.append(
                slot(
                    name, font: current ? bold : NSFont.systemFont(ofSize: size),
                    color: current ? NSColor.labelColor : NSColor.tertiaryLabelColor, room: bold))
        }
        if mode != "main" {
            title.append(NSAttributedString(string: "  [\(mode)]", attributes: [.font: bold]))
        }
        return title
    }

    /// `name` centred in the width that as many `W`s take in `room`, by kerning half the spare
    /// width before and after it.
    private static func slot(_ name: String, font: NSFont, color: NSColor, room: NSFont) -> NSAttributedString
    {
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let width = (name as NSString).size(withAttributes: attributes).width
        let widest = (String(repeating: "W", count: name.count) as NSString).size(withAttributes: [
            .font: room
        ]).width
        let spare = max(0, widest - width) / 2
        let slot = NSMutableAttributedString(string: "\u{200B}" + name, attributes: attributes)
        // Kerning widens the space after a character: after the zero-width space it pads the
        // front, after the last letter the back.
        slot.addAttribute(.kern, value: spare, range: NSRange(location: 0, length: 1))
        slot.addAttribute(.kern, value: spare, range: NSRange(location: slot.length - 1, length: 1))
        return slot
    }

    /// The name macOS gives the display with this visible frame (Accessibility coordinates).
    static func name(of frame: Rect) -> String {
        NSScreen.screens.first { ScreenGeometry.axRect(fromAppKit: $0.visibleFrame).isClose(to: frame) }?
            .localizedName ?? "Display"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if !controller.isTrusted {
            menu.addItem(disabled("VHSpaces needs the Accessibility permission"))
            menu.addItem(disabled("to move and resize windows."))
            menu.addItem(action("Open Accessibility Settings…", #selector(openSettings)))
            menu.addItem(.separator())
        } else {
            menu.addItem(.sectionHeader(title: "Workspaces"))
            let several = controller.displayStatus.count > 1
            for entry in controller.workspaceList {
                menu.addItem(
                    workspaceItem(entry, displayName: several ? entry.display.map(Self.name(of:)) : nil))
            }
            menu.addItem(.separator())
        }
        let enabled = action("Enabled", #selector(toggleEnabled))
        enabled.state = controller.isEnabled ? .on : .off
        menu.addItem(enabled)
        let restore = action("Restore All Windows", #selector(restoreWindows))
        restore.isEnabled = controller.isTrusted
        menu.addItem(restore)
        if !controller.allowlist.isEmpty {
            menu.addItem(disabled("Only managing: \(controller.allowlist.joined(separator: ", "))"))
        }
        let taken = controller.keybindings.failed
        if !taken.isEmpty {
            menu.addItem(disabled("Keys taken by other apps: \(taken.joined(separator: ", "))"))
        }
        menu.addItem(.separator())
        if LoginItem.needsApproval {
            menu.addItem(action("Launch at Login: Allow in System Settings…", #selector(openLoginItems)))
        } else {
            let login = action("Launch at Login", #selector(toggleLaunchAtLogin))
            login.state = LoginItem.isEnabled ? .on : .off
            menu.addItem(login)
        }
        menu.addItem(action("Reload Config", #selector(reloadConfig)))
        if let error = controller.config.error {
            menu.addItem(disabled("Config error, using the previous settings:"))
            // The part before the first `;` says what is wrong and where; the suggestion that
            // follows can be long and is in `vhspaces reload-config` and `debug-state`.
            let short = String(error.split(separator: "; ").first ?? Substring(error))
            menu.addItem(disabled(short.count > 60 ? String(short.prefix(59)) + "…" : short))
        }
        let ignored = controller.config.ignored
        if !ignored.isEmpty {
            // Read from the file but not supported yet: each line says where and what.
            let item = NSMenuItem(
                title: "Config: \(ignored.count) not supported yet, ignored", action: nil, keyEquivalent: "")
            let list = NSMenu()
            list.autoenablesItems = false
            for line in ignored {
                list.addItem(disabled(line.count > 80 ? String(line.prefix(79)) + "…" : line))
            }
            item.submenu = list
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(disabled(VHSpacesInfo.versionLine))
        menu.addItem(action("Quit VHSpaces", #selector(quit), key: "q"))
    }

    // MARK: - Actions

    @objc private func showWorkspace(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        controller.showWorkspace(name)
    }

    @objc private func toggleEnabled() {
        controller.setEnabled(!controller.isEnabled)
    }

    @objc private func toggleLaunchAtLogin() {
        LoginItem.set(!LoginItem.isEnabled)
    }

    @objc private func openLoginItems() {
        LoginItem.openSettings()
    }

    @objc private func reloadConfig() {
        _ = controller.reloadConfig()
    }

    @objc private func restoreWindows() {
        _ = controller.restoreWindows()
    }

    @objc private func openSettings() {
        if let url = Self.accessibilitySettings {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func quit() {
        NSApplication.shared.terminate(nil)
    }

    // MARK: - Items

    /// `S – Slack`, monospaced so the names line up: checked when current, bold when another
    /// display shows it. Clicking it shows the workspace; greyed out while VHSpaces is off.
    private func workspaceItem(_ entry: WorkspaceEntry, displayName: String?) -> NSMenuItem {
        let item = action(entry.label(displayName: displayName), #selector(showWorkspace(_:)))
        item.representedObject = entry.name
        item.state = entry.isCurrent ? .on : .off
        // Off (Enabled unchecked), `workspace` does nothing.
        item.isEnabled = controller.isActive
        let size = NSFont.menuFont(ofSize: 0).pointSize
        let weight: NSFont.Weight = entry.display != nil && !entry.isCurrent ? .bold : .regular
        item.attributedTitle = NSAttributedString(
            string: item.title, attributes: [.font: NSFont.monospacedSystemFont(ofSize: size, weight: weight)]
        )
        return item
    }

    private func action(_ title: String, _ selector: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        item.target = self
        return item
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }
}
