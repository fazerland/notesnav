#!/bin/sh
# Builds NotesNav.app, replaces the copy in /Applications, and starts it.
# With a stable signing identity (scripts/make-signing-identity.sh) the permissions carry over, so this is the whole loop.
set -eu
cd "$(dirname "$0")/.."
scripts/build-app.sh
osascript -e 'tell application id "dev.notesnav.NotesNav" to quit' 2>/dev/null || true
# Wait for the old copy to exit, so open starts the new binary (up to 5 s).
i=0
while pgrep -f "/Applications/NotesNav.app/Contents/MacOS/notesnav" >/dev/null && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
rm -rf /Applications/NotesNav.app
ditto dist/NotesNav.app /Applications/NotesNav.app
open /Applications/NotesNav.app
echo "Installed and started /Applications/NotesNav.app"
