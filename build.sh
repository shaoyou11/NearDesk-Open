#!/bin/bash
set -eu
cd "$(dirname "$0")"
version=${NEARDESK_MAC_VERSION:-$(cat VERSION)}
a="NearDesk.app/Contents"
mkdir -p "$a/MacOS"
cat > "$a/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.example.NearDesk</string>
<key>CFBundleExecutable</key><string>NearDesk</string>
<key>CFBundleName</key><string>NearDesk</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>${version}</string>
<key>CFBundleIconFile</key><string>NearDesk.icns</string>
<key>CFBundleVersion</key><string>${version}</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
xcrun swiftc -O -whole-module-optimization Link/Desk.swift Mac/Journal.swift Mac/Controls.swift Mac/ScreenNotice.swift Mac/Bark.swift Mac/WorkHours.swift Mac/Unlock.swift Mac/UnlockSettings.swift Mac/Serial.swift Mac/App.swift Mac/Presence.swift Mac/SignalTrace.swift Mac/Preferences.swift Mac/Settings.swift Mac/Display.swift Mac/Layout.swift Mac/Accessories/*.swift -o "$a/MacOS/NearDesk"
mkdir -p "$a/Resources"
xcrun actool Mac/Artwork.xcassets --platform macosx --minimum-deployment-target 15.0 --compile "$a/Resources"
xcrun swift tools/icon.swift
iconutil --convert icns private/NearDesk.iconset -o "$a/Resources/NearDesk.icns"
codesign --force --options runtime -s "${NEARDESK_SIGN_ID:--}" "NearDesk.app"
codesign --verify --strict "NearDesk.app"
