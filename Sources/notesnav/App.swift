import AppKit
import ApplicationServices
import Carbon

/// The app: permission check, event tap, Notes watcher, overlay, hints, folder switcher and menu-bar item.
/// All of it runs on the main thread; the event tap's callback is delivered there too.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var pauseItem: NSMenuItem!
    /// The keyboard event tap; nil until the Accessibility permission is granted.
    private var tap: KeyTap?
    /// Pause from the menu bar: all key handling and the overlay stop.
    private var paused = false
    /// Started key sequence, e.g. "g" waiting for the second "g".
    private var pending = ""
    private var pendingSince = Date.distantPast
    /// Set only while Notes is the frontmost app.
    private var notesApp: AXUIElement?

    /// Sets up the menu-bar item and starts once Accessibility is granted, prompting and polling until then.
    func applicationDidFinishLaunching(_ n: Notification) {
        setUpStatusItem()
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if AXIsProcessTrustedWithOptions(opts) { start(); return }
        warn("""
        NotesNav needs the Accessibility permission to read Notes' panes and handle keys.
        Grant it in System Settings → Privacy & Security → Accessibility. NotesNav starts as soon as it is granted.
        """)
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
            if AXIsProcessTrusted() { t.invalidate(); self?.start() }
        }
    }

    /// Creates the event tap and starts watching Notes. A failure here means the permission is missing.
    private func start() {
        let tap = KeyTap { [weak self] in self?.handleKey($0) ?? false }
        guard tap.start() else {
            warn("""
            Could not create the keyboard event tap. This is a permissions problem: check that the app running \
            NotesNav is enabled under Accessibility (and under Input Monitoring, if listed there). Not retrying.
            """)
            return
        }
        self.tap = tap
        watchNotes()
        Log.v("started")
    }

    // MARK: app watcher

    /// Follows which app is frontmost, so NotesNav acts only while Notes is.
    private func watchNotes() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            self?.frontmostChanged(n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
        }
        nc.addObserver(forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.bundleIdentifier == notesBundleID { self?.frontmostChanged(nil) }
        }
        frontmostChanged(NSWorkspace.shared.frontmostApplication)
    }

    /// Called when the frontmost app changes. Enables everything for Notes, and closes hints and the switcher otherwise.
    private func frontmostChanged(_ app: NSRunningApplication?) {
        stopObserving()
        cancelHints()
        folderSwitcher.close(restoreFocus: false)
        if let app, app.bundleIdentifier == notesBundleID {
            let el = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(el, 0.25)  // a stalled Notes means "pass the key through"
            notesApp = el
            observe(pid: app.processIdentifier, app: el)
        } else {
            notesApp = nil
        }
        refreshOverlay()
        Log.v("Notes frontmost: \(notesApp != nil)")
    }

    // MARK: overlay

    /// Border around the focused pane and the NAV badge.
    private let overlay = Overlay()
    /// Accessibility observer on Notes, alive while Notes is frontmost.
    private var observer: AXObserver?

    /// Focus changes (keyboard or mouse) and window moves / resizes all redraw the overlay.
    private func observe(pid: pid_t, app: AXUIElement) {
        var obs: AXObserver?
        guard AXObserverCreate(pid, axObserverCallback, &obs) == .success, let obs else {
            Log.v("AXObserverCreate failed; overlay will only update on keys"); return
        }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for n in [kAXFocusedUIElementChangedNotification, kAXFocusedWindowChangedNotification,
                  kAXWindowMovedNotification, kAXWindowResizedNotification] {
            AXObserverAddNotification(obs, app, n as CFString, refcon)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        observer = obs
    }

    /// Removes the Accessibility observer, if any.
    private func stopObserving() {
        guard let obs = observer else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        observer = nil
    }

    /// shortcut: dragging a splitter between panes sends no window notification, so the border lags
    /// until the next focus change or key; upgrade by observing the scroll areas' AXResized if it bothers.
    fileprivate func refreshOverlay() {
        guard !paused, let app = notesApp,
              let focused = AX.element(app, kAXFocusedUIElementAttribute) else { overlay.hide(); return }
        let (state, panes) = currentState(app: app, focused: focused)
        let shown: (Pane, Bool)? = switch state {
        case .typing: (.editor, false)
        case .navigating(let p): (p, true)
        case .searching, .inactive: nil
        }
        if let (pane, badge) = shown, let area = panes?.scrollAreas[pane], let frame = AX.frame(area) {
            overlay.show(axFrame: frame, badge: badge)
        } else {
            overlay.hide()
        }
    }

    /// Derives the navigation state from Notes' focused element: locates the panes, finds the pane
    /// containing the focused element and checks for the search field.
    private func currentState(app: AXUIElement, focused: AXUIElement) -> (NavState, Panes?) {
        guard let panes = Panes.locate(app: app) else { return (.inactive, nil) }
        let hit = panes.pane(containing: focused)
        // The field itself or its field editor may hold focus, so check one parent too.
        let isSearch = [Optional(focused), AX.parent(focused)].contains {
            $0.flatMap { AX.string($0, kAXSubroleAttribute) } == kAXSearchFieldSubrole
        }
        let state = deriveState(focusedRole: AX.role(focused), pane: hit?.pane,
                                isPaneElement: hit?.isPaneElement ?? false, isSearchField: isSearch)
        return (state, panes)
    }

    // MARK: key handling

    /// Roles where every key but Esc goes to Notes, so the key handler can skip the pane lookup.
    private static let textRoles: Set<String> = [kAXTextAreaRole, kAXTextFieldRole, kAXComboBoxRole]

    /// Called from the event tap on the main thread. Returns true to swallow the key.
    private func handleKey(_ e: CGEvent) -> Bool {
        guard !paused, let app = notesApp, !IsSecureEventInputEnabled() else { return false }
        let char = Self.character(of: e)
        let mods = e.flags.intersection([.maskCommand, .maskShift, .maskControl, .maskAlternate])
        if mods == folderSwitcherKey.flags, char.lowercased() == folderSwitcherKey.char {
            cancelHints()
            return toggleFolderSwitcher(app: app)
        }
        if folderSwitcher.isOpen { return false }  // typing goes to the switcher's search field
        if e.flags.contains(.maskCommand) || e.flags.contains(.maskControl) { cancelHints(); return false }
        if hints != nil { return hintKey(char, app: app) }

        guard let focused = AX.element(app, kAXFocusedUIElementAttribute) else { return false }
        let role = AX.role(focused)
        // Fast path for typing: in any text element every key but Esc passes, so skip the pane lookup.
        if char != esc, let role, Self.textRoles.contains(role) { return false }

        let (state, _) = currentState(app: app, focused: focused)
        if Date().timeIntervalSince(pendingSince) > sequenceTimeout { pending = "" }
        var (d, next) = decide(char: char, state: state, pending: pending)
        if next != pending { pending = next; pendingSince = Date() }
        if state == .typing || state == .searching, d != .pass, Self.inputMethodSelected() { d = .pass }

        // Only log the character while navigating; in a text field it would be note content.
        let shown = { if case .navigating = state { return char.debugDescription } else { return "<redacted>" } }()
        Log.v("key=\(shown) role=\(role ?? "?") state=\(state) -> \(d)")

        switch d {
        case .pass: return false
        case .swallow: return true
        case .act(.showHints):
            DispatchQueue.main.async { self.startHints(app: app) }
            return true
        case .act(let a):
            DispatchQueue.main.async { Actions.perform(a, app: app) }
            return true
        }
    }

    // MARK: folder switcher

    /// The Cmd-K folder palette.
    private let folderSwitcher = FolderSwitcher()

    /// Returns true to swallow the key. Outside the main window Notes keeps its own Cmd-K.
    private func toggleFolderSwitcher(app: AXUIElement) -> Bool {
        if folderSwitcher.isOpen { folderSwitcher.close(restoreFocus: true); return true }
        guard Panes.locate(app: app) != nil, let win = AX.element(app, kAXFocusedWindowAttribute),
              let frame = AX.frame(win) else { return false }
        DispatchQueue.main.async { self.folderSwitcher.open(app: app, window: frame) }
        return true
    }

    // MARK: hints

    /// Panel showing the hint labels.
    private let hintOverlay = HintOverlay()
    /// Hint mode: labels and their targets while shown, nil otherwise. While set, every key goes to `hintKey`.
    private var hints: (labels: [String], targets: [HintTarget], area: CGRect)?
    /// Letters typed so far in hint mode.
    private var hintTyped = ""

    /// Enters hint mode: labels every visible folder and note.
    private func startHints(app: AXUIElement) {
        guard let panes = Panes.locate(app: app), let area = AX.frame(panes.splitGroup) else { return }
        var targets = hintTargets(panes: panes)
        let labels = hintLabels(count: targets.count)
        targets = Array(targets.prefix(labels.count))
        guard !targets.isEmpty else { Log.v("hints: no visible rows"); return }
        hints = (labels, targets, area)
        hintTyped = ""
        drawHints()
        Log.v("hints: \(targets.count) shown")
    }

    /// Redraws the labels that still match what was typed.
    private func drawHints() {
        guard let h = hints else { return }
        hintOverlay.show(area: h.area, labels: Array(zip(h.labels, h.targets.map(\.label))), typed: hintTyped)
    }

    /// Leaves hint mode, if active.
    fileprivate func cancelHints() {
        guard hints != nil else { return }
        hints = nil
        hintOverlay.hide()
    }

    /// Every key is swallowed while hints are shown.
    private func hintKey(_ char: String, app: AXUIElement) -> Bool {
        guard let h = hints else { return false }
        switch hintStep(labels: h.labels, typed: hintTyped, char: char) {
        case .cancel:
            cancelHints()
        case .narrow(let t):
            hintTyped = t
            drawHints()
        case .pick(let i):
            let t = h.targets[i]
            cancelHints()
            Log.v("hints: picked \(t.pane)")
            DispatchQueue.main.async {
                Synth.click(at: t.click)
                // A note opens for typing once Notes has loaded it.
                if t.pane == .list {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { Actions.perform(.focus(.editor), app: app) }
                }
            }
        }
        return true
    }

    /// The character a key event types on the current keyboard layout. Empty for dead keys.
    private static func character(of e: CGEvent) -> String {
        var len = 0
        var buf = [UniChar](repeating: 0, count: 4)
        e.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &len, unicodeString: &buf)
        return String(utf16CodeUnits: buf, count: len)
    }

    /// shortcut: passes Esc whenever an input method (e.g. Japanese, Pinyin) is the selected input source,
    /// not only while it is composing; upgrade if someone uses NotesNav with an input method.
    private static func inputMethodSelected() -> Bool {
        let src = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
        guard let p = TISGetInputSourceProperty(src, kTISPropertyInputSourceType) else { return false }
        let type = Unmanaged<CFString>.fromOpaque(p).takeUnretainedValue() as String
        return type == (kTISTypeKeyboardInputMode as String)
    }

    // MARK: menu bar

    /// Builds the menu-bar item: Pause/Resume, Keyboard Shortcuts, Quit.
    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "NotesNav")
        let menu = NSMenu()
        pauseItem = menu.addItem(withTitle: "Pause", action: #selector(togglePause), keyEquivalent: "")
        pauseItem.target = self
        menu.addItem(withTitle: "Keyboard Shortcuts…", action: #selector(showShortcuts), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit NotesNav", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
    }

    /// The Keyboard Shortcuts overview window.
    private let shortcutsWindow = ShortcutsWindow()
    /// Menu action: opens the shortcuts overview.
    @objc private func showShortcuts() { shortcutsWindow.show() }

    /// Menu action: pauses or resumes all key handling.
    @objc private func togglePause() {
        paused.toggle()
        pauseItem.title = paused ? "Resume" : "Pause"
        cancelHints()
        folderSwitcher.close(restoreFocus: true)
        refreshOverlay()
        Log.v("paused: \(paused)")
    }

    /// Reports a problem on stderr, and as an alert when running as NotesNav.app.
    private func warn(_ msg: String) {
        FileHandle.standardError.write(Data((msg + "\n").utf8))
        guard Bundle.main.bundleIdentifier != nil else { return }  // launched as NotesNav.app, not from a terminal
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "NotesNav"
        alert.informativeText = msg
        alert.runModal()
    }
}

/// Accessibility observer callback: a focus change or window move cancels hints and redraws the overlay.
private func axObserverCallback(_ observer: AXObserver, _ element: AXUIElement, _ notification: CFString,
                                _ refcon: UnsafeMutableRawPointer?) {
    guard let refcon else { return }
    let delegate = Unmanaged<AppDelegate>.fromOpaque(refcon).takeUnretainedValue()
    // Let Notes finish the focus / layout change before reading frames.
    DispatchQueue.main.async { delegate.cancelHints(); delegate.refreshOverlay() }
}
