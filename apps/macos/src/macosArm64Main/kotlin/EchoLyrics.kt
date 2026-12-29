package dev.brahmkshatriya.echo.mac

import androidx.compose.runtime.snapshotFlow
import dev.brahmkshatriya.echo.app.extensions.EchoAppRuntime
import dev.brahmkshatriya.echo.app.ui.player.song.lyrics.Lyrics
import dev.brahmkshatriya.echo.app.ui.player.song.lyrics.LyricsPosition
import dev.brahmkshatriya.echo.app.ui.player.song.lyrics.LyricsSelectionItem
import dev.brahmkshatriya.echo.app.ui.player.song.lyrics.TimedToken
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.launch

data class EchoLyricWord(val text: String, val startMs: Double, val endMs: Double)

data class EchoLyricLine(
    /** Zero throughout when the lyrics are not timed. */
    val startMs: Double,
    val text: String,
    /** Only for lyrics timed word by word. Joined together they make up [text]. */
    val words: List<EchoLyricWord>,
    val backgroundVocals: String?,
    val translation: String?,
    /** Set for a second singer, whose lines go on the other side. */
    val isTrailing: Boolean,
)

data class EchoLyricsChoice(val key: String, val title: String, val subtitle: String, val source: String)

data class EchoLyricsState(
    val isLoading: Boolean = false,
    val isTimed: Boolean = false,
    val lines: List<EchoLyricLine> = emptyList(),
    val choices: List<EchoLyricsChoice> = emptyList(),
    val selectedKey: String? = null,
    /** Add to the playback position before comparing it with the lines. */
    val offsetMs: Double = 0.0,
)

/** Lyrics for the current track, from every extension that offers them. Use it on the main thread. */
class EchoLyrics internal constructor(
    private val runtime: EchoAppRuntime,
    private val scope: CoroutineScope,
) {
    private data class Key(val mediaId: String?, val extensionId: String?, val providers: List<String>)

    private val session = runtime.playback.session
    private val state = MutableStateFlow(EchoLyricsState())
    private var items: List<LyricsSelectionItem> = emptyList()
    private var loadedKey: Key? = null

    /** Lyrics only load while observed, so cancel this when they leave the screen. */
    fun observe(onChange: (EchoLyricsState) -> Unit): EchoSubscription {
        val loader = scope.launch {
            snapshotFlow {
                val media = session.currentMedia
                Key(media?.id, media?.extensionId, runtime.extensions.lyricsExtensions.map { it.id })
            }.distinctUntilChanged().collectLatest { if (it != loadedKey) load(it) }
        }
        val observer = scope.launch { state.collect { onChange(it) } }
        return EchoSubscription {
            loader.cancel()
            observer.cancel()
        }
    }

    private suspend fun load(key: Key) {
        items = emptyList()
        loadedKey = null
        val media = session.currentMedia
        val track = media?.sourceTrack
        if (track == null) {
            state.value = EchoLyricsState()
            return
        }
        state.value = EchoLyricsState(isLoading = true)
        try {
            val result = runtime.playbackBridge.loadLyricsForTrack(
                track = track,
                trackExtensionId = media.extensionId.orEmpty(),
                mediaUri = media.uri.ifBlank { track.id },
            )
            items = result.items
            loadedKey = key
            show(result.preferredSelection ?: result.items.firstOrNull(), result.savedOffsetMs)
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            // The coordinator has already reported what went wrong.
            state.value = EchoLyricsState()
        }
    }

    /** Remembers the choice for this track. */
    fun select(key: String) {
        val item = items.firstOrNull { it.selectionKey == key } ?: return
        val media = session.currentMedia ?: return
        val track = media.sourceTrack ?: return
        show(item, offsetMs = 0L)
        scope.launch { runtime.playbackBridge.saveLyricsSelection(media.extensionId, track.id, item) }
    }

    private fun show(item: LyricsSelectionItem?, offsetMs: Long) {
        state.value = EchoLyricsState(
            isTimed = item != null && item.lyrics !is Lyrics.Simple,
            lines = item?.lyrics?.toLines().orEmpty(),
            choices = items.map { EchoLyricsChoice(it.selectionKey, it.title, it.subtitle, it.extension) },
            selectedKey = item?.selectionKey,
            offsetMs = offsetMs.toDouble(),
        )
    }
}

internal fun Lyrics.toLines(): List<EchoLyricLine> = when (this) {
    is Lyrics.Simple -> text.trim().lines().map {
        EchoLyricLine(0.0, it.trim(), emptyList(), null, null, isTrailing = false)
    }
    is Lyrics.Line -> lines.map {
        EchoLyricLine(
            startMs = it.startMs.toDouble(),
            text = it.text.trim(),
            words = emptyList(),
            backgroundVocals = null,
            translation = it.translations.firstOrNull()?.text,
            isTrailing = it.position == LyricsPosition.End,
        )
    }
    is Lyrics.Word -> lines.map { line ->
        EchoLyricLine(
            startMs = line.startMs.toDouble(),
            text = line.tokens.joined(),
            words = line.tokens.map { EchoLyricWord(it.text + it.trailingSpace, it.startMs.toDouble(), it.endMs.toDouble()) },
            backgroundVocals = line.backgroundVocals.joined().ifBlank { null },
            translation = line.translations.firstOrNull()?.text,
            isTrailing = line.position == LyricsPosition.End,
        )
    }
}

private fun List<TimedToken>.joined(): String = joinToString("") { it.text + it.trailingSpace }
