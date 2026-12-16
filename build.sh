#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="TrackpadVolumeSlider"
APP_BUNDLE="$SCRIPT_DIR/${APP_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
BUILD_TMP="$SCRIPT_DIR/.build_tmp"

rm -rf "$BUILD_TMP" "$APP_BUNDLE"
mkdir -p "$BUILD_TMP" "$MACOS_DIR"

echo "1) Compiling C Multitouch bridge..."
clang -c \
    -target arm64-apple-macos13.0 \
    -O2 \
    -Wall -Wextra \
    -fobjc-arc \
    "$SCRIPT_DIR/Sources/MultitouchBridge.c" \
    -o "$BUILD_TMP/MultitouchBridge.o"

echo "2) Compiling Swift application..."
swiftc \
    -target arm64-apple-macos13.0 \
    -O \
    -swift-version 5 \
    -import-objc-header "$SCRIPT_DIR/Sources/MultitouchBridge.h" \
    "$BUILD_TMP/MultitouchBridge.o" \
    "$SCRIPT_DIR/Sources/VolumeController.swift" \
    "$SCRIPT_DIR/Sources/BrightnessController.swift" \
    "$SCRIPT_DIR/Sources/TimelineController.swift" \
    "$SCRIPT_DIR/Sources/HotKeyManager.swift" \
    "$SCRIPT_DIR/Sources/TrackpadManager.swift" \
    "$SCRIPT_DIR/Sources/VolumeHUDWindow.swift" \
    "$SCRIPT_DIR/Sources/TrackpadVisualizer.swift" \
    "$SCRIPT_DIR/Sources/AppDelegate.swift" \
    "$SCRIPT_DIR/Sources/main.swift" \
    -framework Cocoa \
    -framework CoreAudio \
    -framework AudioToolbox \
    -framework ApplicationServices \
    -framework Carbon \
    -o "$MACOS_DIR/$APP_NAME"

cp "$SCRIPT_DIR/Info.plist" "$CONTENTS_DIR/Info.plist"

echo "3) Ad-hoc signing app bundle..."
codesign --force --deep --sign - "$APP_BUNDLE"

rm -rf "$BUILD_TMP"
echo "✅ Built successfully: $APP_BUNDLE"
