# NotesNav architecture

This is the developer guide: how NotesNav works, why it is built this way, and how to change it. For what NotesNav measured about the Notes and Reminders Accessibility trees, see [ax-notes.md](ax-notes.md). For what is planned or still open, see [roadmap.md](roadmap.md).

## The constraint everything follows from

Apple Notes and Apple Reminders have no plugin API and can't be injected into. NotesNav is a separate app that drives them from outside with public macOS APIs only:

- a **keyboard event tap** sees every key before the app does, and can drop it;
- the **Accessibility API** reads the window structure, tells NotesNav where focus is, and moves focus;
- **synthesized key events** make the app do its own selection, scrolling and loading;
- **AppleScript** (switcher only) reads the folder or list names and selects one.

## One profile per app

Everything that differs between Notes and Reminders lives in an `AppProfile` (Profiles.swift): bundle ID, the keymap, how to classify panes, the Search menu shortcut, hint behaviour, the AppleScript for the switcher, and the words used in the UI. The rest (event tap, state, overlay, hints, switcher, menu) is shared and reads from the profile of whichever supported app is frontmost. Each app can be switched off in the menu bar; the choice is the only thing NotesNav stores (UserDefaults, `enabled.<key>`).

## Flow of one key press

```
key down
  │
  ▼
EventTap.swift ── NotesNav's own synthesized event? ──► pass
  │
  ▼
AppDelegate.handleKey (App.swift)
  ├─ paused, no enabled app frontmost, secure input on ──► pass
  ├─ Actions.userActed(): any key cancels pending follow-ups
  ├─ Cmd-K ──► toggle switcher, swallow
  ├─ switcher open ──► pass (the panel gets the key)
  ├─ Cmd-Return in Reminders' list ──► toggle done, swallow
  ├─ Cmd or Ctrl held ──► pass
  ├─ hint mode ──► hintStep (Hints.swift), swallow
  ├─ focus in a text element and key isn't Esc ──► pass   (fast path: no pane lookup while typing)
  │
  ▼
currentState: PaneLocator finds the panes, walks up from the focused element ──► NavState
  │
  ▼
decide(keymap: profile.keymap) (Keymap.swift) ──► .pass / .swallow / .act(Action)
  │  auto-repeat: only movement actions repeat (allowsRepeat)
  ▼
Actions.perform, run async on the main queue after the tap has returned
```

The tap callback must return fast, so every action runs after it returns. Accessibility calls are cross-process; the app element has a 0.25 s messaging timeout, and any error or timeout means "pass the key through".

## State: derived, never stored

There is no stored mode. On every key, NotesNav reads the app's focused element and derives a `NavState` (State.swift):

| Focus | State |
|---|---|
| The Notes editor (or anything inside it) | `typing(.editor)` |
| A text field in the list (a reminder being edited) | `typing(.list)` |
| The sidebar or the list, or anything in them that isn't text | `navigating(pane)` |
| The app's search field | `searching` |
| A text field in the sidebar (renaming), a dialog, another window | `inactive` |

Because the state comes from focus, a mouse click can never get NotesNav out of sync. The short-lived stored state is: a pending key sequence (the first `g` of `gg`, 1 s timeout), hint mode, the open switcher, and pending follow-ups (below).

## Follow-ups and the generation counter

Some actions need a second step after the app has reacted: focus the list after a sidebar move (`J`/`K`, `j`/`k` in the sidebar), after a hint pick, or after a switcher jump. These run later, so they must not override what the user did meanwhile. `Actions.generation` counts key presses, app switches and pauses. A follow-up records it when scheduled (`Actions.later`, `scheduleReturnToList`) and runs only if it is unchanged, the app is still frontmost, and focus is still where expected. The sidebar return is a single cancellable work item, so fast `J J J` returns to the list once, after the last press, and retries while the new folder is still loading.

## Source map

