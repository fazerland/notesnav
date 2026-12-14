<p align="center"><img src="docs/icon.png" width="128" alt="NotesNav icon"></p>

# NotesNav

NotesNav lets you use Apple Notes on the Mac without the mouse. Vim-style keys move you between the folder sidebar, the note list and the editor, and through folders and notes. One key takes you back to typing. If you know Vimium, the shared keys work the same way.

NotesNav is a small menu-bar app that drives Notes from outside through public macOS APIs. It doesn't modify or inject code into Notes, and it never logs or stores your note titles, note content or folder names.

## Compatibility

| | |
|---|---|
| **Tested with** | Apple Notes 4.13, part of macOS 27.2.1, on Apple silicon |
| **Built for** | macOS 14 or later, Apple silicon and Intel (universal binary) |
| **Not tested** | macOS 14 to 26, Intel Macs |

NotesNav depends on how the Notes window is built, which Apple can change in any Notes update. If a key stops working after a macOS update, please [open an issue](https://github.com/fazerland/notesnav/issues) with your macOS and Notes versions. To find your Notes version, open Notes, then choose Notes → About Notes.

## Install

1. Download **NotesNav.zip** from the [latest release](https://github.com/fazerland/notesnav/releases/latest).
2. Double-click the zip to unpack it, then drag **NotesNav.app** into your **Applications** folder.
3. Open **Terminal** and run this command. It removes the download quarantine flag from NotesNav and then opens the app:

   ```sh
   xattr -dr com.apple.quarantine /Applications/NotesNav.app && open /Applications/NotesNav.app
   ```

   You need this step because NotesNav isn't notarized by Apple. Without it, macOS shows **"NotesNav" Not Opened** and offers only *Done* and *Move to Bin*. On macOS 27, **Open Anyway** in Privacy & Security doesn't help: it shows the same dialog again. The command skips Gatekeeper's check for NotesNav only. Run it only on a copy you downloaded from this repository.
4. When macOS asks for **Accessibility**, open the settings, turn **NotesNav** on, and return to Notes. NotesNav starts as soon as it has the permission. A keyboard icon appears in the menu bar.
5. The first time you press **Cmd-K** in Notes, macOS asks whether NotesNav may control Notes. Click **Allow**. The folder switcher needs this to read your folder list.

NotesNav doesn't need Input Monitoring.

**Updating:** quit NotesNav, replace the app in Applications, and run the command from step 3 again. macOS links the Accessibility permission to the exact app build. After an update, remove NotesNav from the Accessibility list with the − button, then turn it on again.

## How it works

The keys depend on where focus is in Notes. While you type in a note, NotesNav lets every key through except Esc. Esc moves you to the note list, and the keys below take over. Click into a note at any time and you are typing again.

A thin border in your accent colour marks the pane that has focus. A **NAV** badge shows while you navigate the sidebar or the note list.

| Key | Where | What it does |
|---|---|---|
| `Esc` | In a note | Go to the note list, with that note selected |
| `Esc` | In the search field | Go to the first search result |
| `h` | Note list | Go to the sidebar |
| `l` | Sidebar | Go to the note list |
| `l`, `i`, `Return` | Note list | Back into the note |
| `1` / `2` / `3` | Sidebar or list | Jump to sidebar / list / editor. `1` also shows a hidden sidebar |
| `j` / `k` | Sidebar or list | Next / previous folder or note. The note opens as you move |
| `gg` / `G` | Sidebar or list | First / last item |
| `o` | Sidebar or list | New note |
| `/` | Sidebar or list | Search notes |
| `f` | Sidebar or list | Letter hints on every visible folder and note |
| `Cmd-K` | Anywhere in the main window | Folder switcher |

All shortcuts are also listed in the menu-bar icon → **Keyboard Shortcuts…**.

NotesNav matches keys by the character they type, so they work on any keyboard layout, including German. Keys with Cmd held always go to Notes, with one exception: Cmd-K. In the sidebar and note list, other letter keys do nothing. That stops Notes from jumping to an item when you mistype a key.

When you enter a different note, the cursor goes to the end of the note. When you return to the note you just left, the cursor stays where it was.

### Letter hints (`f`)

Press `f` and a yellow label appears on every visible folder and note. Type a label to pick it. A note opens with the cursor at the end, and a folder opens its notes. Delete removes the last letter. Esc, or any letter that matches no label, cancels.

### Folder switcher (`Cmd-K`)

Cmd-K opens a search panel over the Notes window. The panel lists all your folders, including nested folders that are collapsed in the sidebar. Type to filter. Matching ignores case and accents, so "ubung" finds "Übung". Names that start with your text come first. Each row shows the folder's parent path and account in grey, so you can tell apart folders with the same name.

Up/Down, Ctrl-N/Ctrl-P or Ctrl-J/Ctrl-K move the highlight. Return opens the folder and puts you in its note list, ready for `j` and `k`. Esc, Cmd-K again, or a click outside the panel closes it.

Cmd-K is normally Notes' shortcut for **Add Link**. While NotesNav runs, use Edit → Add Link instead.

### Menu-bar icon

- **Pause / Resume** stops and restarts all key handling.
- **Keyboard Shortcuts…** shows every key.
- **Quit NotesNav** stops the app.

## Privacy

NotesNav needs two permissions. **Accessibility** lets it see where focus is in Notes and move it. **Automation** lets the folder switcher read your folder list from Notes. NotesNav keeps folder names in memory while it runs. It never writes note titles, note content or folder names to disk or to a log, and it makes no network connections.

## Uninstall

1. Click the menu-bar icon → **Quit NotesNav**.
2. Delete **NotesNav.app** from Applications.
3. In **System Settings → Privacy & Security**, remove NotesNav from **Accessibility** and **Automation**. Alternatively, run this in Terminal:

   ```sh
   tccutil reset Accessibility dev.notesnav.NotesNav
   tccutil reset AppleEvents dev.notesnav.NotesNav
   ```

NotesNav stores no settings or files anywhere else.

## Known limits

- **Gallery view** (for example the Quick Notes folder) is partly supported. Moving between panes and `j`/`k` work. `l` and Return open the selected note. Hints label only the sidebar there.
- **Dividers:** if you drag the divider between panes, the border moves only at your next key or click.
- **Input methods:** while an input method such as Japanese or Pinyin is selected, Esc in a note goes to Notes. That keeps text composition working.
- **Folder order:** the folder switcher sorts folders by name, which matches the sidebar's default order but not a custom one.
- **Separate note windows:** NotesNav works only in the main Notes window. In a note opened in its own window, all keys go to Notes.

## Build from source

You need macOS 14 or later and Xcode or the Xcode Command Line Tools (Swift 6).

```sh
git clone https://github.com/fazerland/notesnav.git
cd notesnav
scripts/build-app.sh        # builds and signs dist/NotesNav.app
open dist/NotesNav.app
```

`build-app.sh` signs the app with the first code-signing identity in your keychain. Without one, it signs the app ad hoc. An ad-hoc signature changes with every build, so you must grant Accessibility again after each rebuild.

For development, run the binary from Terminal. The permission then belongs to Terminal, so rebuilds don't reset it:

```sh
swift build
.build/debug/notesnav --verbose      # run, and log each key, state and action
.build/debug/notesnav selftest       # check the key, state, hint and folder-search logic
```

## Documentation

- [Architecture](docs/architecture.md): how NotesNav works, the design decisions, and how to add a key or publish a release.
- [Notes Accessibility findings](docs/ax-notes.md): what NotesNav measured about the Notes window, and the design choices based on it.

## License and trademarks

NotesNav is released under the [MIT License](LICENSE).

Apple Notes is a trademark of Apple Inc. NotesNav is an independent project and is not affiliated with or endorsed by Apple. The app icon combines the Apple Notes icon with a Vim-style "V".
