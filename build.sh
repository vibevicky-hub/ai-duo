#!/bin/sh
# Builds "build/AI Duo.app". Needs Xcode Command Line Tools (xcode-select --install).
set -e
cd "$(dirname "$0")"

APP="build/AI Duo.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -O -swift-version 5 \
  -import-objc-header Sources/Bridge.h \
  Sources/*.swift \
  -framework Cocoa -framework Network \
  -o "$APP/Contents/MacOS/TouchPets"

cp Resources/texts.txt Resources/texts-en.txt Resources/hook.sh "$APP/Contents/Resources/"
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
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>11.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
echo "Built: $APP"

