#!/bin/bash
# Compila o app da barra de menus e instala em ~/Applications/Claude Orq.app
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP="dist/Claude Orq.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/ClaudeOrqBar "$APP/Contents/MacOS/ClaudeOrqBar"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.claude-orq.menubar</string>
  <key>CFBundleName</key><string>Claude Orq</string>
  <key>CFBundleDisplayName</key><string>Claude Orq</string>
  <key>CFBundleExecutable</key><string>ClaudeOrqBar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.2.0</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$APP" >/dev/null
mkdir -p "$HOME/Applications"
pkill -x ClaudeOrqBar 2>/dev/null || true
rm -rf "$HOME/Applications/Claude Orq.app"
cp -R "$APP" "$HOME/Applications/"
echo "instalado em ~/Applications/Claude Orq.app"
