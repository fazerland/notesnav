import Foundation

/// Everything a key can do.
enum Action: Equatable {
    case focus(Pane)
    case next, previous, first, last
    case newNote, search
    case firstSearchResult  // focus the list and select its first item
    case showHints          // label visible folders and notes; handled by AppDelegate
}

/// Where a binding applies.
enum KeyContext {
    case typing
    case searching
    case navigating          // any navigable pane
    case navigatingIn(Pane)  // only this pane

    /// Whether a binding with this context applies in `state`.
    func matches(_ state: NavState) -> Bool {
        switch (self, state) {
        case (.typing, .typing): return true
        case (.searching, .searching): return true
        case (.navigating, .navigating): return true
        case let (.navigatingIn(p), .navigating(q)): return p == q
        default: return false
        }
    }
}

/// The character the Esc key produces.
let esc = "\u{1b}"

/// The whole keymap. Keys are matched by the character they produce, not by key code,
/// so they work on any keyboard layout. A key can be a sequence ("gg"). First match wins.
let keymap: [(keys: Set<String>, when: KeyContext, action: Action)] = [
    ([esc],                   .typing,                 .focus(.list)),
    ([esc],                   .searching,              .firstSearchResult),
    (["h"],                   .navigatingIn(.list),    .focus(.sidebar)),
    (["l"],                   .navigatingIn(.sidebar), .focus(.list)),
    (["l", "i", "\r", "\u{3}"], .navigatingIn(.list),  .focus(.editor)),  // \r Return, \u{3} keypad Enter
    (["1"],                   .navigating,             .focus(.sidebar)),
    (["2"],                   .navigating,             .focus(.list)),
    (["3"],                   .navigating,             .focus(.editor)),
    (["j"],                   .navigating,             .next),
    (["k"],                   .navigating,             .previous),
    (["gg"],                  .navigating,             .first),
    (["G"],                   .navigating,             .last),
    (["o"],                   .navigating,             .newNote),
    (["/"],                   .navigating,             .search),
    (["f"],                   .navigating,             .showHints),
]

/// How long a started sequence such as the first "g" of "gg" waits for its next key.
let sequenceTimeout: TimeInterval = 1.0

/// What the event tap does with a key: hand it to Notes, drop it, or drop it and run an action.
enum Decision: Equatable {
    case pass
    case swallow
    case act(Action)
}

/// What to do with a key, given the state and any pending sequence prefix. Pure.
/// Returns the new pending prefix ("" = none). Any key that doesn't continue a sequence clears it.
/// Cmd / Ctrl are filtered out before this.
func decide(char: String, state: NavState, pending: String = "") -> (Decision, pending: String) {
    // Empty = dead key (e.g. ^ on German layouts); it would otherwise prefix-match every sequence.
    if state == .inactive || char.isEmpty { return (.pass, "") }
    func bound(_ k: String) -> Action? { keymap.first { $0.keys.contains(k) && $0.when.matches(state) }?.action }
    func startsSequence(_ k: String) -> Bool {
        keymap.contains { $0.when.matches(state) && $0.keys.contains { $0.count > k.count && $0.hasPrefix(k) } }
    }
    if !pending.isEmpty {
        let seq = pending + char
        if let a = bound(seq) { return (.act(a), "") }
        if startsSequence(seq) { return (.swallow, seq) }
        // Not a continuation: drop the prefix and treat the key on its own.
    }
    if let a = bound(char) { return (.act(a), "") }
    if startsSequence(char) { return (.swallow, char) }
    if case .navigating = state, isPrintable(char) { return (.swallow, "") }  // block Notes' type-to-select
    return (.pass, "")
}

/// True for keys that type a character. False for control characters (Tab, Return, Esc, Delete,
/// arrows, which arrive as U+001C–U+001F) and for the private-use range U+F700–U+F8FF (function keys).
func isPrintable(_ char: String) -> Bool {
    guard let s = char.unicodeScalars.first else { return false }
    if s.value < 0x20 || s.value == 0x7f { return false }
    if (0xF700...0xF8FF).contains(s.value) { return false }
    return true
}
