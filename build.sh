#!/bin/sh
# Builds "build/AI Duo.app". Needs Xcode Command Line Tools (xcode-select --install).
set -e
cd "$(dirname "$0")"

APP="build/AI Duo.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# Built for macOS 11 and later on this Mac's own processor. Without the target the app would only
# open on the macOS version it was built on (or newer).
swiftc -O -swift-version 5 \
  -target "$(uname -m)-apple-macos11" \
  -import-objc-header Sources/Bridge.h \
  Sources/*.swift \
  -framework Cocoa -framework Network \
  -o "$APP/Contents/MacOS/TouchPets"

cp Resources/texts.txt Resources/texts-en.txt Resources/hook.sh Resources/codex-hook.sh "$APP/Contents/Resources/"
cp -R Resources/characters Resources/brand Resources/sounds "$APP/Contents/Resources/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp LICENSE "$APP/Contents/Resources/LICENSE.txt"   # the licence travels with the app

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>com.touchpets.app</string>
  <key>CFBundleName</key><string>AI Duo</string>
  <key>CFBundleDisplayName</key><string>AI Duo</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleExecutable</key><string>TouchPets</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.2.10</string>
  <key>CFBundleVersion</key><string>12</string>
  <key>LSMinimumSystemVersion</key><string>11.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Signing. With the AI Duo signing key on this Mac (made once, kept outside the project), every
# version carries the same signature, so macOS keeps permissions such as Accessibility across
# updates. Without it (someone else building, Homebrew) the app gets a plain local signature.
SIGN_DIR="$HOME/Library/Application Support/AI Duo Signing"
if [ -f "$SIGN_DIR/signing.keychain-db" ] && [ -f "$SIGN_DIR/keychain-password" ]; then
  security unlock-keychain -p "$(cat "$SIGN_DIR/keychain-password")" "$SIGN_DIR/signing.keychain-db"
  codesign --force --keychain "$SIGN_DIR/signing.keychain-db" --sign "AI Duo Signing" "$APP"
else
  codesign --force --sign - "$APP"
fi
echo "Built: $APP"

