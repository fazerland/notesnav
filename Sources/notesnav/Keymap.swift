import Foundation

/// Everything a key can do.
enum Action: Equatable {
    case focus(Pane)
    case next, previous, first, last
    case sidebarNext, sidebarPrevious, sidebarFirst, sidebarLast  // move the sidebar, then focus the list
    case newItem, search
    case firstSearchResult  // focus the list and select its first item
    case showHints          // label visible folders and notes; handled by AppDelegate
    case editItem           // Reminders: edit the selected reminder's title
    case toggleCompleted    // Reminders: mark the selected reminder done or not done
    case toggleFlag         // Reminders: flag or unflag the selected reminder (ff)
}

/// One keymap entry: the keys (a key can be a sequence such as "gg"), where it applies, and what it does.
typealias Binding = (keys: Set<String>, when: KeyContext, action: Action)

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

/// Whether holding the key down may repeat this action. Only movement repeats: a held x or Cmd-Return
/// would toggle a reminder an unpredictable number of times, a held f would read as ff.
func allowsRepeat(_ a: Action) -> Bool {
    [.next, .previous, .sidebarNext, .sidebarPrevious].contains(a)
}

/// How long a started sequence such as the first "g" of "gg" waits for its next key.
let sequenceTimeout: TimeInterval = 1.0

/// What the event tap does with a key: hand it to the app, drop it, or drop it and run an action.
enum Decision: Equatable {
    case pass
    case swallow
    case act(Action)
}

/// What to do with a key, given the state and any pending sequence prefix. Pure.
/// Returns the new pending prefix ("" = none). Any key that doesn't continue a sequence clears it.
/// Cmd / Ctrl are filtered out before this. `keymap` is the frontmost app's (AppProfile.keymap).
func decide(char: String, state: NavState, pending: String = "",
            keymap: [Binding] = notesKeymap) -> (Decision, pending: String) {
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
    if case .navigating = state, isPrintable(char) { return (.swallow, "") }  // block the app's type-to-select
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
