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
STAGE="build/dmg"
DMG="build/AI-Duo-$VERSION.dmg"
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cp packaging/dmg-readme.txt "$STAGE/Якщо не відкривається · If it won't open.txt"
cp LICENSE "$STAGE/LICENSE.txt"
hdiutil create -quiet -volname "AI Duo" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
rm -rf "$STAGE"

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
