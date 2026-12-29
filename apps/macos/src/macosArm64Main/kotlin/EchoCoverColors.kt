@file:OptIn(ExperimentalForeignApi::class)

package dev.brahmkshatriya.echo.mac

import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.ImageBitmapConfig
import androidx.compose.ui.graphics.colorspace.ColorSpace
import androidx.compose.ui.graphics.colorspace.ColorSpaces
import androidx.compose.ui.graphics.toArgb
import com.kmpalette.generatePalette
import dev.brahmkshatriya.echo.app.ui.player.artwork.artworkColorScheme
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.addressOf
import kotlinx.cinterop.usePinned
import platform.Foundation.NSData
import platform.posix.memcpy

/** What Echo's player paints its controls with for a cover, as 0xAARRGGBB. */
data class EchoCoverColors(val dark: Int, val light: Int)

/** Same steps as the client's PlayerArtworkStore. */
internal suspend fun coverColors(image: ImageBitmap): EchoCoverColors {
    val palette = image.generatePalette {
        maximumColorCount(64)
        clearFilters()
    }
    return EchoCoverColors(
        dark = palette.artworkColorScheme(dark = true).primary.toArgb(),
        light = palette.artworkColorScheme(dark = false).primary.toArgb(),
    )
}

/**
 * Pixels Swift has already decoded, as 0xAARRGGBB in rows without padding. Compose can't decode images itself
 * here, because its graphics only start up together with a Compose window.
 */
internal class PixelImage(data: NSData, override val width: Int, override val height: Int) : ImageBitmap {
    private val pixels = IntArray(width * height).also { pixels ->
        require(pixels.isNotEmpty() && data.length == pixels.size.toULong() * 4u) { "Unexpected image size" }
        pixels.usePinned { memcpy(it.addressOf(0), data.bytes, data.length) }
    }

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
