@file:OptIn(ExperimentalForeignApi::class, BetaInteropApi::class)

package dev.brahmkshatriya.echo.mac

import androidx.compose.material3.ColorScheme
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.ImageBitmapConfig
import androidx.compose.ui.graphics.colorspace.ColorSpace
import androidx.compose.ui.graphics.colorspace.ColorSpaces
import androidx.compose.ui.graphics.toArgb
import com.kmpalette.generatePalette
import dev.brahmkshatriya.echo.app.ui.components.fluidArtworkBounds
import dev.brahmkshatriya.echo.app.ui.components.fluidColorGrade
import dev.brahmkshatriya.echo.app.ui.components.fluidToneRange
import dev.brahmkshatriya.echo.app.ui.components.vibrantFluidColor
import dev.brahmkshatriya.echo.app.ui.player.artwork.artworkColorScheme
import dev.brahmkshatriya.echo.app.ui.player.artwork.echoColorScheme
import dev.brahmkshatriya.echo.app.ui.player.artwork.fluidArtworkColors
import kotlinx.cinterop.CPointer
import kotlinx.cinterop.BetaInteropApi
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.addressOf
import kotlinx.cinterop.usePinned
import platform.Foundation.NSData
import platform.Foundation.create
import platform.posix.memcpy

/** What Echo's player paints itself with for a cover. Colours are 0xAARRGGBB. */
data class EchoCoverColors(
    /** For the controls, in dark and in light surroundings. */
    val dark: Int,
    val light: Int,
    /** The whole background of the Colorful style. */
    val background: Int,
    val fluid: EchoFluidColors,
)

/** What the Shader style draws with. */
data class EchoFluidColors(
    /** The shader's three colours, the artwork's multiplier and offset, then the darkest and brightest tone. */
    val material: NSData,
    /** The blurred cover in rows of 0xAARRGGBB. Empty without a cover. */
    val artwork: NSData,
    val artworkWidth: Int,
    val artworkHeight: Int,
    /** Drawn over it at 40 %. */
    val scrim: Int,
)

/** Same steps as the client's PlayerArtworkStore. */
internal suspend fun coverColors(image: ImageBitmap): EchoCoverColors {
    val palette = image.generatePalette {
        maximumColorCount(64)
        clearFilters()
    }
    return coverColors(
        dark = palette.artworkColorScheme(dark = true),
        light = palette.artworkColorScheme(dark = false),
        artwork = image,
    )
}

/** Stands in while there is no cover. */
internal fun coverColors(seed: Int): EchoCoverColors =
    coverColors(Color(seed).echoColorScheme(dark = true), Color(seed).echoColorScheme(dark = false), artwork = null)

private fun coverColors(dark: ColorScheme, light: ColorScheme, artwork: ImageBitmap?) = EchoCoverColors(
    dark = dark.primary.toArgb(),
    light = light.primary.toArgb(),
    background = dark.primaryContainer.toArgb(),
    fluid = fluidColors(dark, artwork),
)

/** Same steps as the client's ShaderBG in dark mode. */
private fun fluidColors(scheme: ColorScheme, artwork: ImageBitmap?): EchoFluidColors {
    val cover = artwork?.let(::fluidArtwork)
    val text = scheme.onSurfaceVariant
    val palette = listOf(scheme.primaryContainer, scheme.secondaryContainer, scheme.tertiaryContainer)
        .map { it.vibrantFluidColor() }
    val grade = fluidColorGrade(
        fluidArtworkBounds(cover), scheme.primaryContainer, palette[0], palette[1], palette[2], text, dark = true,
    )
    val tones = fluidToneRange(text, dark = true)
    val material = (palette.map(grade::apply) + grade.multiplier + grade.offset)
        .flatMap { listOf(it.red, it.green, it.blue) } + tones.shadow + tones.highlight
    return EchoFluidColors(
        material = material.toFloatArray().usePinned { it.addressOf(0).toData(material.size * 4) },
        artwork = cover?.pixels?.usePinned { it.addressOf(0).toData(cover.pixels.size * 4) } ?: NSData(),
        artworkWidth = cover?.width ?: 0,
        artworkHeight = cover?.height ?: 0,
        scrim = scheme.surface.toArgb(),
    )
}

private fun fluidArtwork(image: ImageBitmap): PixelImage {
    val scale = minOf(FLUID_ARTWORK_SIZE.toFloat() / maxOf(image.width, image.height), 1f)
    val width = (image.width * scale).toInt().coerceAtLeast(1)
    val height = (image.height * scale).toInt().coerceAtLeast(1)
    val source = IntArray(image.width * image.height).also { image.readPixels(it) }
    // It gets blurred next, so the nearest pixels will do.
    val pixels = IntArray(width * height) { index ->
        source[(index / width) * image.height / height * image.width + (index % width) * image.width / width]
    }
    return PixelImage(fluidArtworkColors(width, height, pixels).dark, width, height)
}

private const val FLUID_ARTWORK_SIZE = 64

private fun CPointer<*>.toData(length: Int): NSData = NSData.create(bytes = this, length = length.toULong())

/**
 * Pixels Swift has already decoded, as 0xAARRGGBB in rows without padding. Compose can't decode images itself
 * here, because its graphics only start up together with a Compose window.
 */
internal class PixelImage(val pixels: IntArray, override val width: Int, override val height: Int) : ImageBitmap {
    constructor(data: NSData, width: Int, height: Int) : this(
        IntArray(width * height).also { pixels ->
            require(pixels.isNotEmpty() && data.length == pixels.size.toULong() * 4u) { "Unexpected image size" }
            pixels.usePinned { memcpy(it.addressOf(0), data.bytes, data.length) }
        },
        width, height,
    )

    override val colorSpace: ColorSpace get() = ColorSpaces.Srgb
    override val hasAlpha get() = true
    override val config get() = ImageBitmapConfig.Argb8888

    override fun readPixels(
        buffer: IntArray, startX: Int, startY: Int, width: Int, height: Int, bufferOffset: Int, stride: Int,
    ) {
        repeat(height) { row ->
            val start = (startY + row) * this.width + startX
            pixels.copyInto(buffer, bufferOffset + row * stride, start, start + width)
        }
    }

    override fun prepareToDraw() = Unit
}
