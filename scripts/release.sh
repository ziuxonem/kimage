#!/bin/bash
# Builds a universal (Apple silicon + Intel) Kimage.app for a GitHub release and zips it to
# .build/dist/Kimage-<version>.zip. The version comes from Resources/Info.plist.
# The app is signed ad hoc.
set -euo pipefail
cd "$(dirname "$0")/.."
CACHE="$HOME/may/app/swift-module-cache"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)

for arch in arm64 x86_64; do
    swift build -c release --triple "$arch-apple-macosx13.0" -Xswiftc -module-cache-path -Xswiftc "$CACHE"
done

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/Kimage.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create .build/arm64-apple-macosx/release/kimage .build/x86_64-apple-macosx/release/kimage \
     -output "$APP/Contents/MacOS/kimage"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP"

mkdir -p .build/dist
ZIP=".build/dist/Kimage-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --norsrc --noextattr --noacl --keepParent "$APP" "$ZIP"
echo "Built $ZIP ($(lipo -archs "$APP/Contents/MacOS/kimage"))"
