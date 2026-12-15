import AppKit
import ApplicationServices

/// Runs actions on the main queue after the event tap has returned, so slow
/// Accessibility calls never hold up the tap.
enum Actions {
    /// AXIdentifier of the note the user last left via NotesNav ("Note[id=…]"). Memory only, never logged.
    private static var lastLeftNoteID: String?

    /// Counts key presses, app switches and pauses. Delayed follow-ups (return to the list after J, focus
    /// after a hint pick or a switcher jump) remember it and are dropped when it has changed: anything the
    /// user did in between wins over the follow-up.
    private(set) static var generation = 0

    /// Marks that the user did something; pending follow-ups will not run.
    static func userActed() {
        generation += 1
        returnToList?.cancel()
        returnToList = nil
    }

    /// Runs `body` after `delay` only if the user did nothing in between, the app is still frontmost,
    /// and (with `expectFocusIn`) focus is still in that pane.
    /// `since`: the generation to compare against, when the follow-up was decided earlier (default: now).
    static func later(_ delay: TimeInterval, app: AXUIElement, profile: AppProfile, expectFocusIn: Pane? = nil,
                      since: Int? = nil, _ body: @escaping () -> Void) {
        let gen = since ?? generation
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard gen == generation, stillValid(app: app, profile: profile, expectFocusIn: expectFocusIn) else {
                Log.v("follow-up dropped: user acted or focus moved"); return
            }
            body()
        }
    }

    /// The app is frontmost and, if given, focus is inside `pane`.
    private static func stillValid(app: AXUIElement, profile: AppProfile, expectFocusIn pane: Pane?) -> Bool {
        var pid: pid_t = 0
        guard AXUIElementGetPid(app, &pid) == .success, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
        else { return false }
        guard let pane else { return true }
        guard let panes = Panes.locate(app: app, profile: profile),
              let focused = AX.element(app, kAXFocusedUIElementAttribute) else { return false }
        return panes.pane(containing: focused) == pane
    }

    /// Runs one keymap action against the frontmost app. Call on the main queue, after the event tap has returned.
    static func perform(_ action: Action, app: AXUIElement, profile: AppProfile) {
        switch action {
        case .focus(let pane): focus(pane, app: app, profile: profile, retries: 5)
        // The app does its own selection, scrolling and loading for these. See docs/ax-notes.md.
        case .next: Synth.key(KeyCode.down)
        case .previous: Synth.key(KeyCode.up)
        case .first: Synth.key(KeyCode.up, flags: .maskAlternate)
        case .last: Synth.key(KeyCode.down, flags: .maskAlternate)
        case .sidebarNext: moveSidebar(KeyCode.down, app: app, profile: profile)
        case .sidebarPrevious: moveSidebar(KeyCode.up, app: app, profile: profile)
        case .sidebarFirst: moveSidebar(KeyCode.up, flags: .maskAlternate, app: app, profile: profile)
        case .sidebarLast: moveSidebar(KeyCode.down, flags: .maskAlternate, app: app, profile: profile)
        // Pressing the menu item instead of synthesizing the shortcut works on any keyboard layout.
        case .newItem: pressMenuItem(app: app, MenuShortcut(char: "N", modifiers: 0))  // New Note / New Reminder, Cmd-N
        case .search: pressMenuItem(app: app, profile.searchMenu)
        case .firstSearchResult:
            focus(.list, app: app, profile: profile, retries: 0)
            // Opt-Up lets the app skip section headers; the delay lets the focus change land first.
            // Dropped unless the app is still in front and focus did reach the list: the key goes to whatever has focus.
            later(0.05, app: app, profile: profile, expectFocusIn: .list) { Synth.key(KeyCode.up, flags: .maskAlternate) }
        case .editItem: editSelectedItem(app: app, profile: profile)
        case .toggleCompleted: toggleCompleted(app: app, profile: profile)
        case .toggleFlag: pressMenuItem(app: app, MenuShortcut(char: "F", modifiers: 1))  // Edit > Flag, Shift-Cmd-F
        case .showHints: break  // stateful, so AppDelegate runs it
        }
    }

    /// Moves keyboard focus to a pane by setting AXFocused, then checks that it moved.
    /// Shows a hidden sidebar first (retrying while it appears), places the caret when entering the editor,
    /// selects the first item when the list has no selection, and falls back to a click when AXFocused is ignored.
    static func focus(_ pane: Pane, app: AXUIElement, profile: AppProfile, retries: Int) {
        guard let panes = Panes.locate(app: app, profile: profile) else { Log.v("focus \(pane): main window not found"); return }
        guard let el = panes.elements[pane] else {
            if pane == .sidebar {
                // A hidden sidebar is absent from the tree. Show it, then retry once it appears.
                // Notes and Reminders both use Ctrl-Cmd-S for Show/Hide Sidebar.
                if retries == 5 { pressMenuItem(app: app, MenuShortcut(char: "S", modifiers: 4)) }
                if retries > 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        focus(pane, app: app, profile: profile, retries: retries - 1)
                    }
                } else { Log.v("focus sidebar: sidebar did not appear") }
            }
            // No editor pane in Notes' gallery view: send Return so Notes opens the selected note its own way.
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
        // An empty selection only shows up in a table or outline; Notes' gallery has no AXSelectedRows.
        let selectFirst = pane == .list && (AX.attr(el, kAXSelectedRowsAttribute) as? [AXUIElement])?.isEmpty == true
        if pane == .editor { placeCaret(el) }
        AX.set(el, kAXFocusedAttribute, kCFBooleanTrue)
        if let now = AX.element(app, kAXFocusedUIElementAttribute), CFEqual(now, el) {
            Log.v("focus \(pane): ok")
            // shortcut: selects the first item, not necessarily the open one; upgrade if that case shows up.
            // Opt-Up rather than AXSelectedRows, because only a key makes the app load the item.
            if selectFirst { Synth.key(KeyCode.up, flags: .maskAlternate) }
            return
        }
        Log.v("focus \(pane): AXFocused did not move focus, trying click fallback")
        clickFallback(pane, el: el, area: panes.scrollAreas[pane])
    }

    /// Moves the sidebar selection (J / K from anywhere, j / k / gg / G in the sidebar) and then focuses the
    /// list, so the new folder or list opens and j / k move through its items. Focus briefly visits the sidebar, because the
    /// app only loads a folder for a key press there (AXSelectedRows doesn't load it).
    /// shortcut: does nothing while the sidebar is hidden; upgrade to show it first if that is wanted.
    private static func moveSidebar(_ key: CGKeyCode, flags: CGEventFlags = [], app: AXUIElement, profile: AppProfile) {
        guard let sidebar = Panes.locate(app: app, profile: profile)?.elements[.sidebar] else {
            Log.v("sidebar move: sidebar hidden"); return
        }
        // Fast repeats (J J J): one return to the list, after the last press. A return left over from an
        // earlier press must not fire between this press's focus change and its key.
        let inSidebar = AX.element(app, kAXFocusedUIElementAttribute).map { CFEqual($0, sidebar) } ?? false
        if !inSidebar {
            AX.set(sidebar, kAXFocusedAttribute, kCFBooleanTrue)
            // The arrow goes to whatever has focus; without the sidebar it would move the item selection instead.
            guard AX.element(app, kAXFocusedUIElementAttribute).map({ CFEqual($0, sidebar) }) == true else {
                Log.v("sidebar move: focus did not reach the sidebar"); return
            }
        }
        Synth.key(key, flags: flags)
        scheduleReturnToList(app: app, profile: profile, after: 0.3, tries: 5)
    }

    /// The pending "focus the list again" after a sidebar move; cancelled by any key (`userActed`).
    private static var returnToList: DispatchWorkItem?
    /// A sidebar move is waiting to return focus to the list.
    static var returnPending: Bool { returnToList != nil }

    /// Focuses the list once the app has loaded the folder's items, retrying while the list isn't there yet.
    private static func scheduleReturnToList(app: AXUIElement, profile: AppProfile, after delay: TimeInterval, tries: Int) {
        let gen = generation
        let work = DispatchWorkItem {
            returnToList = nil
            // Only if nothing happened since: no key, app still in front, focus still on the sidebar.
            guard gen == generation, stillValid(app: app, profile: profile, expectFocusIn: .sidebar) else {
                Log.v("sidebar move: return dropped"); return
            }
            guard Panes.locate(app: app, profile: profile)?.elements[.list] != nil else {
                if tries > 0 { scheduleReturnToList(app: app, profile: profile, after: 0.1, tries: tries - 1) }
                else { Log.v("sidebar move: list did not appear") }
                return
            }
            focus(.list, app: app, profile: profile, retries: 0)
        }
        returnToList = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Returning to the note the user left keeps the caret where it was (Notes preserves it).
    /// Entering any other note puts the caret at the end.
    private static func placeCaret(_ editor: AXUIElement) {
        let id = AX.string(editor, kAXIdentifierAttribute)
        guard id == nil || id != lastLeftNoteID else { return }
        caretToEnd(editor)
    }

    /// Puts the caret after the last character of a text element.
    private static func caretToEnd(_ el: AXUIElement) {
        guard let n = (AX.attr(el, kAXNumberOfCharactersAttribute) as? NSNumber)?.intValue else { return }
        var r = CFRange(location: n, length: 0)
        if let v = AXValueCreate(.cfRange, &r) { AX.set(el, kAXSelectedTextRangeAttribute, v) }
    }

    /// Reminders: starts editing the selected reminder's title, with the caret at the end.
    private static func editSelectedItem(app: AXUIElement, profile: AppProfile) {
        guard let list = Panes.locate(app: app, profile: profile)?.elements[.list],
              let row = (AX.attr(list, kAXSelectedRowsAttribute) as? [AXUIElement])?.first,
              let field = AX.descendant(row, role: kAXTextFieldRole, depth: 4)
        else { Log.v("edit: no selected item with a text field"); return }
        AX.set(field, kAXFocusedAttribute, kCFBooleanTrue)
        caretToEnd(field)
        Log.v("edit: ok")
    }

    /// Reminders: toggles the completion circle of the reminder being edited, or else the selected one.
    /// Reminders has no menu shortcut for this, so the circle (an AXUnknown left of the title) is pressed directly.
    static func toggleCompleted(app: AXUIElement, profile: AppProfile) {
        guard let list = Panes.locate(app: app, profile: profile)?.elements[.list] else { return }
        let focusedRow = AX.element(app, kAXFocusedUIElementAttribute).flatMap { AX.ancestor($0, role: kAXRowRole, depth: 6) }
        guard let row = focusedRow ?? (AX.attr(list, kAXSelectedRowsAttribute) as? [AXUIElement])?.first,
              let circle = completionCircle(in: row)
        else { Log.v("complete: no reminder or circle found"); return }
        if AXUIElementPerformAction(circle, kAXPressAction as CFString) == .success { Log.v("complete: pressed"); return }
        // Fallback click only when the circle is on screen inside the list, never at a scrolled-away position.
        let visible = Panes.locate(app: app, profile: profile)?.scrollAreas[.list].flatMap(AX.frame)
        guard let f = AX.frame(circle), let visible, visible.contains(CGPoint(x: f.midX, y: f.midY)) else {
            Log.v("complete: circle not visible, nothing done"); return
        }
        Synth.click(at: CGPoint(x: f.midX, y: f.midY))
        Log.v("complete: clicked")
    }

    /// A reminder row's completion circle, only in the measured layout (docs/ax-notes.md): the cell group
    /// TTRMRemindersListCellView, and in it the AXUnknown (or checkbox) that comes before the title field.
    /// Any other layout returns nil, so an unknown macOS version presses nothing rather than the wrong control.
    private static func completionCircle(in row: AXUIElement) -> AXUIElement? {
        guard let cell = AX.descendant(row, role: kAXGroupRole, depth: 3),
              AX.string(cell, kAXIdentifierAttribute) == "TTRMRemindersListCellView" else { return nil }
        let beforeTitle = AX.children(cell).prefix { AX.role($0) != kAXTextFieldRole }
        return beforeTitle.first { ["AXUnknown", kAXCheckBoxRole].contains(AX.role($0) ?? "") }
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
    static func pressMenuItem(app: AXUIElement, _ shortcut: MenuShortcut) {
        func find(_ el: AXUIElement, _ depth: Int) -> AXUIElement? {
            for c in AX.children(el) {
                if AX.role(c) == kAXMenuItemRole, AX.string(c, kAXMenuItemCmdCharAttribute) == shortcut.char,
                   (AX.attr(c, kAXMenuItemCmdModifiersAttribute) as? Int) == shortcut.modifiers { return c }
                if depth < 5, let hit = find(c, depth + 1) { return hit }
            }
            return nil
        }
        let name = "\(shortcut.char)/\(shortcut.modifiers)"
        guard let bar = AX.element(app, kAXMenuBarAttribute), let item = find(bar, 0) else {
            Log.v("menu item \(name) not found"); return
        }
        let err = AXUIElementPerformAction(item, kAXPressAction as CFString)
        Log.v("menu item \(name) pressed: \(err == .success ? "ok" : "AX error \(err.rawValue)")")
    }
}
