#!/bin/zsh
# Build Kimage, install it to /Applications and (re)launch it.
set -euo pipefail
cd "$(dirname "$0")"

APP=Kimage
swift build -c release -Xswiftc -module-cache-path -Xswiftc "$HOME/may/app/swift-module-cache"
BIN="$(swift build -c release --show-bin-path)/kimage"

STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT
BUNDLE="$STAGE_DIR/$APP.app"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"
cp "$BIN" "$BUNDLE/Contents/MacOS/kimage"
cp Resources/AppIcon.icns "$BUNDLE/Contents/Resources/AppIcon.icns"
cp Resources/Info.plist "$BUNDLE/Contents/Info.plist"
codesign --force --sign - "$BUNDLE" >/dev/null

if pgrep -x kimage >/dev/null; then
  osascript -e "quit app \"$APP\"" >/dev/null 2>&1 || true
  for _ in {1..20}; do pgrep -x kimage >/dev/null || break; sleep 0.2; done
  pkill -x kimage 2>/dev/null || true
fi

rm -rf "/Applications/$APP.app"
mv "$BUNDLE" /Applications/
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "/Applications/$APP.app"
open "/Applications/$APP.app"
echo "Installed /Applications/$APP.app"
