#!/bin/zsh
set -euo pipefail

project_dir="${0:A:h:h}"
cd "$project_dir"

swift build -c release
binary_dir="$(swift build -c release --show-bin-path)"
app_dir="$project_dir/build/Horus.app"
mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources"
cp "$binary_dir/Horus" "$app_dir/Contents/MacOS/Horus"
cp "$project_dir/Resources/Info.plist" "$app_dir/Contents/Info.plist"
cp "$project_dir/Resources/Brand/horus-logo.png" "$app_dir/Contents/Resources/HorusLogo.png"
swift "$project_dir/scripts/make-icon.swift" "$project_dir/build"
iconutil -c icns "$project_dir/build/AppIcon.iconset" -o "$app_dir/Contents/Resources/AppIcon.icns"
codesign --force --sign - --identifier app.webcam.studio "$app_dir"
codesign --verify --deep --strict "$app_dir"
print "App built: $app_dir"