| File | Responsibility |
|---|---|
| `main.swift` | Entry point: `selftest`, `axdump [--app notes\|reminders]`, or run the app |
| `App.swift` | App delegate: permission, event tap, app watcher, key handling, overlay refresh, hints, menu bar |
| `Profiles.swift` | `AppProfile`, the Notes and Reminders profiles and keymaps, the on/off setting |
| `EventTap.swift` | The CGEvent tap and its C callback |
| `State.swift` | `Pane`, `NavState`, `deriveState` (pure) |
| `Keymap.swift` | Actions, key contexts, `decide` (pure), sequences, `allowsRepeat` |
| `PaneLocator.swift` | Finds the panes in the main window via the profile; maps a focused element to its pane |
| `Actions.swift` | Runs actions: focus a pane, synthesize keys, press menu items, edit / complete reminders, follow-ups |
| `Synth.swift` | Posts tagged key and mouse events |
| `Overlay.swift` | Border around the focused pane, NAV badge |
| `Hints.swift` | Hint targets, labels and key steps (pure), and the hint panel |
| `Folders.swift` | Folder/list model, fuzzy ranking (pure), AppleScript runner |
| `FolderSwitcher.swift` | The Cmd-K panel |
| `Shortcuts.swift` | Shortcuts overview, generated from each profile's keymap |
| `AX.swift` | Accessibility helpers |
| `AXDump.swift` | `notesnav axdump` |
| `Log.swift` | `--verbose` logging |
| `SelfTest.swift` | `notesnav selftest` |

## Design decisions

**Find panes by role, not by name.** Titles are localized and `_NS:nn` identifiers are generated. The locator takes the focused window's split group, collects its scroll areas (directly, or inside an AXLayoutArea as in Reminders), and lets the profile classify each one's content by role. Notes: AXOutline = sidebar, AXTable or gallery AXList = list, AXTextArea = editor. Reminders: an outline in a layout area = list, otherwise sidebar. It reads only those elements, never rows: a list can have thousands.

**Move with keys, not with Accessibility.** Setting `AXSelectedRows` moves the highlight, but neither app loads that note or folder. So `j`/`k` send Down/Up, `gg`/`G` send Opt-Up/Opt-Down, sidebar moves briefly focus the sidebar and send a key there, and hints click the row.

**Press menu items by shortcut, not by title.** New item, search, show sidebar and flag are triggered by pressing the menu item whose shortcut matches (for example `N` + Cmd), found through the AX menu bar. That avoids titles and keyboard-layout differences. Mark-as-done has no menu shortcut in Reminders, so NotesNav presses the row's completion circle (an AXUnknown), and clicks it only when it is visible.

**Match keys by character.** The keymap matches the character a key types (`keyboardGetUnicodeString`), so `/` works on a German layout, where it is Shift-7. Caps Lock without Shift is undone, so it can't turn `j` into `J`.

**Tag synthesized events.** Every event NotesNav posts carries `synthTag` in `.eventSourceUserData`, and the tap passes those straight through.

**Overlay follows Accessibility notifications.** An AXObserver on the app reports focus changes, window moves and resizes; each one recalculates the state and redraws the border. The overlay panels never take mouse events.

**The switcher keeps the app frontmost.** The panel is a non-activating NSPanel that can become key: typing reaches its search field while Notes or Reminders stays the active app, so the watcher doesn't switch NotesNav off. Folder lists come from AppleScript because Accessibility only sees expanded folders.

## Privacy rules

- Never log or store note titles, note content, reminders, or folder and list names. `--verbose` prints the typed character only in the sidebar or list; in text it prints `<redacted>`. AppleScript error text is reduced to the error number, because it can quote names.
- `axdump` prints structure only: role, subrole, identifier, frame, focus. Never titles or values. Reminders names its layout area after the list, so that identifier is redacted.
- Folder and list names stay in memory for the switcher.

## Changing things

