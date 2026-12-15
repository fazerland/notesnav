#!/bin/sh
# Builds dist/NotesNav.app from the Swift package and signs it.
# Signs with a stable identity so macOS keeps the Accessibility and Automation grants across rebuilds:
# "NotesNav Local Signing" if present (see scripts/make-signing-identity.sh), or the identity named in
# SIGN_IDENTITY. It never picks another identity from the keychain by itself: that could sign a release
# with an unrelated certificate. Without either it signs ad hoc, and every rebuild needs the grants again.
set -eu
cd "$(dirname "$0")/.."

BUNDLE_ID="dev.notesnav.NotesNav"
VERSION="0.2.2"
APP="dist/NotesNav.app"

# Universal binary: Apple silicon and Intel. Deployment target macOS 14 (Package.swift).
ARCHS="--arch arm64 --arch x86_64"
swift build -c release $ARCHS
BIN="$(swift build -c release $ARCHS --show-bin-path)/notesnav"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/notesnav"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"  # made by scripts/make-icon.swift

# Accessibility has no Info.plist usage-description key; NotesNav explains the permission in an alert instead.
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>notesnav</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleName</key><string>NotesNav</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSAppleEventsUsageDescription</key><string>NotesNav reads your Notes folders and Reminders lists, and opens the one you pick in the switcher (Cmd-K).</string>
</dict>
</plist>
PLIST

# The self-signed identity is untrusted (CSSMERR_TP_NOT_TRUSTED), so it is looked up without -v; codesign accepts it.
LOCAL_ID="NotesNav Local Signing"
IDENTITY="${SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ] && security find-identity -p codesigning | grep -q "\"$LOCAL_ID\""; then
    IDENTITY="$LOCAL_ID"
fi
# The hardened runtime (also for ad hoc builds: it blocks library injection into an app that holds Accessibility)
# blocks Apple events unless this entitlement is present (folder switcher).
ENT="$(mktemp)"
trap 'rm -f "$ENT"' EXIT
printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' \
    '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">' \
    '<plist version="1.0"><dict><key>com.apple.security.automation.apple-events</key><true/></dict></plist>' > "$ENT"
codesign --force --options runtime --entitlements "$ENT" --sign "${IDENTITY:--}" "$APP"
if [ -n "$IDENTITY" ]; then
    echo "Signed with: $IDENTITY"
else
    echo "No signing identity found: signed ad hoc. Run scripts/make-signing-identity.sh once to keep grants across rebuilds."
    echo "After every rebuild, remove NotesNav from System Settings > Privacy & Security > Accessibility and grant it again."
fi
echo "Built $APP"
