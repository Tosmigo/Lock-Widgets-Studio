#!/usr/bin/env bash
set -euo pipefail

# Remote Universal (arm64 + x86_64) Build, Release Packaging & Local Install Script
# - Runs ALL remote compilation strictly inside ONE isolated folder (`~/ulw_build_tmp`) on `$REMOTE_HOST`
# - Always deletes `~/ulw_build_tmp` on EXIT and touches NOTHING else on the remote host
# - Produces a Universal 2 macOS binary (Apple Silicon + Intel), installs ~/Applications/Lock Widgets Studio.app,
#   and outputs dist/Lock-Widgets-Studio-v<VERSION>-macOS-Universal.zip + dist/SHA256SUMS.txt

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
REMOTE_HOST="${STUDIO_HOST:-Studio}"
REMOTE_TMP="ulw_build_tmp"
BIN_NAME="UltrawideLockWidgets"

APP_DISPLAY_NAME="Lock Widgets Studio"
APP_VERSION="${APP_VERSION:-3.3.2}"
BUNDLE_ID="com.oscar.ultrawidelockwidgets"
INSTALL_DIR="$HOME/Applications"
APP_BUNDLE="$INSTALL_DIR/$APP_DISPLAY_NAME.app"
LAUNCH_AGENTS_DIR="$HOME/Library/LaunchAgents"
PLIST_PATH="$LAUNCH_AGENTS_DIR/$BUNDLE_ID.plist"
LOG_PATH="$HOME/Library/Logs/LockWidgetsStudio.log"
DIST_DIR="$PROJECT_DIR/dist"
UNIVERSAL_BIN="$DIST_DIR/UniversalBinary"
ZIP_NAME="Lock-Widgets-Studio-v${APP_VERSION}-macOS-Universal.zip"

cleanup_remote() {
    echo "==> Cleaning up $REMOTE_HOST:~/$REMOTE_TMP..."
    ssh -o BatchMode=yes "$REMOTE_HOST" "rm -rf ~/$REMOTE_TMP" 2>/dev/null || true
}
trap cleanup_remote EXIT

cd "$PROJECT_DIR"
mkdir -p "$DIST_DIR"

echo "==> Creating isolated temp folder ~/$REMOTE_TMP on $REMOTE_HOST..."
ssh -o BatchMode=yes "$REMOTE_HOST" "rm -rf ~/$REMOTE_TMP && mkdir -p ~/$REMOTE_TMP"

echo "==> Syncing Package.swift, Sources/, and Tests/ to $REMOTE_HOST:~/$REMOTE_TMP..."
rsync -az --delete \
    "$PROJECT_DIR/Package.swift" \
    "$PROJECT_DIR/Sources" \
    "$PROJECT_DIR/Tests" \
    "$REMOTE_HOST:~/$REMOTE_TMP/"

echo "==> Running unit tests on $REMOTE_HOST..."
ssh -o BatchMode=yes "$REMOTE_HOST" "cd ~/$REMOTE_TMP && swift test"

echo "==> Building Universal 2 (arm64 + x86_64, macOS 13.0+) release binary on $REMOTE_HOST..."
ssh -o BatchMode=yes "$REMOTE_HOST" "cd ~/$REMOTE_TMP && swift build -c release --arch arm64 && swift build -c release --arch x86_64 && ARM_BIN=\"\$(swift build -c release --arch arm64 --show-bin-path)/$BIN_NAME\" && X64_BIN=\"\$(swift build -c release --arch x86_64 --show-bin-path)/$BIN_NAME\" && lipo -create -output ~/$REMOTE_TMP/UniversalBinary \"\$ARM_BIN\" \"\$X64_BIN\" && lipo -info ~/$REMOTE_TMP/UniversalBinary"

echo "==> Fetching Universal binary from $REMOTE_HOST..."
scp -q "$REMOTE_HOST:~/$REMOTE_TMP/UniversalBinary" "$UNIVERSAL_BIN"
chmod +x "$UNIVERSAL_BIN"

cleanup_remote
trap - EXIT

