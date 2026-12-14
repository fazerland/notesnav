import ApplicationServices
import Foundation

/// Runs actions on the main queue after the event tap has returned, so slow
/// Accessibility calls never hold up the tap.
enum Actions {
    /// AXIdentifier of the note the user last left via NotesNav ("Note[id=…]"). Memory only, never logged.
    private static var lastLeftNoteID: String?

    /// Runs one keymap action against Notes. Call on the main queue, after the event tap has returned.
    static func perform(_ action: Action, app: AXUIElement) {
        switch action {
        case .focus(let pane): focus(pane, app: app, retries: 5)
        // Notes does its own selection, scrolling and note loading for these. See docs/ax-notes.md.
        case .next: Synth.key(KeyCode.down)
        case .previous: Synth.key(KeyCode.up)
        case .first: Synth.key(KeyCode.up, flags: .maskAlternate)
        case .last: Synth.key(KeyCode.down, flags: .maskAlternate)
        // Pressing the menu item instead of synthesizing the shortcut works on any keyboard layout.
        case .newNote: pressMenuItem(app: app, char: "N", modifiers: 0)        // File > New Note, Cmd-N
        case .search: pressMenuItem(app: app, char: "F", modifiers: 2)         // Edit > Find > Search, Opt-Cmd-F
        case .firstSearchResult:
            focus(.list, app: app, retries: 0)
            // Opt-Up lets Notes skip section headers; the delay lets the focus change land first.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { Synth.key(KeyCode.up, flags: .maskAlternate) }
        case .showHints: break  // stateful, so AppDelegate runs it
        }
    }

    /// Moves keyboard focus to a pane by setting AXFocused, then checks that it moved.
    /// Shows a hidden sidebar first (retrying while it appears), places the caret when entering the editor,
    /// selects the first note when the list has no selection, and falls back to a click when AXFocused is ignored.
    static func focus(_ pane: Pane, app: AXUIElement, retries: Int) {
        guard let panes = Panes.locate(app: app) else { Log.v("focus \(pane): main window not found"); return }
        guard let el = panes.elements[pane] else {
            if pane == .sidebar {
                // Hidden sidebar is absent from the tree. Show it, then retry once it appears.
                if retries == 5 { pressMenuItem(app: app, char: "S", modifiers: 4) }  // View > Show Sidebar, Ctrl-Cmd-S
                if retries > 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { focus(pane, app: app, retries: retries - 1) }
                } else { Log.v("focus sidebar: sidebar did not appear") }
            }
            // No editor pane in gallery view: send Return so Notes opens the selected note its own way.
            // Only from the gallery itself: Return in the sidebar would start renaming the folder.
            if pane == .editor, let gallery = panes.elements[.list],
               let now = AX.element(app, kAXFocusedUIElementAttribute), CFEqual(now, gallery) {
                Synth.key(KeyCode.returnKey)
            }
            return
        }
        if let editor = panes.elements[.editor], let now = AX.element(app, kAXFocusedUIElementAttribute), CFEqual(now, editor) {
            lastLeftNoteID = AX.string(editor, kAXIdentifierAttribute)
        }
        // An empty selection only shows up in the table; the gallery has no AXSelectedRows.
        let selectFirst = pane == .list && (AX.attr(el, kAXSelectedRowsAttribute) as? [AXUIElement])?.isEmpty == true
        if pane == .editor { placeCaret(el) }
        AX.set(el, kAXFocusedAttribute, kCFBooleanTrue)
        if let now = AX.element(app, kAXFocusedUIElementAttribute), CFEqual(now, el) {
            Log.v("focus \(pane): ok")
            // shortcut: selects the first note, not necessarily the open one; upgrade if that case shows up.
            // Opt-Up rather than AXSelectedRows, because only a key makes Notes load the note.
            if selectFirst { Synth.key(KeyCode.up, flags: .maskAlternate) }
            return
        }
        Log.v("focus \(pane): AXFocused did not move focus, trying click fallback")
        clickFallback(pane, el: el, area: panes.scrollAreas[pane])
    }

    /// Returning to the note the user left keeps the caret where it was (Notes preserves it).
    /// Entering any other note puts the caret at the end.
    private static func placeCaret(_ editor: AXUIElement) {
        let id = AX.string(editor, kAXIdentifierAttribute)
        guard id == nil || id != lastLeftNoteID,
              let n = (AX.attr(editor, kAXNumberOfCharactersAttribute) as? NSNumber)?.intValue else { return }
        var r = CFRange(location: n, length: 0)
        if let v = AXValueCreate(.cfRange, &r) { AX.set(editor, kAXSelectedTextRangeAttribute, v) }
    }

    /// Clicks the selected row when it is visible; clicking it keeps the selection.
    /// No fallback for the editor, because a click there would move the caret.
    private static func clickFallback(_ pane: Pane, el: AXUIElement, area: AXUIElement?) {
        guard pane != .editor, let area, let visible = AX.frame(area),
              let row = (AX.attr(el, kAXSelectedRowsAttribute) as? [AXUIElement])?.first,
              let r = AX.frame(row) else { Log.v("focus \(pane): no click target"); return }
        let p = CGPoint(x: r.midX, y: r.midY)
        guard visible.contains(p) else { Log.v("focus \(pane): selected row not visible"); return }
        Synth.click(at: p)
    }

    /// Presses the menu item with this shortcut, searching menus and their submenus.
    /// Found by shortcut, never by title (titles are localized).
    /// Modifiers use AXMenuItemCmdModifiers: 0 = Cmd, +1 Shift, +2 Option, +4 Control.
    static func pressMenuItem(app: AXUIElement, char: String, modifiers: Int) {
        func find(_ el: AXUIElement, _ depth: Int) -> AXUIElement? {
            for c in AX.children(el) {
                if AX.role(c) == kAXMenuItemRole, AX.string(c, kAXMenuItemCmdCharAttribute) == char,
                   (AX.attr(c, kAXMenuItemCmdModifiersAttribute) as? Int) == modifiers { return c }
                if depth < 5, let hit = find(c, depth + 1) { return hit }
            }
            return nil
        }
        guard let bar = AX.element(app, kAXMenuBarAttribute), let item = find(bar, 0) else {
            Log.v("menu item \(char)/\(modifiers) not found"); return
        }
        let err = AXUIElementPerformAction(item, kAXPressAction as CFString)
        Log.v("menu item \(char)/\(modifiers) pressed: \(err == .success ? "ok" : "AX error \(err.rawValue)")")
    }
}
