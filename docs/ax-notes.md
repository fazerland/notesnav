# Notes Accessibility tree: findings (milestone 1)

Measured 2026-12-14 on macOS 27.2.1, Notes in three-pane list view, display 1920x1080.
Collected with `notesnav axdump`; structure only, no titles or values.

## Main window

```
AXWindow subrole=AXStandardWindow
  AXSplitGroup
    AXScrollArea (id=_NS:16)                    sidebar
      AXOutline (id=_NS:20)
        AXRow > AXCell > AXTextField ...         folder names (one AXTextField per row)
    AXSplitter
    AXScrollArea (id=_NS:120)                   note list
      AXTable (id=ICMNoteListTableView_asList[parentId=Account[id=<uuid>]])
        AXRow ...                                ~1.4k rows, all present (not lazy); table frame is very tall
    AXSplitter
    AXStaticText                                 date header above the note
    AXScrollArea (id="Note Body Scroll View")   editor
      AXTextArea (id=Note[id=<uuid>])
  AXToolbar
    ... AXTextField subrole=AXSearchField         search field lives in the toolbar, not in a pane
```

The hypothesis in the brief holds: split group, three scroll areas, AXOutline / AXTable / AXTextArea, left to right.

## Locator rule chosen

- Main window = a window whose AXSplitGroup contains an AXTable inside an AXScrollArea. Any other window (for example a note opened in its own window) does not match, so the state is Inactive.
- Pane = AXScrollArea child of the split group, classified by the role of its content: AXOutline = sidebar, AXTable = list, AXTextArea = editor.
- Not using identifiers: `_NS:nn` ids are nib-generated and may change between Notes versions. Role is enough and isn't localized.

## Focus

- `AXFocusedUIElement` on the app element returns the list AXTable, the sidebar AXOutline or the editor AXTextArea directly (it does not return a row).
- Setting `AXFocused = true` on each of the three works, even while Notes is in the background. No click fallback needed so far.
- Sidebar rows contain AXTextFields. Treat focus on an AXTextField as Inactive only when it is the focused element itself (renaming a folder). The outline being focused is Navigating.

- Caret: set `AXSelectedTextRange` to 5, focused the list, focused the editor again: still 5. No per-note save/restore needed.

## Hidden sidebar

- Hiding the sidebar removes its AXScrollArea from the tree entirely; the list moves to x=0.
- Toggle = View menu (menu bar item index 6) item with `AXMenuItemCmdChar = "S"`, `AXMenuItemCmdModifiers = 4` (Ctrl-Cmd-S). Found by shortcut, not title.
- AXPress on that menu item had no effect while Notes was in the background. It worked once Notes was frontmost. NotesNav only acts when Notes is frontmost, so this is fine.

## Shortcuts found in the menu bar

- File (index 3): `N` mods 0 = Cmd-N (new note); `N` mods 1 = Shift-Cmd-N.
- View (index 6): `S` mods 4 = Ctrl-Cmd-S (sidebar).
- Search: Edit > Find submenu, `F` mods 2 = Opt-Cmd-F. (`F` mods 0 = Cmd-F is find-in-note.)
- NotesNav presses these menu items through AX instead of synthesizing the shortcut, so the physical key position on the keyboard layout doesn't matter.

## First / last item (measured with synthesized keys, list and sidebar focused)

| Key | Note list (19 rows, from row 5) | Sidebar (59 rows, from row 3) |
|---|---|---|
| Down | 6 | 4 |
| Opt-Down | 18 (last) | 57 |
| Opt-Up | 1 | 0 |
| Cmd-Up / Cmd-Down / Home / End | no change | not measured |

Opt-Up / Opt-Down = first / last, as the brief guessed. In the list, row 0 is presumably a section header and can't be selected, so Opt-Up lands on row 1.
The first synthesized keys after a script starts were sometimes dropped (all "no change"); a rerun worked. Watch for this in NotesNav.

## Gallery view (Quick Notes folder)

The middle scroll area holds `AXList subrole=AXCollectionList id=ICMNoteGridCollectionView_asGallery` instead of an AXTable, and there is no editor scroll area. The locator treats that list as the note-list pane. Before this, the window wasn't recognised at all and every key passed through, so there was no way back.

## Selecting rows through AX

Setting `AXSelectedRows` on the list or sidebar changes the highlighted row, but Notes does not load that note or folder: the editor's and list's AXIdentifier stay the same. So hints click the row instead, and movement uses synthesized keys.
`AXVisibleRows` works on both the outline and the table, so hints read only the visible rows.

## Key characters

`CGEvent.keyboardGetUnicodeString` gives arrows as control characters U+001C–U+001F (Up = U+001E, Down = U+001F), not as U+F700. Dead keys give an empty string.

## Not yet verified

- A note opened in its own window: not opened during inspection. The locator rule above makes it Inactive by design; check in milestone 2.
- Esc conflicts in the editor (marked text from an input method, autocomplete, popovers): milestone 2.
- One full-depth dump (depth 14) stalled for over 2 minutes. With about 1.4k rows and a 2 s messaging timeout, a single stalled read per row adds up. The runtime locator must not walk rows; it reads only the split group's direct children.

## AppleScript (folder switcher)

- `name`, `id` and `id of container` of `every folder of account` return every folder, including nested ones collapsed in the sidebar: 102 folders against 59 visible sidebar rows here, 90 of them nested. A bulk fetch takes about 0.2 s.
- A top-level folder's container is its account; a nested folder's container is its parent folder.
- `show folder id "…"` selects the folder in the sidebar and expands its parents (67 → 75 rows). Focus stays where it was. The Accessibility fallback from the spec is not needed.
- Running osascript from a terminal asks for Automation for that terminal; NotesNav.app asks for itself (`NSAppleEventsUsageDescription` in Info.plist).
- Folder switcher panel (non-activating NSPanel that can become key): typing reaches its search field while Notes stays frontmost. Verified by hand on macOS 27.2.1.
- With the panel open, the pane border stays visible (Notes keeps focus and frontmost status). Return opens the folder, and j/k work in its note list straight away. Verified by hand on macOS 27.2.1.
