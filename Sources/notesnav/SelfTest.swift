import Foundation

/// `notesnav selftest`: checks the pure state and keymap logic. Exit code 0 = all passed.
func selftest() -> Int32 {
    var failures = 0
    func check(_ ok: Bool, _ what: String, line: Int = #line) {
        if !ok { failures += 1; print("FAIL line \(line): \(what)") }
    }

    // state
    check(deriveState(focusedRole: "AXTextArea", pane: .editor) == .typing(.editor), "editor is typing")
    check(deriveState(focusedRole: "AXCell", pane: .editor) == .typing(.editor), "table in a note is typing")
    check(deriveState(focusedRole: "AXTable", pane: .list) == .navigating(.list), "list navigates")
    check(deriveState(focusedRole: "AXRow", pane: .sidebar) == .navigating(.sidebar), "row navigates")
    check(deriveState(focusedRole: "AXButton", pane: .sidebar) == .navigating(.sidebar), "smart-list button navigates")
    check(deriveState(focusedRole: "AXTextField", pane: .sidebar) == .inactive, "folder rename inactive")
    check(deriveState(focusedRole: "AXTextField", pane: .list) == .typing(.list), "editing a reminder is typing")
    check(deriveState(focusedRole: "AXTextField", pane: nil) == .inactive, "outside panes inactive")

    func d(char: String, state: NavState) -> Decision { decide(char: char, state: state).0 }

    // keymap
    check(d(char: esc, state: .typing(.editor)) == .act(.focus(.list)), "Esc in editor focuses list")
    for c in ["h", "j", "l", "1", "\r", "\t", "ö"] { check(d(char: c, state: .typing(.editor)) == .pass, "typing passes \(c.debugDescription)") }
    check(d(char: "h", state: .navigating(.list)) == .act(.focus(.sidebar)), "h in list")
    check(d(char: "l", state: .navigating(.sidebar)) == .act(.focus(.list)), "l in sidebar")
    check(d(char: "l", state: .navigating(.list)) == .act(.focus(.editor)), "l in list")
    check(d(char: "h", state: .navigating(.sidebar)) == .swallow, "h in sidebar swallowed")
    for c in ["\r", "\u{3}", "i"] { check(d(char: c, state: .navigating(.list)) == .act(.focus(.editor)), "\(c.debugDescription) opens editor") }
    check(d(char: "\r", state: .navigating(.sidebar)) == .pass, "Return in sidebar passes")
    for p in [Pane.sidebar, .list] {
        check(d(char: "1", state: .navigating(p)) == .act(.focus(.sidebar)), "1 from \(p)")
        check(d(char: "2", state: .navigating(p)) == .act(.focus(.list)), "2 from \(p)")
        check(d(char: "3", state: .navigating(p)) == .act(.focus(.editor)), "3 from \(p)")
    }
    check(d(char: "x", state: .navigating(.list)) == .swallow, "printable swallowed")
    check(d(char: "ü", state: .navigating(.list)) == .swallow, "umlaut swallowed")
    check(d(char: "\t", state: .navigating(.list)) == .pass, "Tab passes")
    check(d(char: esc, state: .navigating(.list)) == .pass, "Esc in list passes")
    check(d(char: "\u{F701}", state: .navigating(.list)) == .pass, "Down arrow passes")
    check(d(char: "", state: .navigating(.list)) == .pass, "dead key passes")
    for c in [esc, "h", "1"] { check(d(char: c, state: .inactive) == .pass, "inactive passes \(c.debugDescription)") }

    // movement and actions
    check(d(char: "j", state: .navigating(.list)) == .act(.next), "j")
    check(d(char: "k", state: .navigating(.list)) == .act(.previous), "k")
    check(d(char: "j", state: .navigating(.sidebar)) == .act(.sidebarNext), "j in sidebar opens and goes to list")
    check(d(char: "G", state: .navigating(.sidebar)) == .act(.sidebarLast), "G in sidebar")
    check(decide(char: "g", state: .navigating(.sidebar), pending: "g") == (.act(.sidebarFirst), ""), "gg in sidebar")
    check(d(char: "G", state: .navigating(.list)) == .act(.last), "G")
    check(d(char: "J", state: .navigating(.list)) == .act(.sidebarNext), "J moves the sidebar")
    check(d(char: "K", state: .navigating(.sidebar)) == .act(.sidebarPrevious), "K moves the sidebar")
    check(d(char: "J", state: .typing(.editor)) == .pass, "J while typing passes")
    check(d(char: "o", state: .navigating(.sidebar)) == .act(.newItem), "o")
    check(d(char: "/", state: .navigating(.list)) == .act(.search), "/")
    check(d(char: "j", state: .typing(.editor)) == .pass, "j while typing passes")

    // search field
    check(deriveState(focusedRole: "AXTextField", pane: nil, isSearchField: true) == .searching, "search field state")
    check(d(char: esc, state: .searching) == .act(.firstSearchResult), "Esc in search -> first result")
    for c in ["a", "j", "/", "\r"] { check(d(char: c, state: .searching) == .pass, "search passes \(c.debugDescription)") }

    // hints
    check(d(char: "f", state: .navigating(.list)) == .act(.showHints), "f shows hints")
    check(d(char: "f", state: .typing(.editor)) == .pass, "f while typing passes")
    check(hintLabels(count: 0).isEmpty, "no labels")
    check(hintLabels(count: 3) == ["s", "a", "d"], "single labels")
    check(hintLabels(count: 14).allSatisfy { $0.count == 1 }, "14 single labels")
    let l30 = hintLabels(count: 30)
    check(l30.count == 30 && Set(l30).count == 30 && l30.allSatisfy { $0.count == 2 }, "30 unique two-letter labels")
    check(hintStep(labels: ["s", "a"], typed: "", char: "a") == .pick(1), "pick single")
    check(hintStep(labels: ["ss", "sa", "as"], typed: "", char: "s") == .narrow("s"), "narrow")
    check(hintStep(labels: ["ss", "sa", "as"], typed: "s", char: "a") == .pick(1), "pick pair")
    check(hintStep(labels: ["ss", "sa"], typed: "s", char: "A") == .pick(1), "uppercase picks")
    check(hintStep(labels: ["ss", "sa"], typed: "", char: "d") == .cancel, "no match cancels")
    check(hintStep(labels: ["ss", "sa"], typed: "", char: esc) == .cancel, "Esc cancels")
    check(hintStep(labels: ["ss", "sa"], typed: "s", char: "\u{7f}") == .narrow(""), "Delete undoes")
    check(hintStep(labels: ["ss"], typed: "", char: "1") == .cancel, "digit cancels")
    check(!remindersProfile.hintLetters.contains("f") && notesProfile.hintLetters.contains("f"), "Reminders hints skip f")
    check(hintLabels(count: 13, chars: remindersProfile.hintLetters).allSatisfy { $0.count == 1 && $0 != "f" }, "13 single labels without f")
    check(hintStep(labels: ["s"], typed: "", char: "f", chars: remindersProfile.hintLetters) == .cancel, "f is no hint letter in Reminders")

    // shortcuts overview
    let rows = shortcutRows(notesProfile)
    check(rows.count == notesKeymap.count + 1 && rows.last?.keys == "Cmd-K", "one row per keymap entry, plus Cmd-K")
    let rrows = shortcutRows(remindersProfile)
    check(rrows.count == remindersKeymap.count + 3 && rrows.last?.keys == "Cmd-Return", "Reminders adds Cmd-K, ff and Cmd-Return")
    check(rrows.contains { $0.keys == "ff" && $0.action == "Flag / unflag" }, "ff listed")
    check(rows.contains { $0.keys == "i  l  Enter  Return" && $0.context == "Note list" }, "key names and order")
    check(rows.first?.keys == "Esc", "Esc named")

    // folder switcher
    let tree = buildFolders([
        (id: "w", parent: "acc", account: "iCloud", name: "Work"),
        (id: "p", parent: "w", account: "iCloud", name: "Projects"),
        (id: "u", parent: "acc", account: "iCloud", name: "Übung"),
        (id: "a", parent: "acc", account: "iCloud", name: "Archive"),
        (id: "wp", parent: "u", account: "iCloud", name: "Old projects"),
        (id: "g", parent: "acc2", account: "Gmail", name: "Notes"),
    ])
    check(tree.map(\.id) == ["a", "u", "wp", "w", "p", "g"], "sidebar order: accounts, depth-first, by name")
    check(tree.first { $0.id == "p" }?.path == "Work", "nested path")
    check(tree.first { $0.id == "w" }?.path == "", "top-level path empty")
    check(tree.first { $0.id == "g" }?.account == "Gmail", "account kept")
    func ids(_ q: String) -> [String] { rankFolders(tree, query: q).map(\.id) }
    check(ids("") == tree.map(\.id), "empty query lists all in order")
    check(ids("ubung") == ["u", "wp"], "diacritic-insensitive; path match last")
    check(ids("PRO") == ["p", "wp"], "prefix before word-start")
    check(ids("prj") == ["p", "wp"], "subsequence: earlier start wins a tie")
    check(ids("wrk") == ["w", "p"], "name match before path match")
    check(ids("zzz").isEmpty, "no match")

    // gg sequence
    let g1 = decide(char: "g", state: .navigating(.list))
    check(g1.0 == .swallow && g1.pending == "g", "first g swallowed, pending")
    check(decide(char: "g", state: .navigating(.list), pending: "g") == (.act(.first), ""), "gg -> first")
    check(decide(char: "j", state: .navigating(.list), pending: "g") == (.act(.next), ""), "g then j -> next, cleared")
    check(decide(char: "x", state: .navigating(.list), pending: "g") == (.swallow, ""), "g then x -> cleared")
    check(decide(char: "\u{1F}", state: .navigating(.list), pending: "g") == (.pass, ""), "g then arrow -> pass, cleared")
    check(decide(char: esc, state: .typing(.editor), pending: "g") == (.act(.focus(.list)), ""), "stale pending ignored by Esc")
    check(decide(char: "g", state: .typing(.editor)) == (.pass, ""), "g while typing passes")

    // Reminders
    func r(_ c: String, _ s: NavState) -> Decision { decide(char: c, state: s, keymap: remindersKeymap).0 }
    check(r(esc, .typing(.list)) == .pass, "Esc while editing a reminder goes to Reminders")
    for c in ["j", "x", "h", "\r"] { check(r(c, .typing(.list)) == .pass, "editing passes \(c.debugDescription)") }
    check(r("x", .navigating(.list)) == .act(.toggleCompleted), "x toggles done")
    check(r("x", .navigating(.sidebar)) == .swallow, "x in sidebar does nothing")
    for c in ["i", "\r", "\u{3}"] { check(r(c, .navigating(.list)) == .act(.editItem), "\(c.debugDescription) edits") }
    check(r("l", .navigating(.list)) == .swallow, "l in list: nothing to the right")
    check(r("l", .navigating(.sidebar)) == .act(.focus(.list)), "l in sidebar")
    check(r("h", .navigating(.list)) == .act(.focus(.sidebar)), "h in list")
    check(r("3", .navigating(.list)) == .swallow, "no editor pane in Reminders")
    check(r("o", .navigating(.list)) == .act(.newItem), "o new reminder")
    check(r("J", .navigating(.list)) == .act(.sidebarNext) && r("K", .navigating(.list)) == .act(.sidebarPrevious), "J/K in Reminders")
    check(r("J", .typing(.list)) == .pass, "J while editing a reminder passes")
    check(r(esc, .searching) == .act(.firstSearchResult), "Esc in search")
    check(decide(char: "g", state: .navigating(.list), pending: "g", keymap: remindersKeymap) == (.act(.first), ""), "gg in Reminders")

    // held keys: only movement repeats
    check(allowsRepeat(.next) && allowsRepeat(.previous) && allowsRepeat(.sidebarNext), "movement repeats")
    check(!allowsRepeat(.toggleCompleted) && !allowsRepeat(.toggleFlag) && !allowsRepeat(.showHints)
          && !allowsRepeat(.newItem) && !allowsRepeat(.focus(.list)), "toggles and actions don't repeat")

    // pane classification
    let n = notesProfile.classify, rc = remindersProfile.classify
    check(n("AXOutline", nil, false) == .sidebar && n("AXTable", nil, false) == .list && n("AXTextArea", nil, false) == .editor, "Notes panes")
    check(n("AXList", "AXCollectionList", false) == .list && n("AXList", nil, false) == nil, "Notes gallery")
    check(rc("AXOutline", nil, false) == .sidebar && rc("AXOutline", nil, true) == .list, "Reminders: layout area holds the list")
    check(rc("AXTextArea", nil, false) == nil && rc("AXTable", nil, true) == nil, "Reminders ignores other roles")
    check(rc("AXList", "AXCollectionList", true) == .list && rc("AXList", nil, true) == nil, "Reminders column view")

    print(failures == 0 ? "selftest: all passed" : "selftest: \(failures) failed")
    return failures == 0 ? 0 : 1
}