**Add or change a key.** Edit the app's keymap in `Profiles.swift`. A new action needs a case in `Action`, a branch in `Actions.perform`, and a name in `Shortcuts.swift` (the compiler enforces both switches). Decide whether it may repeat while held (`allowsRepeat`). Add a check to `SelfTest.swift`.

**Add an app.** Add an `AppProfile` and append it to `profiles`. Start with `axdump --app <key>`, which works for every profile in `profiles`, record what you find in `ax-notes.md`, and write the profile's `classify` from it.

**Change the switcher shortcut.** Edit `folderSwitcherKey` in `Folders.swift`.

**Investigate an app.** Run `.build/debug/notesnav axdump --app reminders --depth 6` with focus in the place you're interested in, and `.build/debug/notesnav --verbose` to watch decisions live.

## Build, test, release

```sh
swift build                          # debug build
.build/debug/notesnav selftest       # pure-logic checks: state, keymaps, sequences, hints, ranking, panes
.build/debug/notesnav --verbose      # run from the terminal (permissions belong to the terminal)
swift scripts/make-icon.swift        # regenerate the icon: Notes / Reminders / Mail slices + the Vim V
scripts/make-signing-identity.sh     # once per Mac: stable local signing identity
scripts/build-app.sh                 # release build: dist/NotesNav.app, universal, signed
scripts/install.sh                   # build, replace /Applications/NotesNav.app, start it
```

There is no `swift test` target: the Command Line Tools ship neither XCTest nor the swift-testing macro plugin.

To publish a release, bump `VERSION` in `build-app.sh`, then:

```sh
scripts/build-app.sh
ditto -c -k --keepParent dist/NotesNav.app NotesNav.zip
shasum -a 256 NotesNav.zip           # put this hash in the release notes; the README tells users to compare it
gh release create v<version> NotesNav.zip --title "NotesNav <version>" --notes "… SHA-256 of NotesNav.zip: <hash>"
```

The README's install command pins the signing certificate (`certificate leaf = H"…"`). If the certificate ever changes, update that hash in the README in the same release.

The asset is always called `NotesNav.zip`, so `releases/latest/download/NotesNav.zip` stays a stable link.

## Permissions and signing

- **Accessibility** is needed for the event tap and for reading and focusing the apps. Input Monitoring is not needed.
- **Automation** (Apple events to Notes and to Reminders, granted per app) is needed for the switcher. `NSAppleEventsUsageDescription` in Info.plist explains it; with the hardened runtime, the build adds the `com.apple.security.automation.apple-events` entitlement.
- macOS ties both grants to the code signature's designated requirement. `build-app.sh` prefers the self-signed **NotesNav Local Signing** identity (made by `make-signing-identity.sh`; untrusted, which `codesign` accepts), then the identity named in the `SIGN_IDENTITY` environment variable, then ad hoc. It never picks another keychain identity by itself. With a stable identity the requirement is `identifier "dev.notesnav.NotesNav" and certificate leaf = H"…"`, which stays the same across rebuilds and releases. Releases from 0.2.0 on are signed with it.
- **Back up the identity.** Releases are signed with it, so it exists once: lose the keychain and the next release has a new certificate, every user must grant Accessibility again, and the hash pinned in the README's install command changes. To back it up, open Keychain Access → login → My Certificates, right-click **NotesNav Local Signing** → Export, save as `.p12` with a strong passphrase, and keep the file and passphrase in a password manager, not on this Mac only. (`security export -t identities` is not used: it would export every identity in the keychain.) To restore on a new Mac: `security import NotesNav-signing.p12 -k ~/Library/Keychains/login.keychain-db -T /usr/bin/codesign`, which asks for the passphrase.
- Accepted risk: any local process that can use that keychain key through `codesign` can sign a binary that inherits NotesNav's grants. Since the same key signs the public releases, this also covers a binary that keeps users' grants; accepted again on 2026-12-15 in favour of a prompt-free build loop.
