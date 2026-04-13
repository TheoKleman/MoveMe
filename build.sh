#!/bin/bash
set -e

PRODUCT_NAME="MoveMe"
BUILD_DIR=".build"
APP_BUNDLE="$BUILD_DIR/$PRODUCT_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

echo "Building $PRODUCT_NAME..."
swift build -c release 2>&1

EXECUTABLE=$(swift build -c release --show-bin-path)/$PRODUCT_NAME

echo "Creating app bundle..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS" "$RESOURCES"

# Copy executable
cp "$EXECUTABLE" "$MACOS/$PRODUCT_NAME"

# Copy Info.plist
cp "Resources/Info.plist" "$CONTENTS/Info.plist"

# Copy app icon
if [ -f "Resources/AppIcon.icns" ]; then
    cp "Resources/AppIcon.icns" "$RESOURCES/AppIcon.icns"
fi

# Reset TCC so macOS re-prompts for accessibility after signature change
tccutil reset Accessibility com.theokleman.MoveMe 2>/dev/null || true

echo ""
echo "✅ Built: $APP_BUNDLE"
