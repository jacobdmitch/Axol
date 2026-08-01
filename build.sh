#!/bin/bash
# Build Axol into an .app bundle. Default target: ~/Applications/Axol.app
set -euo pipefail
cd "$(dirname "$0")"

APP="${1:-$HOME/Applications/Axol.app}"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
cp main.swift "$APP/Contents/Resources/main.swift"
swiftc -O main.swift -o "$APP/Contents/MacOS/Axol"
echo "Built $APP"
echo "Run: open \"$APP\""
