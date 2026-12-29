@file:OptIn(InternalComposeUiApi::class, ExperimentalComposeUiApi::class)

package dev.brahmkshatriya.echo.mac

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.InternalComposeUiApi
import androidx.compose.ui.LocalSystemTheme
import androidx.compose.ui.Modifier
import androidx.compose.ui.SystemTheme
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asComposeCanvas
import androidx.compose.ui.input.pointer.PointerButton
import androidx.compose.ui.input.pointer.PointerButtons
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.FrameRecomposer
import androidx.compose.ui.platform.registerSkikoComposeImplementation
import androidx.compose.ui.scene.CanvasLayersComposeScene
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntSize
import androidx.lifecycle.ViewModelStore
import androidx.lifecycle.ViewModelStoreOwner
import androidx.lifecycle.viewmodel.compose.LocalViewModelStoreOwner
import dev.brahmkshatriya.echo.app.extensions.EchoAppRuntime
import dev.brahmkshatriya.echo.app.extensions.ComposableFeedItem
import dev.brahmkshatriya.echo.app.extensions.FeedItemScope
import dev.brahmkshatriya.echo.app.extensions.LocalExtensionComponent
import dev.brahmkshatriya.echo.app.settings.AppSettingsSnapshot
import dev.brahmkshatriya.echo.app.settings.AppThemeSeedSource
import dev.brahmkshatriya.echo.app.ui.LocalPlaybackComponent
import dev.brahmkshatriya.echo.app.ui.theme.EchoTheme
import dev.brahmkshatriya.echo.app.ui.theme.LocalCustomTheme
import dev.brahmkshatriya.echo.app.ui.theme.generateThemeColorScheme
import dev.brahmkshatriya.echo.models.FeedRef
import dev.brahmkshatriya.echo.models.MediaItem
import dev.brahmkshatriya.echo.models.Track
import kotlinx.cinterop.COpaquePointer
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.coroutines.CoroutineScope
import org.jetbrains.skia.ColorAlphaType
import org.jetbrains.skia.ImageInfo
import org.jetbrains.skia.Surface

/** Echo's own window does this when it opens, and SwiftEcho has none. */
private val drawing by lazy { registerSkikoComposeImplementation() }

enum class EchoPointerEvent { Move, Press, Lift, Enter, Exit }

/**
 * Draws a feed item that brings its own Compose UI, for a view of the SwiftUI app to show. Everything is
 * counted in pixels. Use it on the main thread, and close it when the view goes away.
 */
