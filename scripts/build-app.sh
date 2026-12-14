#!/bin/sh
# Builds dist/NotesNav.app from the Swift package and signs it.
# Signs with the first code-signing identity in the keychain, so the Accessibility grant survives rebuilds.
# Without one it signs ad hoc, and macOS treats every rebuild as a new app: re-grant Accessibility after each build.
set -eu
cd "$(dirname "$0")/.."

BUNDLE_ID="dev.notesnav.NotesNav"
VERSION="0.1.0"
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
    <key>NSAppleEventsUsageDescription</key><string>NotesNav reads your Notes folder list and opens the folder you pick in the folder switcher (Cmd-K).</string>
</dict>
</plist>
PLIST

IDENTITY="$(security find-identity -v -p codesigning | awk -F'"' '/"/ { print $2; exit }')"
if [ -n "$IDENTITY" ]; then
    # The hardened runtime blocks Apple events unless this entitlement is present (folder switcher).
    ENT="$(mktemp)"
    printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' \
        '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">' \
        '<plist version="1.0"><dict><key>com.apple.security.automation.apple-events</key><true/></dict></plist>' > "$ENT"
    codesign --force --options runtime --entitlements "$ENT" --sign "$IDENTITY" "$APP"
    rm -f "$ENT"
    echo "Signed with: $IDENTITY"
else
    codesign --force --sign - "$APP"
    echo "No signing identity found: signed ad hoc."
    echo "After every rebuild, remove NotesNav from System Settings > Privacy & Security > Accessibility and grant it again."
fi
echo "Built $APP"
