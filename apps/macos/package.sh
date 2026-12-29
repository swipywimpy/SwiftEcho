#!/bin/sh
# Makes build/release/SwiftEcho-<commit>.dmg, ready to attach to a GitHub release. Its tag has to be
# swiftecho-<commit>, which is what the app's update check goes by.
#
# The app gets a signature without a name. An Apple Development certificate would put its owner's email address in
# every copy, and other Macs do not trust it anyway.
set -eu

module="$(cd "$(dirname "$0")" && pwd)"
cd "$module"
if [ -n "$(git status --porcelain)" ]; then
    echo "error: Commit your changes first, so the app can show which commit it was made from." >&2
    exit 1
fi

release="$module/build/release"
xcodebuild -quiet -project EchoMac.xcodeproj -scheme EchoMac -configuration Release \
    -derivedDataPath "$release/DerivedData" CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build

contents="$release/image"
rm -rf "$contents"
mkdir -p "$contents"
app="$contents/SwiftEcho.app"
ditto "$release/DerivedData/Build/Products/Release/SwiftEcho.app" "$app"
# Leaves out the debugging information, which lists files on this Mac.
strip -S "$app/Contents/MacOS/SwiftEcho" 2>/dev/null
codesign --force --sign - "$app/Contents/Frameworks/libSDL3.dylib"
codesign --force --sign - "$app/Contents/Frameworks/EchoKit.framework"
codesign --force --sign - "$app"

codesign --verify --deep --strict "$app"
for binary in "$app/Contents/MacOS/SwiftEcho" "$app/Contents/Frameworks/libSDL3.dylib" \
    "$app/Contents/Frameworks/EchoKit.framework/EchoKit"; do
    if otool -L "$binary" | tail -n +2 | grep -vE '^[[:space:]]+(/usr/lib/|/System/|@rpath/(libSDL3|EchoKit))'; then
        echo "error: $binary needs the libraries above, which other Macs do not have." >&2
        exit 1
    fi
done
if codesign -dvv "$app" 2>&1 | grep '^Authority='; then
    echo "error: The app is signed with a personal certificate." >&2
    exit 1
fi

version="$(head -1 "$app/Contents/Resources/commit.txt")"
image="$release/SwiftEcho-$version.dmg"
ln -s /Applications "$contents/Applications"
rm -f "$image"
hdiutil create -quiet -volname SwiftEcho -srcfolder "$contents" -format ULFO "$image"
rm -rf "$contents"
echo "$image"
shasum -a 256 "$image"
