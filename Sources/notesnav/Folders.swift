import CoreGraphics
import Foundation

/// The folder switcher's shortcut. Takes over Notes' own Cmd-K (Add Link); Add Link stays in the Edit menu.
let folderSwitcherKey = (char: "k", flags: CGEventFlags.maskCommand)

/// A Notes folder. Names live in memory only: never log them or write them to disk.
struct Folder: Equatable {
    let id: String
    let name: String
    let path: String     // parent folders, "Work / Projects"; empty for a top-level folder
    let account: String
}

// MARK: ranking (pure)

/// Lower-cases and strips accents, so "Übung" and "ubung" compare equal.
private func fold(_ s: String) -> String {
    s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
}

/// Where a greedy left-to-right subsequence match of `q` in `s` starts, and how long it spans; nil if no match.
private func subsequenceMatch(_ q: String, in s: String) -> (start: Int, span: Int)? {
    var it = q.makeIterator()
    guard var want = it.next() else { return (0, 0) }
    var start: Int?
    for (i, c) in s.enumerated() where c == want {
        if start == nil { start = i }
        guard let next = it.next() else { return (start!, i - start! + 1) }
        want = next
    }
    return nil
}

/// Filters and ranks folders for a query: case- and diacritic-insensitive fuzzy subsequence match.
/// Tiers: name prefix, then a word in the name starts with the query, then subsequence in the name
/// (tighter, then earlier first), then subsequence in the path. Ties keep the input (sidebar) order. Empty query = all.
func rankFolders(_ folders: [Folder], query: String) -> [Folder] {
    let q = fold(query.trimmingCharacters(in: .whitespaces))
    if q.isEmpty { return folders }
    var scored: [(tier: Int, span: Int, start: Int, index: Int)] = []
    for (i, f) in folders.enumerated() {
        let name = fold(f.name)
        if name.hasPrefix(q) { scored.append((0, 0, 0, i)); continue }
        let words = name.split { !$0.isLetter && !$0.isNumber }
        if words.contains(where: { $0.hasPrefix(q) }) { scored.append((1, 0, 0, i)); continue }
        if let m = subsequenceMatch(q, in: name) { scored.append((2, m.span, m.start, i)); continue }
        if let m = subsequenceMatch(q, in: fold(f.path)) { scored.append((3, m.span, m.start, i)) }
    }
    return scored.sorted { ($0.tier, $0.span, $0.start, $0.index) < ($1.tier, $1.span, $1.start, $1.index) }
        .map { folders[$0.index] }
}

/// Builds folders with paths, in sidebar-like order: accounts as Notes lists them, then depth-first,
/// siblings sorted by name. Input rows: (id, parentId, account, name); parentId is an account for top-level folders.
/// shortcut: assumes the sidebar sorts folders by name; if a custom sort order shows up, follow it here.
func buildFolders(_ rows: [(id: String, parent: String, account: String, name: String)]) -> [Folder] {
    let byID = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let children = Dictionary(grouping: rows, by: { byID[$0.parent] == nil ? "account:" + $0.account : $0.parent })
    var accounts: [String] = []
    for r in rows where !accounts.contains(r.account) { accounts.append(r.account) }

    var out: [Folder] = []
    func visit(_ key: String, path: [String], account: String) {
        let kids = (children[key] ?? []).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        for k in kids {
            out.append(Folder(id: k.id, name: k.name, path: path.joined(separator: " / "), account: account))
            visit(k.id, path: path + [k.name], account: account)
        }
    }
    for a in accounts { visit("account:" + a, path: [], account: a) }
    return out
}

// MARK: AppleScript source

/// Reads folders from Notes and selects one, through Notes' AppleScript dictionary run by osascript.
enum FolderSource {
    /// Why a script failed. `notAuthorized` = the Automation permission is missing (error -1743).
    enum Failure: Error { case notAuthorized, other(String) }

    private static let rs = "\u{1e}", us = "\u{1f}"  // record / unit separators in the script output

    /// Every folder of every account, including nested folders that are collapsed in the sidebar.
    private static let listScript = """
    set RS to character id 30
    set US to character id 31
    set out to ""
    tell application "Notes"
        repeat with a in accounts
            set an to name of a
            try
                set fids to id of every folder of a
                set fnames to name of every folder of a
                set fparents to id of container of every folder of a
                repeat with i from 1 to count of fids
                    set out to out & (item i of fids) & US & (item i of fparents) & US & an & US & (item i of fnames) & RS
                end repeat
            end try
        end repeat
    end tell
    return out
    """

    /// Runs off the main thread; `done` is called on the main queue.
    static func load(_ done: @escaping (Result<[Folder], Failure>) -> Void) {
        osascript(listScript, args: []) { result in
            done(result.map { out in
                let rows = out.components(separatedBy: rs).compactMap { rec -> (String, String, String, String)? in
                    let f = rec.components(separatedBy: us)
                    return f.count == 4 ? (f[0].trimmingCharacters(in: .newlines), f[1], f[2], f[3]) : nil
                }
                return buildFolders(rows.map { (id: $0.0, parent: $0.1, account: $0.2, name: $0.3) })
            })
        }
    }

    /// Selects the folder in Notes' sidebar, expanding its parents (verified on macOS 27.2, docs/ax-notes.md).
    static func show(id: String, _ done: @escaping (Result<Void, Failure>) -> Void) {
        // The id goes in as an argument, never spliced into the script text.
        osascript("on run argv\ntell application \"Notes\" to show folder id (item 1 of argv)\nend run", args: [id]) {
            done($0.map { _ in () })
        }
    }

    /// Runs a script with arguments on a background queue and returns its stdout on the main queue.
    private static func osascript(_ script: String, args: [String], _ done: @escaping (Result<String, Failure>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", script] + args
            let out = Pipe(), err = Pipe()
            p.standardOutput = out
            p.standardError = err
            let result: Result<String, Failure>
            do {
                try p.run()
                let data = out.fileHandleForReading.readDataToEndOfFile()
                let errText = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                p.waitUntilExit()
                if p.terminationStatus == 0 {
                    result = .success(String(decoding: data, as: UTF8.self))
                } else if errText.contains("-1743") {
                    result = .failure(.notAuthorized)
                } else {
                    // osascript's error text can quote folder names; keep only the error number.
                    let code = errText.range(of: #"\(-?\d+\)"#, options: .regularExpression).map { String(errText[$0]) } ?? ""
                    result = .failure(.other("AppleScript error \(code)"))
                }
            } catch {
                result = .failure(.other("could not run osascript"))
            }
            DispatchQueue.main.async { done(result) }
        }
    }
}
