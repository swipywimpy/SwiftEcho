#!/bin/sh
# Builds EchoKit and copies Echo's Compose resources into the app. Run by the Xcode target.
set -eu

module="$(cd "$(dirname "$0")" && pwd)"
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

case "$CONFIGURATION" in
    Release*) variant=Release ;;
    *) variant=Debug ;;
esac
lower="$(printf '%s' "$variant" | tr '[:upper:]' '[:lower:]')"

./gradlew --console=plain \
    ":apps:macos:link${variant}FrameworkMacosArm64" \
    :apps:macos:macosArm64AggregateResources

frameworks="$module/build/xcode-frameworks/$CONFIGURATION"
mkdir -p "$frameworks"
rsync -a --delete \
    "$module/build/bin/macosArm64/${lower}Framework/EchoKit.framework" "$frameworks/"

resources="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/compose-resources"
mkdir -p "$resources"
rsync -a --delete \
    "$module/build/kotlin-multiplatform-resources/aggregated-resources/macosArm64/" "$resources/"

for required in values/strings.commonMain.cvr files/wasm/runtime.tsv; do
    if [ ! -s "$resources/composeResources/echo.client.generated.resources/$required" ]; then
        echo "error: Compose resources were not bundled: missing $required" >&2
        exit 1
    fi
done

# The commit the app shows in its sidebar, then the original Echo's newest commit in it, which the About window adds.
# Building outside a Git checkout leaves them empty.
{
    git describe --always --abbrev=8 --exclude '*' --dirty=+ || echo
    base=$(git merge-base HEAD origin/compose) && git rev-parse --short=8 "$base"
} > "$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/commit.txt" 2>/dev/null || true