echo "==> Verifying remote cleanup on $REMOTE_HOST..."
if ssh -o BatchMode=yes "$REMOTE_HOST" "test -e ~/$REMOTE_TMP"; then
    echo "ERROR: ~/$REMOTE_TMP still exists on $REMOTE_HOST!" >&2
    exit 1
else
    echo "Verified: ~/$REMOTE_TMP deleted cleanly on $REMOTE_HOST."
fi

echo "==> Verifying Universal binary architectures & macOS 13.0 minos..."
lipo -info "$UNIVERSAL_BIN"
file "$UNIVERSAL_BIN"
otool -l "$UNIVERSAL_BIN" | grep -A 3 LC_BUILD_VERSION | head -n 10 || true

echo "==> Stopping any running instance..."
launchctl bootout "gui/$(id -u)" "$PLIST_PATH" 2>/dev/null || true
pkill -f "Lock Widgets Studio" 2>/dev/null || true
sleep 0.5

echo "==> Creating '$APP_DISPLAY_NAME.app' v$APP_VERSION at $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources" "$LAUNCH_AGENTS_DIR" "$HOME/Library/Logs"
cp "$UNIVERSAL_BIN" "$APP_BUNDLE/Contents/MacOS/$APP_DISPLAY_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_DISPLAY_NAME"

[[ -f "$PROJECT_DIR/Resources/AppIcon.icns" ]] && cp "$PROJECT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
[[ -f "$PROJECT_DIR/Resources/Logo.png" ]] && cp "$PROJECT_DIR/Resources/Logo.png" "$APP_BUNDLE/Contents/Resources/Logo.png"

cat > "$APP_BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>$APP_DISPLAY_NAME</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_DISPLAY_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_DISPLAY_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$APP_VERSION</string>
    <key>CFBundleVersion</key>
    <string>$APP_VERSION</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>Lock Widgets Studio communicates with Spotify and Apple Music to display active tracks, album art colors, seek scrubbing, and playback controls.</string>
    <key>NSBluetoothAlwaysUsageDescription</key>
    <string>Lock Widgets Studio reads connected Bluetooth peripheral names and battery levels for the Deep Hardware widget.</string>
    <key>NSCalendarsUsageDescription</key>
    <string>Lock Widgets Studio displays your upcoming iCloud, Google, and Outlook events inside Calendar widgets.</string>
    <key>NSRemindersUsageDescription</key>
    <string>Lock Widgets Studio displays and lets you check off tasks in the Apple Reminders widget.</string>
    <key>NSFaceIDUsageDescription</key>
    <string>Lock Widgets Studio authenticates with Touch ID or your Mac password before disabling Privacy Mode.</string>
</dict>
</plist>
EOF

echo "==> Ad-hoc signing '$APP_BUNDLE'..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "==> Packaging GitHub Release archive $DIST_DIR/$ZIP_NAME + SHA256SUMS.txt..."
rm -f "$DIST_DIR/$ZIP_NAME" "$DIST_DIR/SHA256SUMS.txt" "$UNIVERSAL_BIN"
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$DIST_DIR/$ZIP_NAME"
(cd "$DIST_DIR" && shasum -a 256 "$ZIP_NAME" > SHA256SUMS.txt)
cat "$DIST_DIR/SHA256SUMS.txt"

echo "==> Installing LaunchAgent at $PLIST_PATH..."
cat > "$PLIST_PATH" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$BUNDLE_ID</string>
    <key>ProgramArguments</key>
    <array>
        <string>$APP_BUNDLE/Contents/MacOS/$APP_DISPLAY_NAME</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <dict>
        <key>SuccessfulExit</key>
        <false/>
    </dict>
    <key>ProcessType</key>
    <string>Interactive</string>
    <key>StandardOutPath</key>
    <string>$LOG_PATH</string>
    <key>StandardErrorPath</key>
    <string>$LOG_PATH</string>
</dict>
</plist>
EOF

echo "==> Loading LaunchAgent..."
launchctl bootstrap "gui/$(id -u)" "$PLIST_PATH"
sleep 1.5

echo "==> Live process & log:"
pgrep -fl "Lock Widgets Studio" || true
tail -n 25 "$LOG_PATH" 2>/dev/null || true
