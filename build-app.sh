#!/bin/sh
set -eu
cd "$(dirname "$0")"
swift build -c release
binary_dir=$(swift build -c release --show-bin-path)
app="dist/MyPluginManager.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary_dir/MyPluginManager" "$app/Contents/MacOS/"
cp Sources/MyPluginManager/Resources/catalog.json "$app/Contents/Resources/"
cp Packaging/AppIcon.icns "$app/Contents/Resources/"
cp Info.plist "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
