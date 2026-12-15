import Foundation

/// A menu item found by its keyboard shortcut. `modifiers` uses AXMenuItemCmdModifiers:
/// 0 = Cmd, +1 Shift, +2 Option, +4 Control.
struct MenuShortcut {
    let char: String
    let modifiers: Int
}

/// An app NotesNav drives, and everything that differs between the apps.
/// Shared machinery (event tap, state, overlay, hints, switcher) reads from this.
struct AppProfile {
    /// Short stable key, used for the on/off setting ("notes", "reminders").
    let key: String
    /// Name shown in the menu bar and the shortcuts window.
    let name: String
    let bundleID: String
    /// Words for the UI: "note" / "folder" in Notes, "reminder" / "list" in Reminders.
    let itemNoun: String
    let containerNoun: String
    /// The app's keymap. Keys are matched by the character they type. First match wins.
    let keymap: [Binding]
    /// The app's own Search menu item.
    let searchMenu: MenuShortcut
    /// Classifies a pane's content element by role. `subrole` is only read for AXList.
    /// `inLayoutArea`: the scroll area sits inside an AXLayoutArea rather than directly in the split group.
    let classify: (_ role: String?, _ subrole: String?, _ inLayoutArea: Bool) -> Pane?
    /// Hints click a row's left margin instead of its centre (Reminders: the centre is the title, and clicking it edits).
    let hintClickAtLeft: Bool
    /// The first sidebar row is a grid of buttons (Reminders' smart lists); hints label each button.
    let sidebarHasButtonGrid: Bool
    /// Picking an item with a hint opens it for typing (Notes: the note opens in the editor).
    let hintPickOpensItem: Bool
    /// Cmd-Return toggles the reminder's completed state.
    let cmdReturnTogglesCompleted: Bool
    /// Pressing f again right after f opened the hints runs this instead (Reminders: ff flags).
    /// The hint letters then leave out "f", so it can't be a label.
    let secondHintKeyAction: Action?
    /// AppleScript for the Cmd-K switcher: list every container, and show one (id passed as argument 1).
    let listScript: String
    let showScript: String
}

/// Every app NotesNav supports.
let profiles = [notesProfile, remindersProfile]

extension AppProfile {
    /// Hint letters for this app: without "f" when a second f has its own meaning.
    var hintLetters: [Character] { secondHintKeyAction == nil ? hintChars : hintChars.filter { $0 != "f" } }
}

/// Whether NotesNav acts in this app. Toggled from the menu bar; on by default.
func isEnabled(_ p: AppProfile) -> Bool {
    UserDefaults.standard.object(forKey: "enabled.\(p.key)") as? Bool ?? true
}

/// Switches NotesNav on or off for an app; kept in UserDefaults across launches.
func setEnabled(_ p: AppProfile, _ on: Bool) {
    UserDefaults.standard.set(on, forKey: "enabled.\(p.key)")
}

// MARK: Notes

let notesKeymap: [Binding] = [
    ([esc],                     .typing,                 .focus(.list)),
    ([esc],                     .searching,              .firstSearchResult),
    (["h"],                     .navigatingIn(.list),    .focus(.sidebar)),
    (["l"],                     .navigatingIn(.sidebar), .focus(.list)),
    (["l", "i", "\r", "\u{3}"], .navigatingIn(.list),    .focus(.editor)),  // \r Return, \u{3} keypad Enter
    (["1"],                     .navigating,             .focus(.sidebar)),
    (["2"],                     .navigating,             .focus(.list)),
    (["3"],                     .navigating,             .focus(.editor)),
    // In the sidebar, moving opens the folder / list and goes straight to its items.
    (["j"],  .navigatingIn(.sidebar), .sidebarNext),
    (["k"],  .navigatingIn(.sidebar), .sidebarPrevious),
    (["gg"], .navigatingIn(.sidebar), .sidebarFirst),
    (["G"],  .navigatingIn(.sidebar), .sidebarLast),
    (["j"],                     .navigating,             .next),
    (["k"],                     .navigating,             .previous),
    (["J"],                     .navigating,             .sidebarNext),
    (["K"],                     .navigating,             .sidebarPrevious),
    (["gg"],                    .navigating,             .first),
    (["G"],                     .navigating,             .last),
    (["o"],                     .navigating,             .newItem),
    (["/"],                     .navigating,             .search),
    (["f"],                     .navigating,             .showHints),
]

