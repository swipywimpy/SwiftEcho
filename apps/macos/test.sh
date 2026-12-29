#!/bin/sh
# Runs the tests of the Kotlin code between Echo's engine and the app.
set -eu
module="$(cd "$(dirname "$0")" && pwd)"
sh "$module/prepare-sdl3.sh"
cd "$module/../.."
exec ./gradlew --console=plain :apps:macos:macosArm64Test
