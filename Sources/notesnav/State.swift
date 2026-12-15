import Foundation

/// The panes of a supported app's main window, left to right. Reminders has no editor pane.
enum Pane: String, CaseIterable { case sidebar, list, editor }

/// Where keyboard focus is, derived fresh on every key. There is no stored mode.
enum NavState: Equatable {
    case typing(Pane)   // editing text: the Notes editor, or a reminder's title in the list
    case navigating(Pane)
    case searching      // the app's search field (in the main window's toolbar)
    case inactive
}

/// Roles that take typed text.
let textRoles: Set<String> = ["AXTextArea", "AXTextField", "AXComboBox"]

/// Derives the state from what has keyboard focus. Pure, so it can be unit tested.
/// - focusedRole: AX role of the focused element.
/// - pane: the pane the focused element sits in, or nil if none.
/// - isSearchField: the focused element is the app's search field.
func deriveState(focusedRole: String?, pane: Pane?, isSearchField: Bool = false) -> NavState {
    guard let pane else { return isSearchField ? .searching : .inactive }
    if pane == .editor { return .typing(.editor) }
    if let role = focusedRole, textRoles.contains(role) {
        // A text field in the list is an item being edited (a reminder's title).
        // In the sidebar it is a folder or list being renamed: leave every key to the app.
        return pane == .list ? .typing(.list) : .inactive
    }
    return .navigating(pane)
}
