import AppKit

/// One app's keymap as readable rows, in keymap order. Built from the profile, so the overview can't drift
/// from the real keys. Cmd-K (and Cmd-Return in Reminders) are handled before the keymap, so they are added here.
func shortcutRows(_ p: AppProfile) -> [(keys: String, context: String, action: String)] {
    func keyName(_ k: String) -> String {
        switch k {
        case esc: "Esc"
        case "\r": "Return"
        case "\u{3}": "Enter"
        default: k
        }
    }
    // Sets have no order; show letters first, then named keys.
    func keyList(_ keys: Set<String>) -> String {
        keys.sorted { (isPrintable($0) ? 0 : 1, $0) < (isPrintable($1) ? 0 : 1, $1) }.map(keyName).joined(separator: "  ")
    }
    let item = p.itemNoun, container = p.containerNoun
    func contextName(_ c: KeyContext) -> String {
        switch c {
        case .typing: "In a \(item)"
        case .searching: "In the search field"
        case .navigating: "Sidebar or list"
        case .navigatingIn(.sidebar): "Sidebar"
        case .navigatingIn(.list): "\(item.capitalized) list"
        case .navigatingIn(.editor): "Editor"
        }
    }
    func actionName(_ a: Action) -> String {
        switch a {
        case .focus(.sidebar): "Focus the sidebar"
        case .focus(.list): "Focus the \(item) list"
        case .focus(.editor): "Back into the \(item)"
        case .next: "Next item"
        case .previous: "Previous item"
        case .first: "First item"
        case .last: "Last item"
        case .sidebarNext: "Next \(container), then its \(item)s"
        case .sidebarPrevious: "Previous \(container), then its \(item)s"
        case .sidebarFirst: "First \(container), then its \(item)s"
        case .sidebarLast: "Last \(container), then its \(item)s"
        case .newItem: "New \(item)"
        case .search: "Search \(item)s"
        case .firstSearchResult: "Go to the first result"
        case .showHints: "Letter hints on visible \(container)s and \(item)s"
        case .editItem: "Edit the selected \(item)"
        case .toggleCompleted: "Mark done / not done"
        case .toggleFlag: "Flag / unflag"
        }
    }
    var rows = p.keymap.map { (keyList($0.keys), contextName($0.when), actionName($0.action)) }
    rows.append(("Cmd-" + folderSwitcherKey.char.uppercased(), "Main window", "\(container.capitalized) switcher: jump to any \(container)"))
    if let a = p.secondHintKeyAction {
        rows.append(("ff", "\(item.capitalized) list", actionName(a)))
    }
    if p.cmdReturnTogglesCompleted {
        rows.append(("Cmd-Return", "\(item.capitalized) list, or editing", "Mark done / not done"))
    }
    return rows
}

/// A small window listing every shortcut, one section per app.
final class ShortcutsWindow {
    /// Built on first use and reused.
    private var window: NSWindow?

    /// Shows the window in front of other apps.
    func show() {
        if window == nil { window = makeWindow() }
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
    }

    /// Builds the window: per app, a title and a Key / Where / Does grid; then a short note.
    private func makeWindow() -> NSWindow {
        func label(_ s: String, mono: Bool = false, bold: Bool = false, secondary: Bool = false, size: CGFloat = 13) -> NSTextField {
            let f = NSTextField(labelWithString: s)
            f.font = mono ? .monospacedSystemFont(ofSize: size, weight: .semibold)
                          : (bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size))
            if secondary { f.textColor = .secondaryLabelColor }
            return f
        }
        var views: [NSView] = []
        for p in profiles {
            let header = [label("Key", bold: true), label("Where", bold: true), label("Does", bold: true)]
            let rows = shortcutRows(p).map { [label($0.keys, mono: true), label($0.context, secondary: true), label($0.action)] }
            let grid = NSGridView(views: [header] + rows)
            grid.rowSpacing = 6
            grid.columnSpacing = 20
            views += [label(p.name, bold: true, size: 15), grid]
        }

        let note = NSTextField(wrappingLabelWithString:
            "Other keys with Cmd held always go to the app. In the sidebar and list, other letter keys do nothing. "
            + "While hints are shown, type a label to pick, Delete to undo a letter, Esc to cancel. "
            + "Switch NotesNav on or off per app in the menu-bar icon.")
        note.font = .systemFont(ofSize: 12)
        note.textColor = .secondaryLabelColor
        note.preferredMaxLayoutWidth = 560

        let stack = NSStackView(views: views + [note])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)
        // More room between one app's grid and the next app's title.
        for grid in views.enumerated().filter({ $0.offset % 2 == 1 }).map(\.element).dropLast() {
            stack.setCustomSpacing(28, after: grid)
        }

        let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "NotesNav Keyboard Shortcuts"
        w.isReleasedWhenClosed = false
        w.contentView = stack
        w.setContentSize(stack.fittingSize)
        return w
    }
}
