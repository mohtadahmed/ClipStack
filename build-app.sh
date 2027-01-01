#!/usr/bin/env bash
# Builds ClipStack.app into ./build. Pass --install to copy it to /Applications.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"

APP="build/ClipStack.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/ClipStack" "$APP/Contents/MacOS/ClipStack"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# Ad-hoc signature so macOS will run it and remember permissions.
codesign --force --sign - "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
    pkill -x ClipStack 2>/dev/null || true
    rm -rf /Applications/ClipStack.app
    cp -R "$APP" /Applications/
    echo "Installed to /Applications/ClipStack.app"
    open /Applications/ClipStack.app
fi
