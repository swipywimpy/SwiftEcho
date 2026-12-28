package dev.brahmkshatriya.echo.mac

import dev.brahmkshatriya.echo.app.playback.QueueSource
import dev.brahmkshatriya.echo.models.FeedRef
import dev.brahmkshatriya.echo.models.MediaItem
import dev.brahmkshatriya.echo.models.Track

/** An extension that Home and Library can show. */
data class EchoSource(
    val id: String,
    val name: String,
    val isSelected: Boolean,
    /** The built-in extension that plays the folders in [EchoMusicFolders]. */
    val isLocalLibrary: Boolean,
)

/** The folders the built-in local library reads. */
data class EchoMusicFolders(
    val hasFolders: Boolean,
    val isScanning: Boolean,
    val scannedFiles: Int,
    val totalFiles: Int,
)

data class EchoTab(val id: String, val title: String)

/** What a feed screen shows. Exactly one of [rows], [isLoading], [errorTitle] or [emptyTitle] fills it. */
class EchoFeedState internal constructor(
    val tabs: List<EchoTab>,
    val selectedTabId: String?,
    val rows: List<EchoFeedRow>,
    val isLoading: Boolean,
    val isRefreshing: Boolean,
    val isAppending: Boolean,
    val canLoadMore: Boolean,
    val canPlayAll: Boolean,
    val canFilter: Boolean,
    val filterText: String,
    val errorTitle: String?,
    val emptyTitle: String?,
    val emptyMessage: String?,
    /** A failure that left [rows] usable, such as a failed refresh or a page that did not load. */
    val noticeTitle: String?,
)

enum class EchoRowKind {
    /** Artwork cards, scrolling sideways unless [EchoFeedRow.isGrid]. */
    Shelf,

    /** Compact track rows. */
    Tracks,

    /** Coloured tiles that open another feed. */
    Categories,

    /** A title on its own. */
    Header,
}

class EchoFeedRow internal constructor(
    val id: String,
    val kind: EchoRowKind,
    val title: String,
    val subtitle: String?,
    val isGrid: Boolean,
    val cards: List<EchoMediaCard>,
    val more: EchoFeedLink?,
)

enum class EchoCardKind { Track, Album, Artist, Playlist, Radio, Category }

class EchoMediaCard internal constructor(
    val id: String,
    val kind: EchoCardKind,
    val title: String,
    val subtitle: String?,
    val duration: String?,
    val artworkUri: String?,
    val artworkHeaders: Map<String, String>,
    val colorHex: String?,
    val isPlayable: Boolean,
    val trackKey: String?,
    /** The feed this opens, for categories. */
    val link: EchoFeedLink?,
    internal val item: MediaItem?,
    internal val queue: CardQueue?,
)

/** Where playing a track card starts from. */
internal class CardQueue(val tracks: List<Track>?, val index: Int, val source: QueueSource)

class EchoFeedLink internal constructor(
    val title: String,
    val subtitle: String?,
    internal val extensionId: String,
    internal val ref: FeedRef,
)

internal fun trackKey(extensionId: String, track: Track): String = "$extensionId:${track.id}"
