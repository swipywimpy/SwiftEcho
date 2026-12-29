#!/bin/sh
# Gets the SDL project's own build of SDL3, which runs on older versions of macOS than Homebrew's does, and makes
# build/sdl3/lib/libSDL3.dylib from it. The app carries that file, so nobody has to install SDL3.
set -eu

version=3.4.12
checksum=c77d36d9393bb5481e38d222b75a1a63ab16274457b3d18c63fef90aaf5fc93b

folder="$(cd "$(dirname "$0")" && pwd)/build/sdl3"
image="$folder/SDL3-$version.dmg"
library="$folder/lib/libSDL3.dylib"
[ -f "$library" ] && [ "$(cat "$folder/version" 2>/dev/null)" = "$version" ] && exit 0

mkdir -p "$folder/lib"
if [ ! -f "$image" ]; then
    curl --fail --silent --show-error --location --output "$image.part" \
        "https://github.com/libsdl-org/SDL/releases/download/release-$version/SDL3-$version.dmg"
    mv "$image.part" "$image"
fi
if ! echo "$checksum  $image" | shasum -a 256 --check --status; then
    echo "error: $image is not the file SDL published. Delete it and build again." >&2
    exit 1
fi

mount="$(mktemp -d)"
trap 'hdiutil detach -quiet "$mount" || true; rmdir "$mount" || true' EXIT
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$mount" "$image"
lipo "$mount/SDL3.xcframework/macos-arm64_x86_64/SDL3.framework/Versions/A/SDL3" -thin arm64 -output "$library"
cp "$mount/LICENSE.txt" "$folder/LICENSE.txt"
install_name_tool -id @rpath/libSDL3.dylib "$library" 2>/dev/null
codesign --force --sign - "$library" 2>/dev/null
echo "$version" > "$folder/version"
