#!/bin/bash
#
# Development build script — full kill / build / reinstall / relaunch cycle.
# Use this while iterating on MoveMe locally; for a clean install use ./build.sh.
#
set -e

BUNDLE_ID="io.github.theokleman.MoveMe"
INSTALLED="/Applications/MoveMe.app"

echo "Stopping running MoveMe..."
pkill -x MoveMe 2>/dev/null || true
sleep 1

bash build.sh

echo "Resetting Accessibility TCC entry (signature changed)..."
tccutil reset Accessibility "$BUNDLE_ID" 2>/dev/null || true

echo "Reinstalling to $INSTALLED..."
rm -rf "$INSTALLED"
cp -R .build/MoveMe.app "$INSTALLED"

echo "Launching..."
open "$INSTALLED"

echo ""
echo "✅ Dev cycle complete"
