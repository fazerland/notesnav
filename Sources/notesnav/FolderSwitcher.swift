import AppKit
import ApplicationServices

/// Panel that can take key focus without activating NotesNav, so Notes or Reminders stays the frontmost app.
private final class KeyPanel: NSPanel {
    /// Borderless and non-activating panels refuse key status by default; the search field needs it.
    override var canBecomeKey: Bool { true }
}

/// Cmd-K palette: filter Notes folders or Reminders lists, Enter jumps to one.
final class FolderSwitcher: NSObject, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    private var panel: KeyPanel?
    private let field = NSTextField()
    private let table = NSTableView()
    private let status = NSTextField(labelWithString: "")
    /// Local key monitor for arrows, Ctrl-N/P/J/K, Return and Esc while the panel is open.
    private var monitor: Any?
    private var app: AXUIElement?
    private var profile = notesProfile
    /// The app's focused element when the panel opened, restored on cancel.
    private var savedFocus: AXUIElement?

    /// Cached lists from the last open, per app (memory only), shown at once and refreshed in place.
    private var cache: [String: [Folder]] = [:]
    /// The frontmost app's cached list.
    private var all: [Folder] { cache[profile.key] ?? [] }
    /// Folders matching the current query, in rank order.
    private var shown: [Folder] = []
    /// Whether a fetch has finished since the panel opened.
    private var loaded = false
    /// Message for the last failed fetch, shown only when there is no cached list.
    private var failure: String?

    /// Whether the panel is on screen.
    var isOpen: Bool { panel?.isVisible ?? false }

    /// `window` is the app's main window frame in AX coordinates.
    func open(app: AXUIElement, window: CGRect, profile: AppProfile) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        self.app = app
        self.profile = profile
        field.placeholderString = "Jump to \(profile.containerNoun)"
        savedFocus = AX.element(app, kAXFocusedUIElementAttribute)
        field.stringValue = ""
        loaded = false
        refilter()

        if let primary = NSScreen.screens.first {
            let size = panel.frame.size
            let w = NSRect(x: window.minX, y: primary.frame.height - window.maxY, width: window.width, height: window.height)
            panel.setFrameOrigin(NSPoint(x: w.midX - size.width / 2, y: w.maxY - size.height - w.height * 0.18))
        }
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] in self?.handle($0) ?? $0 }

        FolderSource.load(profile) { [weak self] result in
            guard let self, self.profile.key == profile.key else { return }
            switch result {
            case .success(let folders):
                self.cache[profile.key] = folders
                self.failure = nil
                Log.v("folders: \(folders.count) loaded")
            case .failure(.notAuthorized):
                self.failure = "Allow NotesNav to control \(profile.name): System Settings → Privacy & Security → Automation."
                Log.v("folders: Automation permission missing")
            case .failure(.other(let msg)):
                self.failure = "Could not read \(profile.containerNoun)s (\(msg))."
                Log.v("folders: \(msg)")
            }
            self.loaded = true
            if self.isOpen { self.refilter() }
        }
    }

    /// Closes the panel. With `restoreFocus`, gives keyboard focus back to the element that had it.
    func close(restoreFocus: Bool) {
        guard isOpen else { return }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        panel?.orderOut(nil)
        if restoreFocus, let savedFocus { AX.set(savedFocus, kAXFocusedAttribute, kCFBooleanTrue) }
        savedFocus = nil
    }

    // MARK: filtering and picking

    /// Re-ranks folders for the current query, highlights the first and updates the status line.
    private func refilter() {
        shown = rankFolders(all, query: field.stringValue)
        table.reloadData()
        if !shown.isEmpty { table.selectRowIndexes([0], byExtendingSelection: false); table.scrollRowToVisible(0) }
        // A failure only matters when there is no cached list to show.
        let none = "No \(profile.containerNoun)s found"
        status.stringValue = !all.isEmpty ? (shown.isEmpty ? none : "")
            : (failure ?? (loaded ? none : "Loading \(profile.containerNoun)s…"))
    }

    /// Moves the highlight by `delta` rows, clamped to the list.
    private func move(_ delta: Int) {
        guard !shown.isEmpty else { return }
        let row = max(0, min(shown.count - 1, table.selectedRow + delta))
        table.selectRowIndexes([row], byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    /// Opens the highlighted folder or list, then focuses the item list with an item selected.
    @objc private func pick() {
        let row = table.selectedRow
        guard row >= 0, row < shown.count, let app else { return }  // nothing found: Enter does nothing
        let id = shown[row].id
        close(restoreFocus: false)
        let profile = self.profile
        let gen = Actions.generation  // keys pressed while the script runs also cancel the follow-up
        FolderSource.show(profile, id: id) { result in
            if case .failure(let f) = result { Log.v("folders: show failed: \(f)"); return }
            // Let the app load the items, then focus the list with an item selected, unless the user
            // did something meanwhile or switched apps.
            Actions.later(0.3, app: app, profile: profile, since: gen) { Actions.perform(.focus(.list), app: app, profile: profile) }
        }
    }

    /// Keys inside the panel. Returns nil when handled.
    private func handle(_ e: NSEvent) -> NSEvent? {
        guard e.window === panel else { return e }
        let ctrl = e.modifierFlags.contains(.control)
        let ch = e.charactersIgnoringModifiers?.lowercased() ?? ""
        switch e.keyCode {
        case 125: move(1); return nil          // Down
        case 126: move(-1); return nil         // Up
        case 36, 76: pick(); return nil        // Return, keypad Enter
        case 53: close(restoreFocus: true); return nil  // Esc
        default: break
        }
        if ctrl && (ch == "n" || ch == "j") { move(1); return nil }
        if ctrl && (ch == "p" || ch == "k") { move(-1); return nil }
        return e
    }

    // MARK: NSTextFieldDelegate / NSWindowDelegate

    /// Filters as you type.
    func controlTextDidChange(_ n: Notification) { refilter() }

    /// Clicking outside the panel closes it.
    func windowDidResignKey(_ n: Notification) { close(restoreFocus: true) }

    // MARK: table

    /// One row per matching folder.
    func numberOfRows(in tableView: NSTableView) -> Int { shown.count }

    /// A row: folder name, then its parent path and account in grey.
    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let f = shown[row]
        let s = NSMutableAttributedString(string: f.name, attributes: [.font: NSFont.systemFont(ofSize: 14)])
        let detail = f.path.isEmpty ? f.account : "\(f.path) — \(f.account)"
        s.append(NSAttributedString(string: "   " + detail, attributes: [
            .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor,
        ]))
        let label = NSTextField(labelWithAttributedString: s)
        label.lineBreakMode = .byTruncatingTail
        return label
    }

    // MARK: layout

    /// Builds the panel: search field above a table of folders, with a status line for loading and errors.
    private func makePanel() -> KeyPanel {
        let p = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 560, height: 360),
                         styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView], backing: .buffered, defer: true)
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { p.standardWindowButton(b)?.isHidden = true }
        p.isMovableByWindowBackground = false
        p.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)  // above the pane border
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.delegate = self

        field.font = .systemFont(ofSize: 18)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.delegate = self

        let col = NSTableColumn(identifier: .init("folder"))
        table.addTableColumn(col)
        table.headerView = nil
        table.rowHeight = 26
        table.style = .plain
        table.backgroundColor = .clear
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(pick)
        table.refusesFirstResponder = true  // typing stays in the search field
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false

        status.textColor = .secondaryLabelColor
        status.font = .systemFont(ofSize: 13)

        let bg = NSVisualEffectView()
        bg.material = .popover
        bg.state = .active
        for v in [field, scroll, status] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; bg.addSubview(v) }
        NSLayoutConstraint.activate([
            field.topAnchor.constraint(equalTo: bg.topAnchor, constant: 22),
            field.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: 18),
            field.trailingAnchor.constraint(equalTo: bg.trailingAnchor, constant: -18),
            scroll.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 12),
            scroll.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: 8),
            scroll.trailingAnchor.constraint(equalTo: bg.trailingAnchor, constant: -8),
            scroll.bottomAnchor.constraint(equalTo: bg.bottomAnchor, constant: -8),
            status.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 16),
            status.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: 18),
            status.trailingAnchor.constraint(equalTo: bg.trailingAnchor, constant: -18),
        ])
        p.contentView = bg
        return p
    }
}
