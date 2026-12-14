import Foundation

/// The three panes of Notes' main window, left to right.
enum Pane: String, CaseIterable { case sidebar, list, editor }

/// Where keyboard focus is, derived fresh on every key. There is no stored mode.
enum NavState: Equatable {
    case typing
    case navigating(Pane)
    case searching  // Notes' search field (in the main window's toolbar)
    case inactive
}

/// Derives the state from what has keyboard focus. Pure, so it can be unit tested.
/// - focusedRole: AX role of the focused element.
/// - pane: the pane the focused element sits in, or nil if none.
/// - isPaneElement: the focused element is the pane's outline / table / text area itself.
/// - isSearchField: the focused element is Notes' search field.
func deriveState(focusedRole: String?, pane: Pane?, isPaneElement: Bool, isSearchField: Bool = false) -> NavState {
    guard let pane else { return isSearchField ? .searching : .inactive }
    if pane == .editor { return .typing }
    // Sidebar rows contain AXTextFields; a focused one means a folder is being renamed.
    if isPaneElement || focusedRole == "AXRow" || focusedRole == "AXCell" { return .navigating(pane) }
    return .inactive
}
