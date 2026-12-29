plugins {
    alias(libs.plugins.kotlinMultiplatform)
    alias(libs.plugins.composeMultiplatform)
    alias(libs.plugins.composeNative)
    alias(libs.plugins.composeCompiler)
}

group = property("GROUP").toString()
version = property("VERSION").toString()

kotlin {
    // Only macosArm64 is built; the other desktop targets come with desktopNative().
    desktopNative()

    macosArm64 {
        binaries.framework {
            baseName = "EchoKit"
            isStatic = true
            binaryOption("bundleId", "dev.brahmkshatriya.echo.EchoKit")
        }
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
