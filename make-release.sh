#!/bin/sh
# Makes everything for a new AI Duo release on GitHub:
#   build/AI-Duo-<version>.dmg        the app to download (Releases → Assets)
#   build/ai-duo-<version>.tar.gz     the source code, used by the Homebrew recipe
#   packaging/ai-duo.rb               the Homebrew recipe, updated for this version
# Usage: ./make-release.sh            (the version comes from build.sh)
set -e
cd "$(dirname "$0")"

./build.sh
APP="build/AI Duo.app"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")

# 1. Disk image: the app plus a shortcut to Applications, so installing is one drag.
DMG="build/AI-Duo-$VERSION.dmg"
rm -f "$DMG"
if python3 -c "import dmgbuild" 2>/dev/null; then
  # The classic window: AI Duo on the left, an arrow, Applications on the right
  # (packaging/dmg-settings.py; the picture comes from tools/make-dmg-background.swift).
  # dmgbuild is installed once with:  pip3 install --user dmgbuild
  python3 -m dmgbuild -s packaging/dmg-settings.py \
    -D app="$APP" -D license=LICENSE -D icon=Resources/AppIcon.icns \
    -D background=packaging/dmg-background.png "AI Duo" "$DMG"
else
  # Without dmgbuild: a plain window with the same things in it.
  echo "dmgbuild not found, making a plain disk image (pip3 install --user dmgbuild for the arranged window)"
  STAGE="build/dmg"
  rm -rf "$STAGE"
  mkdir -p "$STAGE"
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/Applications"
  cp packaging/dmg-readme.txt "$STAGE/Якщо не відкривається · If it won't open.txt"
  cp LICENSE "$STAGE/LICENSE.txt"
  hdiutil create -quiet -volname "AI Duo" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
  rm -rf "$STAGE"
fi

# 2. Source code archive for Homebrew (everything needed to build, nothing built).
SRC="ai-duo-$VERSION"
TAR="build/$SRC.tar.gz"
rm -rf "build/$SRC" "$TAR"
mkdir -p "build/$SRC"
cp -R Sources Resources tools docs build.sh README.md "build/$SRC/"
cp LICENSE "build/$SRC/"
COPYFILE_DISABLE=1 tar -czf "$TAR" -C build "$SRC"
rm -rf "build/$SRC"
SHA=$(shasum -a 256 "$TAR" | cut -d' ' -f1)

# 3. Homebrew recipe: point it at this version.
sed -i '' \
  -e "s|releases/download/v[^/]*/ai-duo-[^\"]*\.tar\.gz|releases/download/v$VERSION/$SRC.tar.gz|" \
  -e "s|sha256 \"[0-9a-f]*\"|sha256 \"$SHA\"|" \
  packaging/ai-duo.rb

echo
echo "Version $VERSION is ready:"
echo "  $DMG"
echo "  $TAR   (sha256 $SHA)"
echo "  packaging/ai-duo.rb"
echo "On GitHub: Releases → Draft a new release → tag v$VERSION → attach both files above."
echo "Then copy packaging/ai-duo.rb into the homebrew-tap repo (Formula/ai-duo.rb)."
