# NotesNav roadmap and open items

Everything here is known and not done yet. Each item says what is missing, what we already know, and where to start. Status as of v0.2.1 (2026-12-15).

## Next up

### Apple Mail support
The goal is NotesNav for Notes, Reminders and Mail. The app icon already shows all three.
- **Start:** run `axdump` on Mail with focus in each pane (mailbox sidebar, message list, message view). Record the findings in `ax-notes.md`, then add a `mailProfile` to `Profiles.swift` (see "Add an app" in `architecture.md`).
- **Expect:** three panes like Notes. The message view is read-only, so the "typing" state only applies in compose windows, which are separate windows and stay inactive by design.
- **Decide:** keys for Mail actions (archive, delete, reply, flag, mark read). Those change data, so each one needs the same care as `x` in Reminders: act once on a held key, and only on the selected message.
- **Decide:** whether the name "NotesNav" still fits once Mail is covered.

### Controls inside a reminder row (review item 6, unverified)
- **Risk:** focus on a non-text control inside a reminder row (due-date picker, info button, tags) may derive `navigating(.list)`. Letters and digits would then be swallowed or acted on, including `x`.
- **Check:** open a reminder's due-date field and run `.build/debug/notesnav axdump --app reminders`. If the focused element isn't a text role, treat focus below an AXRow that isn't the outline itself as inactive (`State.swift`).

### Hand-test the review fixes
These are built and pass `selftest`, but no one has tested them by hand yet:
1. Hold `x` on a throwaway reminder: it toggles exactly once.
2. `J`, then `o`, then type a word right away: the text stays in the new reminder.
3. Fast `J J J`, then `j`: you land in the list of the last folder.
4. `J`, then Return right away: you go to the list, with no rename.
5. Switch between Notes and Reminders a few times: NotesNav keeps working in both.

## Open decisions

- **`j`/`k` in the sidebar jump to the list.** That's built. Decide whether it feels right, or whether only `J`/`K` and hint picks should jump, with `j`/`k` simply moving within the sidebar.
- **`J`/`K` while typing.** They type capitals there, so the current answer is Esc first. The alternative is a modifier such as Ctrl-Shift-J/K that works everywhere. Check first that neither app uses it.
- **`J`/`K` with a hidden sidebar.** They currently do nothing. Alternative: show the sidebar first, as `1` does.

## Known limits worth fixing

- **Reminders column view:** you can't move through cards. Measured: the list is an AXList of columns, each column an AXList of AXGroup cards. Focusing a column's list works, but Down selects nothing. Next step: select a card with a click, then inspect how Reminders reports the selection (`AXSelected`, `AXSelectedChildren`, the focused element). Then `h`/`l` could move between columns.
- **Notes gallery view** (Quick Notes): hints don't label the cards. Return is used to open a note, which hasn't been checked by hand.
- **Focusing an empty note list** selects the first note, not the open one. That needs a title-free way to map the editor's note to its row.
- **Divider drag:** the border lags until the next key. Fix by observing the scroll areas' `AXResized`.
- **Input methods:** Esc passes through whenever an input method is selected, not only while composing.
- **Switcher order:** it sorts by name, which doesn't match a custom sidebar order. Reminders' list groups don't appear, because AppleScript doesn't expose them.
- **Hints** label at most 196 visible rows.
- **Hint clicks and overlapping windows:** a hint pick clicks the row's position on screen. A window of another app floating over that position gets the click. A check of the topmost window was left out, because it would refuse clicks for people who run screen-wide overlay tools.
- **Delete after Esc:** Delete is held back in the list after Esc until a navigation key. A mouse click on a row doesn't release it yet.
- **Focus on the window:** Reminders was once seen with focus on the window itself (`role=AXWindow`), where NotesNav passes every key. Not reproduced. If it comes back, let `1` / `2` work from there.
- **Stability:** Notes once stopped answering Accessibility calls (`AX error -25204`) until it was relaunched. The cause is unknown. Watch whether it comes back after fast key runs.

## Distribution

- **Notarization:** downloads need the `xattr` step, because the app isn't notarized. A paid Apple Developer ID would remove it. Pass it to `build-app.sh` as `SIGN_IDENTITY`, then add `notarytool` submission and stapling.
- **Download check:** the README's install command checks the signing certificate, and each release lists the zip's SHA-256. Neither helps if the GitHub account is compromised; only notarization does.
- **Signing key backup:** export "NotesNav Local Signing" as a `.p12` and keep it off this Mac (steps in docs/architecture.md).
- **Signing key risk (accepted):** any local process that can use the "NotesNav Local Signing" key through `codesign` could sign a binary that inherits NotesNav's permissions.

## Ideas from the original brief (deliberately not built)

From the MVP brief's out-of-scope list: pin, delete and move-to-folder for notes, fuzzy note search, a config file for the keymap, launch at login, and auto-update. The code is structured so they can be added: a profile entry, an `Action` case, a keymap row.