/// Apple Notes: sidebar, note list (table, or a collection in gallery view) and editor. See docs/ax-notes.md.
let notesProfile = AppProfile(
    key: "notes", name: "Notes", bundleID: "com.apple.Notes",
    itemNoun: "note", containerNoun: "folder",
    keymap: notesKeymap,
    searchMenu: MenuShortcut(char: "F", modifiers: 2),  // Edit > Find > Search, Opt-Cmd-F
    classify: { role, subrole, _ in
        switch role {
        case "AXOutline": .sidebar
        case "AXTable": .list
        case "AXList" where subrole == "AXCollectionList": .list  // gallery view, e.g. Quick Notes
        case "AXTextArea": .editor
        default: nil
        }
    },
    hintClickAtLeft: false, sidebarHasButtonGrid: false, hintPickOpensItem: true, cmdReturnTogglesCompleted: false,
    secondHintKeyAction: nil,
    listScript: """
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
    """,
    showScript: "on run argv\ntell application \"Notes\" to show folder id (item 1 of argv)\nend run"
)

// MARK: Reminders

let remindersKeymap: [Binding] = [
    ([esc],                .searching,              .firstSearchResult),
    (["h"],                .navigatingIn(.list),    .focus(.sidebar)),
    (["l"],                .navigatingIn(.sidebar), .focus(.list)),
    (["i", "\r", "\u{3}"], .navigatingIn(.list),    .editItem),
    (["x"],                .navigatingIn(.list),    .toggleCompleted),
    (["1"],                .navigating,             .focus(.sidebar)),
    (["2"],                .navigating,             .focus(.list)),
    // In the sidebar, moving opens the folder / list and goes straight to its items.
    (["j"],  .navigatingIn(.sidebar), .sidebarNext),
    (["k"],  .navigatingIn(.sidebar), .sidebarPrevious),
    (["gg"], .navigatingIn(.sidebar), .sidebarFirst),
    (["G"],  .navigatingIn(.sidebar), .sidebarLast),
    (["j"],                .navigating,             .next),
    (["k"],                .navigating,             .previous),
    (["J"],                .navigating,             .sidebarNext),
    (["K"],                .navigating,             .sidebarPrevious),
    (["gg"],               .navigating,             .first),
    (["G"],                .navigating,             .last),
    (["o"],                .navigating,             .newItem),
    (["/"],                .navigating,             .search),
    (["f"],                .navigating,             .showHints),
]

/// Apple Reminders: lists sidebar and reminders list, both AXOutlines; reminders are edited inline.
/// Esc while editing is left to Reminders, which ends editing on its own. See docs/ax-notes.md.
let remindersProfile = AppProfile(
    key: "reminders", name: "Reminders", bundleID: "com.apple.reminders",
    itemNoun: "reminder", containerNoun: "list",
    keymap: remindersKeymap,
    searchMenu: MenuShortcut(char: "F", modifiers: 0),  // Edit > Search, Cmd-F
    classify: { role, subrole, inLayoutArea in
        switch role {
        case "AXOutline": inLayoutArea ? .list : .sidebar
        // Column (kanban) view: the reminders are cards in a collection of columns.
        case "AXList" where subrole == "AXCollectionList" && inLayoutArea: .list
        default: nil
        }
    },
    hintClickAtLeft: true, sidebarHasButtonGrid: true, hintPickOpensItem: false, cmdReturnTogglesCompleted: true,
    secondHintKeyAction: .toggleFlag,
    // Lists have no container in Reminders' dictionary, so every list is top-level within its account.
    listScript: """
    set RS to character id 30
    set US to character id 31
    set out to ""
    tell application "Reminders"
        repeat with a in accounts
            set an to name of a
            try
                set lids to id of every list of a
                set lnames to name of every list of a
                repeat with i from 1 to count of lids
                    set out to out & (item i of lids) & US & "" & US & an & US & (item i of lnames) & RS
                end repeat
            end try
        end repeat
    end tell
    return out
    """,
    showScript: "on run argv\ntell application \"Reminders\" to show list id (item 1 of argv)\nend run"
)
