#!/usr/bin/env bash
set -euo pipefail

# Local Build & Install Script for Lock Widgets Studio (macOS 13.0+)
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DISPLAY_NAME="Lock Widgets Studio"
BIN_NAME="UltrawideLockWidgets"
APP_VERSION="${APP_VERSION:-3.3.1}"
BUNDLE_ID="com.oscar.ultrawidelockwidgets"
INSTALL_DIR="$HOME/Applications"
APP_BUNDLE="$INSTALL_DIR/$APP_DISPLAY_NAME.app"
LAUNCH_AGENTS_DIR="$HOME/Library/LaunchAgents"
PLIST_PATH="$LAUNCH_AGENTS_DIR/$BUNDLE_ID.plist"
LOG_PATH="$HOME/Library/Logs/LockWidgetsStudio.log"

cd "$PROJECT_DIR"

SCRATCH_PATH="${TMPDIR:-/tmp}/lock-widgets-studio-build"

echo "==> Running unit tests..."
swift test --scratch-path "$SCRATCH_PATH"

echo "==> Building $APP_DISPLAY_NAME v$APP_VERSION (release)..."
swift build -c release --scratch-path "$SCRATCH_PATH"

BIN_PATH="$(swift build -c release --scratch-path "$SCRATCH_PATH" --show-bin-path)/$BIN_NAME"
if [[ ! -x "$BIN_PATH" ]]; then
    echo "ERROR: Built binary not found at $BIN_PATH" >&2
    exit 1
fi

echo "==> Stopping any running instance..."
launchctl bootout "gui/$(id -u)" "$PLIST_PATH" 2>/dev/null || true
pkill -f "Lock Widgets Studio" 2>/dev/null || true
sleep 0.4

echo "==> Creating app bundle at $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources" "$LAUNCH_AGENTS_DIR" "$HOME/Library/Logs"
cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_DISPLAY_NAME"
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
sleep 1.2

echo "==> Live process & log:"
pgrep -fl "Lock Widgets Studio" || true
tail -n 25 "$LOG_PATH" 2>/dev/null || true
