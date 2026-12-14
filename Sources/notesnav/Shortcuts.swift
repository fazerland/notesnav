import AppKit

/// The keymap as readable rows, in keymap order. Built from `keymap`, so the overview can't drift from the real keys.
func shortcutRows() -> [(keys: String, context: String, action: String)] {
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
    func contextName(_ c: KeyContext) -> String {
        switch c {
        case .typing: "In a note"
        case .searching: "In the search field"
        case .navigating: "Sidebar or list"
        case .navigatingIn(.sidebar): "Sidebar"
        case .navigatingIn(.list): "Note list"
        case .navigatingIn(.editor): "Editor"
        }
    }
    func actionName(_ a: Action) -> String {
        switch a {
        case .focus(.sidebar): "Focus the sidebar"
        case .focus(.list): "Focus the note list"
        case .focus(.editor): "Back into the note"
        case .next: "Next item"
        case .previous: "Previous item"
        case .first: "First item"
        case .last: "Last item"
        case .newNote: "New note"
        case .search: "Search notes"
        case .firstSearchResult: "Go to the first result"
        case .showHints: "Letter hints on visible folders and notes"
        }
    }
    // Cmd-K is handled before the keymap (Cmd keys never reach it), so it is listed here.
    return keymap.map { (keyList($0.keys), contextName($0.when), actionName($0.action)) }
        + [("Cmd-" + folderSwitcherKey.char.uppercased(), "Main window", "Folder switcher: jump to any folder")]
}

/// A small window listing every shortcut.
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

    /// Builds the window: a Key / Where / Does grid and a short note.
    private func makeWindow() -> NSWindow {
        func label(_ s: String, mono: Bool = false, bold: Bool = false, secondary: Bool = false) -> NSTextField {
            let f = NSTextField(labelWithString: s)
            f.font = mono ? .monospacedSystemFont(ofSize: 13, weight: .semibold)
                          : (bold ? .boldSystemFont(ofSize: 13) : .systemFont(ofSize: 13))
            if secondary { f.textColor = .secondaryLabelColor }
            return f
        }
        let header = [label("Key", bold: true), label("Where", bold: true), label("Does", bold: true)]
        let rows = shortcutRows().map { [label($0.keys, mono: true), label($0.context, secondary: true), label($0.action)] }
        let grid = NSGridView(views: [header] + rows)
        grid.rowSpacing = 6
        grid.columnSpacing = 20

        let note = NSTextField(wrappingLabelWithString:
            "Keys with Cmd held always go to Notes. In the sidebar and list, other letter keys do nothing. "
            + "While hints are shown, type a label to pick, Delete to undo a letter, Esc to cancel.")
        note.font = .systemFont(ofSize: 12)
        note.textColor = .secondaryLabelColor
        note.preferredMaxLayoutWidth = 520

        let stack = NSStackView(views: [grid, note])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)

        let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "NotesNav Keyboard Shortcuts"
        w.isReleasedWhenClosed = false
        w.contentView = stack
        w.setContentSize(stack.fittingSize)
        return w
    }
}
