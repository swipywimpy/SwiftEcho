#!/bin/sh
# Builds EchoKit and copies SDL3 and Echo's Compose resources into the app. Run by the Xcode target.
set -eu

module="$(cd "$(dirname "$0")" && pwd)"
echo_commit=f3e1460ccd0d5bea25a48707282f55df04fd421b
cd "$module/../.."

# Xcode starts with a bare environment, so find JDK 21 and cargo ourselves.
for jdk in "${ECHO_JAVA_HOME:-}" \
    /opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home \
    "$(/usr/libexec/java_home -F -v 21 2>/dev/null || true)"; do
    if [ -n "$jdk" ] && [ -x "$jdk/bin/java" ]; then
        export JAVA_HOME="$jdk"
        break
    fi
done
if [ -z "${JAVA_HOME:-}" ]; then
    echo "error: JDK 21 not found. Run: brew install openjdk@21" >&2
    exit 1
fi
export PATH="/opt/homebrew/opt/rustup/bin:$HOME/.cargo/bin:/opt/homebrew/bin:$PATH"

sh "$module/prepare-sdl3.sh"

# Echo's libraries only have to be prepared once, which takes several minutes.
./gradlew --console=plain \
    :apps:macos:runtimeLoaderNativeBuildMacosArm64 \
    :apps:macos:macosArm64AggregateResources
/usr/bin/python3 "$module/link-framework.py"

frameworks="$module/build/xcode-frameworks/$CONFIGURATION"
mkdir -p "$frameworks"
rsync -a --delete "$module/build/open-framework/EchoKit.framework" "$frameworks/"

libraries="$TARGET_BUILD_DIR/$FRAMEWORKS_FOLDER_PATH"
mkdir -p "$libraries"
cp "$module/build/sdl3/lib/libSDL3.dylib" "$libraries/"
codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$libraries/libSDL3.dylib"
rsync -a --delete "$frameworks/EchoKit.framework" "$libraries/"
# Only its own names go. Extensions need the visible ones.
strip -S -x "$libraries/EchoKit.framework/Versions/A/EchoKit"
codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$libraries/EchoKit.framework"

# Everyone who gets the app also gets the licenses it comes under.
app_resources="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
mkdir -p "$app_resources"
cp LICENSE "$app_resources/LICENSE.txt"
cp "$module/build/sdl3/LICENSE.txt" "$app_resources/SDL3-LICENSE.txt"

cp "$module/build/open-framework/runtime-loader-host.properties" "$app_resources/"

resources="$app_resources/compose-resources"
mkdir -p "$resources"
rsync -a --delete \
    "$module/build/kotlin-multiplatform-resources/aggregated-resources/macosArm64/" "$resources/"

for required in values/strings.commonMain.cvr files/wasm/runtime.tsv; do
    if [ ! -s "$resources/composeResources/echo.client.generated.resources/$required" ]; then
        echo "error: Compose resources were not bundled: missing $required" >&2
        exit 1
    fi
done

# The commit the app shows in its sidebar, then the original Echo's newest commit in it and its version, which the
# About window adds. Building outside a Git checkout leaves the commits empty.
{
    git describe --always --abbrev=8 --exclude '*' --dirty=+ || echo
    # SwiftEcho's own commits all start here. Move this along when a newer Echo is merged.
    git rev-parse --short=8 --verify --quiet "$echo_commit^{commit}" || echo
    sed -n 's/^VERSION=//p' gradle.properties
} > "$app_resources/commit.txt" 2>/dev/null
