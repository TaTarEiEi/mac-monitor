#!/bin/bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
APP_BUNDLE="$DIR/MacMonitor.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RES_DIR="$CONTENTS/Resources"

mkdir -p "$MACOS_DIR" "$RES_DIR"
cp "$DIR/Info.plist" "$CONTENTS/Info.plist"

ICON_SRC="/Users/goitnowproduction/.gemini/antigravity/brain/896f7a89-b661-45f0-8a03-cc977af2fdf8/macmonitor_icon_1798196800253.png"
if [ -f "$ICON_SRC" ]; then
    cp "$ICON_SRC" "$DIR/Assets/AppIcon.png" 2>/dev/null || (mkdir -p "$DIR/Assets" && cp "$ICON_SRC" "$DIR/Assets/AppIcon.png")
    ICONSET="$DIR/Assets/AppIcon.iconset"
    mkdir -p "$ICONSET"
    for sz in 16 32 128 256 512; do
        sips -s format png -z $sz $sz "$ICON_SRC" --out "$ICONSET/icon_${sz}x${sz}.png" >/dev/null
        sz2=$((sz * 2))
        sips -s format png -z $sz2 $sz2 "$ICON_SRC" --out "$ICONSET/icon_${sz}x${sz}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o "$RES_DIR/AppIcon.icns" || cp "$ICON_SRC" "$RES_DIR/AppIcon.png"
    rm -rf "$ICONSET"
fi

swiftc -O \
    -parse-as-library \
    -swift-version 5 \
    -framework Cocoa \
    -framework SwiftUI \
    -framework IOKit \
    -framework Carbon \
    -framework ServiceManagement \
    -o "$MACOS_DIR/MacMonitor" \
    "$DIR/Sources/SystemMonitorEngine.swift" \
    "$DIR/Sources/MonitorStore.swift" \
    "$DIR/Sources/OverlaySettings.swift" \
    "$DIR/Sources/OverlayHUDView.swift" \
    "$DIR/Sources/OverlaySettingsView.swift" \
    "$DIR/Sources/TimelineView.swift" \
    "$DIR/Sources/FeedbackView.swift" \
    "$DIR/Sources/GlobalHotkey.swift" \
    "$DIR/Sources/DashboardView.swift" \
    "$DIR/Sources/MacMonitorApp.swift"

codesign --force --deep --sign - "$APP_BUNDLE" 2>/dev/null || true
echo "Built: $APP_BUNDLE"
