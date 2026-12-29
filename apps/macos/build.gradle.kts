plugins {
    alias(libs.plugins.kotlinMultiplatform)
    alias(libs.plugins.composeMultiplatform)
    alias(libs.plugins.composeNative)
    alias(libs.plugins.composeCompiler)
    alias(libs.plugins.runtimeLoaderHost)
}

group = property("GROUP").toString()
version = property("VERSION").toString()

// Makes the engine's names visible to native extensions, which link-framework.py then puts in EchoKit.
// The lists are the ones of Echo's desktop app, and its resources library.
runtimeLoaderHost {
    openWorld.set(true)
    releaseMode.set(true)
    entryPoint.set("dev.brahmkshatriya.echo.mac.openHostMain")
    executableName.set("echokit-host")
    targetLinkerOptions.put("macosArm64", listOf("-lSDL3", "-L$projectDir/build/sdl3/lib"))
    openWorldExportLibraries.set(
        listOf(
            "stdlib",
            "org.jetbrains.kotlinx:kotlinx-coroutines-core",
            "org.jetbrains.kotlinx:kotlinx-serialization-core",
            "org.jetbrains.kotlinx:kotlinx-serialization-json",
            "org.jetbrains.kotlinx:kotlinx-io-core",
            "org.jetbrains.kotlinx:kotlinx-io-bytestring",
            "org.jetbrains.kotlinx:atomicfu",
            "io.ktor:ktor-client-core",
            "io.ktor:ktor-http",
            "io.ktor:ktor-utils",
            "io.ktor:ktor-io",
            "io.ktor:ktor-serialization",
            "io.ktor:ktor-events",
            "io.ktor:ktor-websockets",
            "io.ktor:ktor-websocket-serialization",
            "io.ktor:ktor-sse",
            "androidx.annotation:annotation",
            "androidx.collection:collection",
            "androidx.compose.runtime:*",
            "org.jetbrains.compose.runtime:*",
            "dev.brahmkshatriya.compose.runtime:*",
            "dev.brahmkshatriya.compose.ui:ui",
            "dev.brahmkshatriya.compose.ui:ui-graphics",
            "dev.brahmkshatriya.compose.ui:ui-text",
            "dev.brahmkshatriya.compose.ui:ui-unit",
            "dev.brahmkshatriya.compose.ui:ui-geometry",
            "dev.brahmkshatriya.compose.ui:ui-util",
            "dev.brahmkshatriya.compose.ui:ui-backhandler",
            "dev.brahmkshatriya.compose.foundation:*",
            "dev.brahmkshatriya.compose.animation:*",
            "dev.brahmkshatriya.compose.material3:material3",
            "dev.brahmkshatriya.compose.components:components-resources",
            "dev.brahmkshatriya.echo:lib",
            "dev.brahmkshatriya.runtimeloader:runtime-loader",
            "dev.brahmkshatriya.echo:client",
        ),
    )
    openWorldExportSymbolFilters.put(
        "dev.brahmkshatriya.echo:client",
        listOf(
            "dev.brahmkshatriya.echo.app.extensions.ComposableFeedItem",
            "dev.brahmkshatriya.echo.app.extensions.FeedItemScope",
            "dev.brahmkshatriya.echo.app.extensions.ScreenScope",
            "dev.brahmkshatriya.echo.app.extensions.EchoNavigator",
            "dev.brahmkshatriya.echo.app.extensions.ExtensionRoute",
            "dev.brahmkshatriya.echo.app.extensions.PlayerEngineScope",
            "dev.brahmkshatriya.echo.app.extensions.NativeEchoScope",
            "dev.brahmkshatriya.echo.app.extensions.NativeHostContext",
            "dev.brahmkshatriya.echo.app.extensions.NativeItemAction",
            "dev.brahmkshatriya.echo.app.extensions.NativeActionIcon",
            "dev.brahmkshatriya.echo.app.extensions.EchoHistoryReader",
            "dev.brahmkshatriya.echo.app.extensions.NativeExtension",
            "dev.brahmkshatriya.echo.app.extensions#nativeExtension",
            "dev.brahmkshatriya.echo.app.playback.",
        ),
    )
    openWorldExcludeSymbols.set(
        listOf(
            "androidx.compose.material3.internal.",
            "androidx.compose.material3.tokens.",
            "androidx.compose.runtime.tooling.",
            "androidx.compose.runtime.external.",
        ),
    )
}

kotlin {
    // Only macosArm64 is built; the other desktop targets come with desktopNative().
    desktopNative()

    macosArm64 {
        // Tests are programs of their own, so they need SDL3 too. test.sh gets it first.
        binaries.getTest("debug").linkerOpts("-L$projectDir/build/sdl3/lib", "-lSDL3", "-rpath", "$projectDir/build/sdl3/lib")
    }

    sourceSets {
        // The Compose Native plugin swaps JetBrains' Compose for Echo's fork only when a fork
        // dependency is declared in desktopNativeMain. Otherwise both get linked and clash.
        desktopNativeMain.dependencies {
            implementation(projects.client)
            implementation(projects.exts.kmplayer)
            implementation(projects.exts.offline)
            implementation(libs.compose.native.desktop)
        }
        macosArm64Test.dependencies {
            implementation(kotlin("test"))
        }
    }
}
