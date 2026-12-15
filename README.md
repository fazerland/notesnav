<p align="center"><img src="docs/icon.png" width="128" alt="NotesNav icon"></p>

# NotesNav

NotesNav lets you use Apple Notes and Apple Reminders on the Mac without the mouse. Vim-style keys move you between the sidebar, the list and the editor, and through folders, notes, lists and reminders. One key takes you back to typing. If you know Vimium, the shared keys work the same way.

NotesNav is a small menu-bar app that drives both apps from outside through public macOS APIs. It doesn't modify or inject code into them. It never logs or stores your note titles, note content, reminders, or folder and list names.

## Compatibility

| | |
|---|---|
| **Tested with** | Apple Notes 4.13 and Apple Reminders 7.0, part of macOS 27.2.1, on Apple silicon |
| **Built for** | macOS 14 or later, Apple silicon and Intel (universal binary) |
| **Not tested** | macOS 14 to 26, Intel Macs |

NotesNav depends on how the Notes and Reminders windows are built, which Apple can change in any update. If a key stops working after a macOS update, please [open an issue](https://github.com/fazerland/notesnav/issues) with your macOS version and the app's version. To find an app's version, choose *App name* → About *App name* in its menu bar.

## Install

1. Download **NotesNav.zip** from the [latest release](https://github.com/fazerland/notesnav/releases/latest).
2. Double-click the zip to unpack it, then drag **NotesNav.app** into your **Applications** folder.
3. Open **Terminal** and run this command. It checks that the app is signed with NotesNav's certificate, removes the download quarantine flag, and then opens the app:

   ```sh
   codesign --verify --strict -R='identifier "dev.notesnav.NotesNav" and certificate leaf = H"95900ba83203a3fee4aafb81889694749d4e2a10"' /Applications/NotesNav.app \
     && xattr -dr com.apple.quarantine /Applications/NotesNav.app && open /Applications/NotesNav.app
   ```

   You need this step because NotesNav isn't notarized by Apple. Without it, macOS shows **"NotesNav" Not Opened** and offers only *Done* and *Move to Bin*. On macOS 27, **Open Anyway** in Privacy & Security doesn't help: it shows the same dialog again. The command skips Gatekeeper's check for NotesNav only. If it prints `code failed to satisfy specified code requirement(s)`, the app was not signed by this project: delete it and don't open it.

   Each release from 0.2.2 on also lists the SHA-256 of `NotesNav.zip` in its notes. To compare, run `shasum -a 256 ~/Downloads/NotesNav.zip`. Both checks catch a damaged or swapped download. They can't protect you if this GitHub account itself is compromised, because the zip, the hash and this page all live here.
4. When macOS asks for **Accessibility**, open the settings, turn **NotesNav** on, and return to Notes or Reminders. NotesNav starts as soon as it has the permission. A keyboard icon appears in the menu bar.
5. The first time you press **Cmd-K** in Notes, and again in Reminders, macOS asks whether NotesNav may control that app. Click **Allow**. The switcher needs this to read your folders or lists.

NotesNav doesn't need Input Monitoring.

**Updating:** quit NotesNav, replace the app in Applications, and run the command from step 3 again. From version 0.2.0 on, every release is signed with the same certificate, so macOS keeps the Accessibility permission across updates. When you update from 0.1.0, turn NotesNav on again under Accessibility once.

## How it works

The keys depend on where focus is. While you type, NotesNav lets every key through, with the exceptions listed below. Click into a note or a reminder at any time and you are typing again.

A thin border in your accent colour marks the pane that has focus. A **NAV** badge shows while you navigate the sidebar or the list.

The sidebar is a place to pass through, not to stay. Moving in the sidebar opens that folder or list and puts you in its items straight away. From the list, `J` and `K` switch to the next or previous folder or list without leaving the list.

### Keys in both apps

| Key | Where | What it does |
|---|---|---|
| `j` / `k` | List | Next / previous note or reminder. A note opens as you move |
| `gg` / `G` | List | First / last item |
| `J` / `K` | Sidebar or list | Next / previous folder or list, then its items |
| `j` / `k`, `gg` / `G` | Sidebar | Move the sidebar, then go to the items |
| `h` | List | Go to the sidebar |
| `l` | Sidebar | Go to the list |
| `1` / `2` | Sidebar or list | Jump to sidebar / list. `1` also shows a hidden sidebar |
| `o` | Sidebar or list | New note or reminder |
| `/` | Sidebar or list | Search |
| `Esc` | In the search field | Go to the first search result |
| `f` | Sidebar or list | Letter hints on every visible folder, list, note and reminder |
| `Cmd-K` | Anywhere in the main window | Switcher for folders (Notes) or lists (Reminders) |

### Notes only

| Key | Where | What it does |
|---|---|---|
| `Esc` | In a note | Go to the note list, with that note selected |
| `l`, `i`, `Return` | Note list | Back into the note |
| `3` | Sidebar or list | Jump to the editor |

When you enter a different note, the cursor goes to the end of the note. When you return to the note you just left, the cursor stays where it was.

### Reminders only

| Key | Where | What it does |
|---|---|---|
| `i`, `Return` | Reminder list | Edit the selected reminder, cursor at the end |
| `x` | Reminder list | Mark done / not done |
| `Cmd-Return` | Reminder list, or while editing | Mark done / not done |
| `ff` | Reminder list | Flag / unflag |

While you edit a reminder, every key goes to Reminders, including Esc, which ends editing.

All shortcuts are also listed in the menu-bar icon → **Keyboard Shortcuts…**.

NotesNav matches keys by the character they type, so they work on any keyboard layout, including German. Caps Lock doesn't count: only Shift makes `J`, `K` or `G`. Keys with Cmd held go to the app, except Cmd-K and, in Reminders, Cmd-Return. In the sidebar and list, other letter keys do nothing. That stops the app from jumping to an item when you mistype a key. Right after Esc takes you out of a note, a reminder or the search field, Delete does nothing either, so a Backspace meant for a typo can't delete the selected item. Delete works again once you press a navigation key such as `j` or an arrow. If you hold a key down, only movement repeats. Holding `x`, `ff` or Cmd-Return changes a reminder exactly once.

### Letter hints (`f`)

Press `f` and a yellow label appears on every visible folder, list, note and reminder, including Reminders' smart lists (Today, Scheduled and so on). Type a label to pick it. A folder or list opens with focus in its items. A note opens with the cursor at the end. A reminder gets selected. Delete removes the last letter. Esc, or any letter that matches no label, cancels.

In Reminders, `f` pressed twice is `ff` (flag), so Reminders' hints never use the letter f.

### Switcher (`Cmd-K`)

Cmd-K opens a search panel over the window. In Notes it lists all your folders, including nested folders that are collapsed in the sidebar. In Reminders it lists your lists. Type to filter. Matching ignores case and accents, so "ubung" finds "Übung". Names that start with your text come first. Each row shows the parent path (Notes) and the account in grey, so you can tell apart folders with the same name.

Up/Down, Ctrl-N/Ctrl-P or Ctrl-J/Ctrl-K move the highlight. Return opens the folder or list and puts you in its items, ready for `j` and `k`. Esc, Cmd-K again, or a click outside the panel closes it.

Cmd-K is normally **Add Link** in Notes and **This Weekend** (due date) in Reminders. While NotesNav runs, use the Edit menu for those.

### Menu-bar icon

- **Active in: Notes / Reminders** switches NotesNav on or off for each app. The choice is kept across restarts.
- **Pause / Resume** stops and restarts all key handling.
- **Keyboard Shortcuts…** shows every key, per app.
- **Quit NotesNav** stops the app.

## Privacy

NotesNav needs two permissions. **Accessibility** lets it see where focus is and move it. **Automation** lets the switcher read your folders and lists. NotesNav keeps folder and list names in memory while it runs. It never writes note titles, note content, reminders, or folder and list names to disk or to a log, and it makes no network connections. The only thing it stores is the on/off choice per app.

## Uninstall

1. Click the menu-bar icon → **Quit NotesNav**.
2. Delete **NotesNav.app** from Applications.
3. In **System Settings → Privacy & Security**, remove NotesNav from **Accessibility** and **Automation**. Alternatively, run this in Terminal:

   ```sh
   tccutil reset Accessibility dev.notesnav.NotesNav
   tccutil reset AppleEvents dev.notesnav.NotesNav
   defaults delete dev.notesnav.NotesNav     # the per-app on/off choice
   ```

## Known limits

- **Reminders column view** (View → as Columns) is not supported for moving through cards. The sidebar keys still work there.
- **Notes gallery view** (for example the Quick Notes folder) is partly supported. Moving between panes and `j`/`k` work. `l` and Return open the selected note. Hints label only the sidebar there.
- **`J` / `K` while typing:** in a note, or while editing a reminder, `J` and `K` type capital letters. Press Esc first.
- **Hidden sidebar:** `J` and `K` do nothing while the sidebar is hidden. `1` shows it.
- **Dividers:** if you drag the divider between panes, the border moves only at your next key or click.
- **Input methods:** while an input method such as Japanese or Pinyin is selected, Esc in a note goes to Notes. That keeps text composition working.
- **Folder order:** the switcher sorts folders and lists by name, which matches the sidebar's default order but not a custom one. Reminders' list groups don't appear.
- **Separate windows:** NotesNav works only in the main window. In a note opened in its own window, all keys go to Notes.

## Build from source

You need macOS 14 or later and Xcode or the Xcode Command Line Tools (Swift 6).

```sh
git clone https://github.com/fazerland/notesnav.git
cd notesnav
scripts/make-signing-identity.sh   # once per Mac: a local signing certificate
scripts/install.sh                 # build, replace /Applications/NotesNav.app, start it
```

`make-signing-identity.sh` creates a self-signed code-signing certificate, **NotesNav Local Signing**, in your login keychain. Only `codesign` may use its key. `build-app.sh` signs with it, so the signature stays the same across rebuilds and macOS keeps the permissions. After the first install, `install.sh` is the whole update loop. Without the certificate, the app is signed ad hoc, and you must grant Accessibility again after each rebuild. The script's header explains how to remove the certificate.

For development, run the binary from Terminal. The permissions then belong to Terminal, so rebuilds don't reset them. Quit the installed NotesNav first, or both handle every key.

```sh
swift build
.build/debug/notesnav --verbose                    # run, and log each key, state and action
.build/debug/notesnav selftest                     # check the key, state, hint and search logic
.build/debug/notesnav axdump --app reminders       # print an app's window structure (no text)
```

## Documentation

- [Architecture](docs/architecture.md): how NotesNav works, the design decisions, and how to add a key, an app, or publish a release.
- [Accessibility findings](docs/ax-notes.md): what NotesNav measured about the Notes and Reminders windows, and the design choices based on it.
- [Roadmap and open items](docs/roadmap.md): Mail support, open decisions, known limits worth fixing, and what is still unverified.

## License and trademarks

NotesNav is released under the [MIT License](LICENSE).

Apple Notes, Apple Reminders and Apple Mail are trademarks of Apple Inc. NotesNav is an independent project and is not affiliated with or endorsed by Apple. The app icon combines slices of the Apple Notes, Reminders and Mail icons with the "V" from the Vim logo.
