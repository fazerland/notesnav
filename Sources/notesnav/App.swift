import AppKit
import ApplicationServices
import Carbon

/// The app: permission check, event tap, app watcher, overlay, hints, switcher and menu-bar item.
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
    /// Set by Esc out of a note, a reminder or the search field; while set, Delete in the list is swallowed.
    private var deleteGuard = false
    /// Set only while a supported, enabled app (Notes or Reminders) is frontmost.
    private var target: (app: AXUIElement, profile: AppProfile)?
    private var targetPID: pid_t?

    /// Sets up the menu-bar item and starts once Accessibility is granted, prompting and polling until then.
    func applicationDidFinishLaunching(_ n: Notification) {
        setUpStatusItem()
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if AXIsProcessTrustedWithOptions(opts) { start(); return }
        warn("""
        NotesNav needs the Accessibility permission to read the panes of Notes and Reminders and handle keys.
        Grant it in System Settings → Privacy & Security → Accessibility. NotesNav starts as soon as it is granted.
        """)
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
            if AXIsProcessTrusted() { t.invalidate(); self?.start() }
        }
    }

    /// Creates the event tap and starts watching the frontmost app. A failure here means the permission is missing.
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
        watchApps()
        Log.v("started")
    }

    // MARK: app watcher

    /// Follows which app is frontmost, so NotesNav acts only while a supported app is.
    private func watchApps() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            self?.frontmostChanged(n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
        }
        nc.addObserver(forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            // Only the current target's own deactivation clears it: with two supported apps, didActivate of
            // the new one may arrive before didDeactivate of the old one.
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if let app, app.processIdentifier == self?.targetPID { self?.frontmostChanged(nil) }
        }
        frontmostChanged(NSWorkspace.shared.frontmostApplication)
    }

    /// Called when the frontmost app changes. Targets a supported app that is switched on in the menu,
    /// and closes hints and the switcher otherwise.
    private func frontmostChanged(_ app: NSRunningApplication?) {
        stopObserving()
        cancelHints()
        Actions.userActed()
        folderSwitcher.close(restoreFocus: false)
        targetPID = nil
        if let app, let profile = profiles.first(where: { $0.bundleID == app.bundleIdentifier }), isEnabled(profile) {
            let el = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(el, 0.25)  // a stalled app means "pass the key through"
            target = (el, profile)
            targetPID = app.processIdentifier
            observe(pid: app.processIdentifier, app: el)
        } else {
            target = nil
        }
        refreshOverlay()
        Log.v("target: \(target?.profile.name ?? "none")")
    }

    // MARK: overlay

    /// Border around the focused pane and the NAV badge.
    private let overlay = Overlay()
    /// Accessibility observer on the target app, alive while it is frontmost.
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
        guard !paused, let (app, profile) = target,
              let focused = AX.element(app, kAXFocusedUIElementAttribute) else { overlay.hide(); return }
        let (state, panes) = currentState(app: app, profile: profile, focused: focused)
        let shown: (Pane, Bool)? = switch state {
        case .typing(let p): (p, false)
        case .navigating(let p): (p, true)
        case .searching, .inactive: nil
        }
        if let (pane, badge) = shown, let area = panes?.scrollAreas[pane], let frame = AX.frame(area) {
            overlay.show(axFrame: frame, badge: badge)
        } else {
            overlay.hide()
        }
    }

    /// Derives the navigation state from the app's focused element: locates the panes, finds the pane
    /// containing the focused element and checks for the search field.
    private func currentState(app: AXUIElement, profile: AppProfile, focused: AXUIElement) -> (NavState, Panes?) {
        guard let panes = Panes.locate(app: app, profile: profile) else { return (.inactive, nil) }
        let pane = panes.pane(containing: focused)
        // The field itself or its field editor may hold focus, so check one parent too.
        let isSearch = [Optional(focused), AX.parent(focused)].contains {
            $0.flatMap { AX.string($0, kAXSubroleAttribute) } == kAXSearchFieldSubrole
        }
        let state = deriveState(focusedRole: AX.role(focused), pane: pane, isSearchField: isSearch)
        return (state, panes)
    }

    // MARK: key handling

    /// Called from the event tap on the main thread. Returns true to swallow the key.
    private func handleKey(_ e: CGEvent) -> Bool {
        guard !paused, let (app, profile) = target, !IsSecureEventInputEnabled() else { return false }
        let returnWasPending = Actions.returnPending
        Actions.userActed()  // any key cancels pending follow-ups (return to list, focus after a pick)
        let isRepeat = e.getIntegerValueField(.keyboardEventAutorepeat) != 0
        let char = Self.character(of: e)
        let mods = e.flags.intersection([.maskCommand, .maskShift, .maskControl, .maskAlternate])
        if mods == folderSwitcherKey.flags, char.lowercased() == folderSwitcherKey.char {
            cancelHints()
            return toggleFolderSwitcher(app: app, profile: profile)
        }
        if folderSwitcher.isOpen { return false }  // typing goes to the switcher's search field
        // Reminders: Cmd-Return toggles done, while navigating the list or editing a reminder.
        if profile.cmdReturnTogglesCompleted, mods == .maskCommand, char == "\r" || char == "\u{3}",
           let focused = AX.element(app, kAXFocusedUIElementAttribute) {
            switch currentState(app: app, profile: profile, focused: focused).0 {
            case .navigating(.list), .typing(.list):
                cancelHints()
                if isRepeat { return true }  // a held Cmd-Return toggles once
                DispatchQueue.main.async { Actions.toggleCompleted(app: app, profile: profile) }
                return true
            default: return false
            }
        }
        if e.flags.contains(.maskCommand) || e.flags.contains(.maskControl) { cancelHints(); return false }
        if hints != nil { return isRepeat ? true : hintKey(char, app: app, profile: profile) }

        guard let focused = AX.element(app, kAXFocusedUIElementAttribute) else { return false }
        let role = AX.role(focused)
        // Fast path for typing: in any text element every key but Esc passes, so skip the pane lookup.
        if char != esc, let role, textRoles.contains(role) { return false }

        let (state, _) = currentState(app: app, profile: profile, focused: focused)
        // Return in the sidebar right after J / K means "go to the items", not "rename this folder".
        if returnWasPending, state == .navigating(.sidebar), char == "\r" || char == "\u{3}" {
            DispatchQueue.main.async { Actions.perform(.focus(.list), app: app, profile: profile) }
            return true
        }
        if Date().timeIntervalSince(pendingSince) > sequenceTimeout { pending = "" }
        var (d, next) = decide(char: char, state: state, pending: pending, keymap: profile.keymap)
        if next != pending { pending = next; pendingSince = Date() }
        let inText = { if case .typing = state { return true }; return state == .searching }()
        if inText, d != .pass, Self.inputMethodSelected() { d = .pass }

        // Esc out of text lands in the list, where Delete would delete the selected item instead of a typo.
        // Hold Delete back until a deliberate key (anything but a swallowed letter) shows the user is navigating.
        if deleteGuard, case .navigating = state, char == "\u{7f}" || char == "\u{F728}" {  // Delete, forward delete
            Log.v("delete held back after Esc")
            return true
        }
        if char == esc, inText { deleteGuard = true } else if d != .swallow { deleteGuard = false }

        // Only log the character while navigating; in a text field it would be note or reminder content.
        let shown = { if case .navigating = state { return char.debugDescription } else { return "<redacted>" } }()
        Log.v("key=\(shown) role=\(role ?? "?") state=\(state) -> \(d)")

        if isRepeat, case .act(let a) = d, !allowsRepeat(a) { return true }  // held key: act once

        switch d {
        case .pass: return false
        case .swallow: return true
        case .act(.showHints):
            let from: Pane? = { if case .navigating(let p) = state { return p }; return nil }()
            DispatchQueue.main.async { self.startHints(app: app, profile: profile, from: from) }
            return true
        case .act(let a):
            DispatchQueue.main.async { Actions.perform(a, app: app, profile: profile) }
            return true
        }
    }

    // MARK: folder switcher

    /// The Cmd-K folder / list palette.
    private let folderSwitcher = FolderSwitcher()

    /// Returns true to swallow the key. Outside the main window the app keeps its own Cmd-K.
    private func toggleFolderSwitcher(app: AXUIElement, profile: AppProfile) -> Bool {
        if folderSwitcher.isOpen { folderSwitcher.close(restoreFocus: true); return true }
        guard Panes.locate(app: app, profile: profile) != nil, let win = AX.element(app, kAXFocusedWindowAttribute),
              let frame = AX.frame(win) else { return false }
        DispatchQueue.main.async { self.folderSwitcher.open(app: app, window: frame, profile: profile) }
        return true
    }

    // MARK: hints

    /// Panel showing the hint labels.
    private let hintOverlay = HintOverlay()
    /// Hint mode: labels and their targets while shown, nil otherwise. While set, every key goes to `hintKey`.
    private var hints: (labels: [String], targets: [HintTarget], area: CGRect)?
    /// Letters typed so far in hint mode.
    private var hintTyped = ""
    /// The pane hints were opened from; ff (flag) only applies when it was the list.
    private var hintsFrom: Pane?

    /// Enters hint mode: labels every visible folder and note (or list and reminder).
    private func startHints(app: AXUIElement, profile: AppProfile, from: Pane?) {
        guard let panes = Panes.locate(app: app, profile: profile), let area = AX.frame(panes.splitGroup) else { return }
        var targets = hintTargets(panes: panes, profile: profile)
        let labels = hintLabels(count: targets.count, chars: profile.hintLetters)
        targets = Array(targets.prefix(labels.count))
        guard !targets.isEmpty else { Log.v("hints: no visible rows"); return }
        hints = (labels, targets, area)
        hintTyped = ""
        hintsFrom = from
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
    private func hintKey(_ char: String, app: AXUIElement, profile: AppProfile) -> Bool {
        guard let h = hints else { return false }
        // Reminders: f right after f (nothing typed yet) means ff, flag the selected reminder.
        if hintTyped.isEmpty, char == "f", hintsFrom == .list, let a = profile.secondHintKeyAction {
            cancelHints()
            DispatchQueue.main.async { Actions.perform(a, app: app, profile: profile) }
            return true
        }
        switch hintStep(labels: h.labels, typed: hintTyped, char: char, chars: profile.hintLetters) {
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
                // Read the click point now: a scroll since the labels were drawn moves the row, or hides it.
                guard let area = Panes.locate(app: app, profile: profile)?.scrollAreas[t.pane].flatMap(AX.frame),
                      let p = t.clickPoint(in: area) else { Log.v("hints: target no longer visible, no click"); return }
                Synth.click(at: p)
                // Once the app has loaded the pick: a note opens for typing (Notes);
                // a folder or list goes straight to its items.
                // Dropped if the user did anything meanwhile, or the click didn't land in the picked pane.
                let next: Action? = t.pane == .sidebar ? .focus(.list) : (profile.hintPickOpensItem ? .focus(.editor) : nil)
                if let next {
                    Actions.later(0.25, app: app, profile: profile, expectFocusIn: t.pane) {
                        Actions.perform(next, app: app, profile: profile)
                    }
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
        let s = String(utf16CodeUnits: buf, count: len)
        // Caps Lock alone shouldn't turn j into J (unbound) or g into G (last item); only Shift should.
        return e.flags.contains(.maskAlphaShift) && !e.flags.contains(.maskShift) ? s.lowercased() : s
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

    /// Builds the menu-bar item: per-app switches, Pause/Resume, Keyboard Shortcuts, Quit.
    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "NotesNav")
        let menu = NSMenu()
        menu.addItem(.sectionHeader(title: "Active in"))
        for (i, p) in profiles.enumerated() {
            let item = menu.addItem(withTitle: p.name, action: #selector(toggleApp(_:)), keyEquivalent: "")
            item.target = self
            item.tag = i
            item.state = isEnabled(p) ? .on : .off
        }
        menu.addItem(.separator())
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

    /// Menu action: switches NotesNav on or off for one app. The choice is kept across launches.
    @objc private func toggleApp(_ sender: NSMenuItem) {
        let p = profiles[sender.tag]
        setEnabled(p, !isEnabled(p))
        sender.state = isEnabled(p) ? .on : .off
        frontmostChanged(NSWorkspace.shared.frontmostApplication)
        Log.v("\(p.name) enabled: \(isEnabled(p))")
    }

    /// Menu action: pauses or resumes all key handling.
    @objc private func togglePause() {
        paused.toggle()
        pauseItem.title = paused ? "Resume" : "Pause"
        cancelHints()
        Actions.userActed()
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
    // Let the app finish the focus / layout change before reading frames.
    DispatchQueue.main.async { delegate.cancelHints(); delegate.refreshOverlay() }
}