class EchoCanvas internal constructor(
    private val runtime: EchoAppRuntime,
    scope: CoroutineScope,
    row: EchoFeedRow,
    private val extensionId: String,
    private val play: (Track) -> Unit,
    private val onHeight: (Int) -> Unit,
    /** Something changed, so [draw] is due. */
    onChange: () -> Unit,
    private val onOpenMedia: (EchoMediaLink) -> Unit,
    private val onOpenFeed: (EchoFeedLink) -> Unit,
) {
    private var item: ComposableFeedItem? by mutableStateOf(row.custom)
    private var theme by mutableStateOf(SystemTheme.Unknown)
    private val recomposer = FrameRecomposer(scope.coroutineContext, onChange)
    private val scene = drawing.let {
        CanvasLayersComposeScene(recomposer, invalidateLayout = onChange, invalidateDraw = onChange)
    }

    private val viewModels = object : ViewModelStoreOwner {
        override val viewModelStore = ViewModelStore()
    }

    private val itemScope = object : FeedItemScope {
        override val player = runtime.playback.session
        override fun play(track: Track) = this@EchoCanvas.play(track)
        override fun open(item: MediaItem) {
            mediaLink(extensionId, item)?.let(onOpenMedia)
        }
        override fun openFeed(ref: FeedRef) =
            onOpenFeed(EchoFeedLink(ref.title?.takeIf { it.isNotBlank() } ?: "Feed", ref.subtitle, extensionId, ref))

        // Echo itself does not have pages for these routes yet.
        override fun navigate(route: String, args: Map<String, String>) = Unit
    }

    init {
        scene.setContent {
            val colors = remember(theme) { accentColors(isDark = theme == SystemTheme.Dark) }
            CompositionLocalProvider(
                LocalPlaybackComponent provides runtime.playback,
                LocalExtensionComponent provides runtime.extensions,
                LocalViewModelStoreOwner provides viewModels,
                LocalSystemTheme provides theme,
                LocalCustomTheme provides colors,
            ) {
                EchoTheme {
                    // As tall as it likes, whatever the view's height is at the moment.
                    Box(
                        Modifier.fillMaxWidth()
                            .wrapContentHeight(Alignment.Top, unbounded = true)
                            .onSizeChanged { onHeight(it.height) },
                    ) {
                        item?.content?.invoke(itemScope)
                    }
                }
            }
        }
    }

    /** Shows the newest version of the item without forgetting what was done in it. */
    fun update(row: EchoFeedRow) {
        item = row.custom
    }

    fun setLook(width: Int, height: Int, scale: Double, isDark: Boolean) {
        scene.density = Density(scale.toFloat())
        scene.size = IntSize(width, height)
        theme = if (isDark) SystemTheme.Dark else SystemTheme.Light
    }

    /** Whether something is still moving, or waiting to be drawn. */
    val needsFrame: Boolean
        get() = recomposer.hasPendingWork() || scene.hasPendingMeasureOrLayout || scene.hasPendingDraw

    /** Moves on to [nanoseconds] and fills [pixels], a premultiplied BGRA bitmap. */
    @OptIn(ExperimentalForeignApi::class)
    fun draw(pixels: COpaquePointer, width: Int, height: Int, rowBytes: Int, nanoseconds: Long) {
        recomposer.performFrame(nanoseconds)
        scene.measureAndLayout()
        val surface = Surface.makeRasterDirect(
            ImageInfo.makeN32(width, height, ColorAlphaType.PREMUL), pixels.rawValue, rowBytes,
        )
        surface.canvas.clear(0)
        scene.draw(surface.canvas.asComposeCanvas())
        surface.close()
    }

    fun send(event: EchoPointerEvent, x: Double, y: Double, isPressed: Boolean) {
        scene.sendPointerEvent(
            eventType = when (event) {
                EchoPointerEvent.Move -> PointerEventType.Move
                EchoPointerEvent.Press -> PointerEventType.Press
                EchoPointerEvent.Lift -> PointerEventType.Release
                EchoPointerEvent.Enter -> PointerEventType.Enter
                EchoPointerEvent.Exit -> PointerEventType.Exit
            },
            position = Offset(x.toFloat(), y.toFloat()),
            buttons = PointerButtons(isPrimaryPressed = isPressed),
            button = PointerButton.Primary.takeIf {
                event == EchoPointerEvent.Press || event == EchoPointerEvent.Lift
            },
        )
    }

    fun scroll(x: Double, y: Double, deltaX: Double, deltaY: Double) {
        scene.sendPointerEvent(
            eventType = PointerEventType.Scroll,
            position = Offset(x.toFloat(), y.toFloat()),
            scrollDelta = Offset(deltaX.toFloat(), deltaY.toFloat()),
        )
    }

    fun close() {
        scene.close()
        recomposer.close()
        viewModels.viewModelStore.clear()
    }
}

/** Echo's colours, made from SwiftEcho's orange. */
private fun accentColors(isDark: Boolean) = generateThemeColorScheme(
    generator = AppSettingsSnapshot().themeGenerator,
    seedSource = AppThemeSeedSource.Color,
    customSeedColor = Color(0xFFFF9500),
    imagePalette = null,
    imageSeedHash = 0,
    systemTheme = null,
    isDark = isDark,
)
