#!/usr/bin/python3
"""Links EchoKit so that native extensions can use the engine inside it.

Runtime Loader prepares every Kotlin library with its names visible, but on a Mac it only links programs, and
the linker then drops whatever the program itself does not call. A dynamic framework keeps all of it.

Leaves three files in build/open-framework: EchoKit.framework, host-sdk.properties to build extensions against, and
runtime-loader-host.properties, which goes into the app and says which extensions fit it.
"""
import hashlib
import os
import subprocess
import sys

module = os.path.dirname(os.path.abspath(__file__))
project = os.path.dirname(os.path.dirname(module))
prepared = f"{module}/build/runtime-loader/macosArm64"
output = f"{module}/build/open-framework"
# Extensions cannot use these, so changing them leaves existing extensions working.
APP_ONLY = {
    "dev.brahmkshatriya.echo:macos",
    "dev.brahmkshatriya.echo.extensions:kmplayer",
    "dev.brahmkshatriya.echo.extensions:offline",
}


def read_properties(path):
    with open(path) as file:
        lines = (line.rstrip("\n") for line in file if "=" in line and not line.startswith("#"))
        return {key: value.replace("\\", "") for key, value in (line.split("=", 1) for line in lines)}


def digest(path):
    if path.startswith(f"{project}/"):
        # Compiled files name the folder they were made in, so go by the source, which is the same on every Mac.
        path = path.split("/build/")[0] + "/src"
    files = [path] if os.path.isfile(path) else sorted(
        os.path.join(folder, name) for folder, _, names in os.walk(path) for name in names if name[0] != "."
    )
    result = hashlib.sha256()
    for name in files:
        result.update(os.path.relpath(name, path).encode())
        with open(name, "rb") as file:
            result.update(file.read())
    return result.hexdigest()


sdk = read_properties(f"{prepared}/out/host-sdk.properties")
libraries = [(sdk[f"order.{i}"], sdk[f"klib.{i}"]) for i in range(int(sdk["orderCount"]))]
app = dict(libraries)["dev.brahmkshatriya.echo:macos"]

arguments = [
    "-g", "-nostdlib", "-no-default-libs", "-produce", "framework", "-target", "macos_arm64",
    "-Xmulti-platform", "-Xpre-link-caches=disable", f"-Xinclude={app}", "-module-name", "EchoKit",
    "-Xbinary=bundleId=dev.brahmkshatriya.echo.EchoKit", "-output", f"{output}/EchoKit.framework",
    "-linker-option", "-lSDL3", "-linker-option", f"-L{module}/build/sdl3/lib",
]
for name, path in libraries:
    if path != app:
        arguments += ["-library", path]
    cache = f"{prepared}/work/hybrid-cache/{name}-cache"
    if os.path.isdir(cache):
        arguments.append(f"-Xcached-library={path},{cache}")

os.makedirs(output, exist_ok=True)
with open(f"{output}/arguments", "w") as file:
    file.write("\n".join(f'"{argument}"' for argument in arguments))
link = subprocess.run(
    [f"{sdk['konanHome']}/bin/konanc", f"@{output}/arguments"],
    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
)
if link.returncode:
    # Echo's libraries name a newer macOS than Kotlin's default, a hundred times over.
    sys.exit("\n".join(line for line in link.stdout.splitlines() if "ld: warning" not in line))

parts = [sdk["kotlinVersion"]] + [f"{name} {digest(path)}" for name, path in libraries if name not in APP_ONLY]
stamp = hashlib.sha256("\n".join(parts).encode()).hexdigest()
for name in ("host-sdk.properties", "runtime-loader-host.properties"):
    with open(f"{prepared}/out/{name}") as file:
        text = file.read().replace(sdk["hostAbi"], stamp).replace(sdk["dependencyFingerprint"], stamp)
    with open(f"{output}/{name}", "w") as file:
        file.write(text)
