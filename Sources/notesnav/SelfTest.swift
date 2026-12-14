import Foundation

/// `notesnav selftest`: checks the pure state and keymap logic. Exit code 0 = all passed.
func selftest() -> Int32 {
    var failures = 0
    func check(_ ok: Bool, _ what: String, line: Int = #line) {
        if !ok { failures += 1; print("FAIL line \(line): \(what)") }
    }

    // state
    check(deriveState(focusedRole: "AXTextArea", pane: .editor, isPaneElement: true) == .typing, "editor is typing")
    check(deriveState(focusedRole: "AXCell", pane: .editor, isPaneElement: false) == .typing, "table in a note is typing")
    check(deriveState(focusedRole: "AXTable", pane: .list, isPaneElement: true) == .navigating(.list), "list navigates")
    check(deriveState(focusedRole: "AXRow", pane: .sidebar, isPaneElement: false) == .navigating(.sidebar), "row navigates")
    check(deriveState(focusedRole: "AXTextField", pane: .sidebar, isPaneElement: false) == .inactive, "folder rename inactive")
    check(deriveState(focusedRole: "AXTextField", pane: nil, isPaneElement: false) == .inactive, "outside panes inactive")

    func d(char: String, state: NavState) -> Decision { decide(char: char, state: state).0 }

    // keymap
    check(d(char: esc, state: .typing) == .act(.focus(.list)), "Esc in editor focuses list")
    for c in ["h", "j", "l", "1", "\r", "\t", "ö"] { check(d(char: c, state: .typing) == .pass, "typing passes \(c.debugDescription)") }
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
    check(d(char: "k", state: .navigating(.sidebar)) == .act(.previous), "k")
    check(d(char: "G", state: .navigating(.list)) == .act(.last), "G")
    check(d(char: "o", state: .navigating(.sidebar)) == .act(.newNote), "o")
    check(d(char: "/", state: .navigating(.list)) == .act(.search), "/")
    check(d(char: "j", state: .typing) == .pass, "j while typing passes")

    // search field
    check(deriveState(focusedRole: "AXTextField", pane: nil, isPaneElement: false, isSearchField: true) == .searching, "search field state")
    check(d(char: esc, state: .searching) == .act(.firstSearchResult), "Esc in search -> first result")
    for c in ["a", "j", "/", "\r"] { check(d(char: c, state: .searching) == .pass, "search passes \(c.debugDescription)") }

    // hints
    check(d(char: "f", state: .navigating(.list)) == .act(.showHints), "f shows hints")
    check(d(char: "f", state: .typing) == .pass, "f while typing passes")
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

    // shortcuts overview
    let rows = shortcutRows()
    check(rows.count == keymap.count + 1 && rows.last?.keys == "Cmd-K", "one row per keymap entry, plus Cmd-K")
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
    check(decide(char: esc, state: .typing, pending: "g") == (.act(.focus(.list)), ""), "stale pending ignored by Esc")
    check(decide(char: "g", state: .typing) == (.pass, ""), "g while typing passes")

    print(failures == 0 ? "selftest: all passed" : "selftest: \(failures) failed")
    return failures == 0 ? 0 : 1
}
