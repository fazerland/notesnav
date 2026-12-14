# NotesNav architecture

This is the developer guide: how NotesNav works, why it is built this way, and how to change it. For what NotesNav found out about Notes' Accessibility tree, see [ax-notes.md](ax-notes.md).

## The constraint everything follows from

Apple Notes has no plugin API and can't be injected into. NotesNav is a separate app that drives Notes from outside with public macOS APIs only:

- a **keyboard event tap** sees every key before Notes does, and can drop it;
- the **Accessibility API** reads Notes' window structure, tells NotesNav where focus is, and moves focus;
- **synthesized key events** make Notes do its own selection, scrolling and loading;
- **AppleScript** (folder switcher only) reads the folder list and selects a folder.

## Flow of one key press

```
key down
  │
  ▼
EventTap.swift ── NotesNav's own synthesized event? ──► pass
  │
  ▼
AppDelegate.handleKey (App.swift)
  ├─ paused, Notes not frontmost, secure input on ──► pass
  ├─ Cmd-K ──► toggle folder switcher, swallow
  ├─ switcher open ──► pass (the panel gets the key)
  ├─ Cmd or Ctrl held ──► pass
  ├─ hint mode ──► hintStep (Hints.swift), swallow
  ├─ focus in a text element and key isn't Esc ──► pass   (fast path: no pane lookup while typing)
  │
  ▼
currentState: PaneLocator finds the panes, walks up from the focused element ──► NavState
  │
  ▼
decide (Keymap.swift) ──► .pass / .swallow / .act(Action)
  │
  ▼
Actions.perform, run async on the main queue after the tap has returned
```

The tap callback must return fast, so every action runs after it returns. Accessibility calls to Notes are cross-process; the Notes app element has a 0.25 s messaging timeout, and any error or timeout means "pass the key through".

## State: derived, never stored

There is no stored mode. On every key, NotesNav reads Notes' focused element and derives a `NavState` (State.swift):

| Focus | State |
|---|---|
| The editor (or anything inside it) | `typing` |
| The sidebar outline or note list, or one of their rows | `navigating(pane)` |
| Notes' search field | `searching` |
| Anything else: a folder being renamed, a dialog, another window | `inactive` |

Because the state comes from focus, a mouse click can never get NotesNav out of sync. The only short-lived stored state is a pending key sequence (the first `g` of `gg`, 1 s timeout), hint mode, and the open folder switcher.

## Source map

| File | Responsibility |
|---|---|
| `main.swift` | Entry point: `selftest`, `axdump`, or run the app |
| `App.swift` | App delegate: permission, event tap, Notes watcher, key handling, overlay refresh, hints, menu bar |
| `EventTap.swift` | The CGEvent tap and its C callback |
| `State.swift` | `Pane`, `NavState`, `deriveState` (pure) |
| `Keymap.swift` | The keymap table, `decide` (pure), sequence handling |
| `PaneLocator.swift` | Finds the three panes in the main window; maps a focused element to its pane |
| `Actions.swift` | Runs actions: focus a pane, synthesize keys, press menu items |
| `Synth.swift` | Posts tagged key and mouse events |
| `Overlay.swift` | Border around the focused pane, NAV badge |
| `Hints.swift` | Hint targets, labels and key steps (pure), and the hint panel |
| `Folders.swift` | Folder model, fuzzy ranking (pure), AppleScript source |
| `FolderSwitcher.swift` | The Cmd-K panel |
| `Shortcuts.swift` | Shortcuts overview, generated from the keymap |
| `AX.swift` | Accessibility helpers |
| `AXDump.swift` | `notesnav axdump` |
| `Log.swift` | `--verbose` logging |
| `SelfTest.swift` | `notesnav selftest` |

## Design decisions

**Find panes by role, not by name.** Titles are localized and Notes' `_NS:nn` identifiers are generated. The locator takes the focused window's split group and classifies each scroll area by its content's role: AXOutline = sidebar, AXTable (or a gallery AXList) = note list, AXTextArea = editor. It reads only those direct children, never rows: a note list can have thousands.

**Move with keys, not with Accessibility.** Setting `AXSelectedRows` moves the highlight, but Notes doesn't load that note or folder. So `j`/`k` send Down/Up, `gg`/`G` send Opt-Up/Opt-Down, and hints click the row.

**Press menu items by shortcut, not by title.** New note, search and show-sidebar are triggered by pressing the menu item whose shortcut matches (for example `N` + Cmd), found through the AX menu bar. That avoids titles and keyboard-layout differences.

**Match keys by character.** The keymap matches the character a key types (`keyboardGetUnicodeString`), so `/` works on a German layout, where it is Shift-7.

**Tag synthesized events.** Every event NotesNav posts carries `synthTag` in `.eventSourceUserData`, and the tap passes those straight through.

**Overlay follows Accessibility notifications.** An AXObserver on Notes reports focus changes, window moves and resizes; each one recalculates the state and redraws the border. The overlay panels never take mouse events.

**Folder switcher keeps Notes frontmost.** The panel is a non-activating NSPanel that can become key: typing reaches its search field while Notes stays the active app, so the watcher doesn't switch NotesNav off. The folder list comes from AppleScript because Accessibility only sees expanded folders.

## Privacy rules

- Never log or store note titles, note content or folder names. `--verbose` prints the typed character only in the sidebar or list; in text it prints `<redacted>`. AppleScript error text is reduced to the error number, because it can quote names.
- `axdump` prints structure only: role, subrole, identifier, frame, focus. Never titles or values.
- Folder names stay in memory for the switcher.

## Changing things

**Add or change a key.** Edit the `keymap` table in `Keymap.swift`. A new action needs a case in `Action`, a branch in `Actions.perform`, and a name in `Shortcuts.swift` (the compiler enforces both switches). Add a check to `SelfTest.swift`.

**Change the folder-switcher shortcut.** Edit `folderSwitcherKey` in `Folders.swift`.

**Investigate Notes.** Run `.build/debug/notesnav axdump --depth 6` with focus in the place you're interested in, and `.build/debug/notesnav --verbose` to watch decisions live. Record findings in `ax-notes.md`.

## Build, test, release

```sh
swift build                          # debug build
.build/debug/notesnav selftest       # pure-logic checks: state, keymap, sequences, hints, folder ranking
.build/debug/notesnav --verbose      # run from the terminal (permission belongs to the terminal)
swift scripts/make-icon.swift        # regenerate Resources/AppIcon.icns and docs/icon.png
scripts/build-app.sh                 # release build: dist/NotesNav.app, signed
```

There is no `swift test` target: the Command Line Tools ship neither XCTest nor the swift-testing macro plugin.

To publish a release:

```sh
scripts/build-app.sh
ditto -c -k --keepParent dist/NotesNav.app NotesNav-<version>.zip
gh release create v<version> NotesNav-<version>.zip --title "NotesNav <version>" --notes "…"
```

## Permissions and signing

- **Accessibility** is needed for the event tap and for reading and focusing Notes. Input Monitoring is not needed.
- **Automation** (Apple events to Notes) is needed for the folder switcher. `NSAppleEventsUsageDescription` in Info.plist explains it; with the hardened runtime, the build adds the `com.apple.security.automation.apple-events` entitlement.
- macOS ties both grants to the code signature. `build-app.sh` signs with the first code-signing identity in the keychain; without one it signs ad hoc, and every rebuild needs the permissions granted again. While developing, run the binary from the terminal instead.
