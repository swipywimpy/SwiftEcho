package dev.brahmkshatriya.echo.mac

import dev.brahmkshatriya.echo.app.extensions.ComposableFeedItem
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
    val folders: List<EchoMusicFolder>,
    val isScanning: Boolean,
    val scannedFiles: Int,
    val totalFiles: Int,
)

data class EchoMusicFolder(val id: String, val name: String, val path: String)

data class EchoTab(val id: String, val title: String)

/** What a feed screen shows. Exactly one of [rows], [isLoading], [errorTitle] or [emptyTitle] fills it. */
class EchoFeedState internal constructor(
    val tabs: List<EchoTab>,
    val selectedTabId: String?,
    val rows: List<EchoFeedRow>,
    val isLoading: Boolean,
    val isAppending: Boolean,
    val canLoadMore: Boolean,
    val canPlayAll: Boolean,
    val canFilter: Boolean,
    val filterText: String,
    val errorTitle: String?,
    /** The extension to sign in to when that is what [errorTitle] is about. */
    val signInExtensionId: String?,
    val emptyTitle: String?,
    val emptyMessage: String?,
    /** A failure that left [rows] usable, such as a failed refresh or a page that did not load. */
    val noticeTitle: String?,
)

enum class EchoRowKind {
    /** Artwork cards, scrolling sideways unless [EchoFeedRow.isGrid]. */
    Shelf,

    /** Compact rows: tracks, and in search results and on artist pages anything else too. */
    Tracks,

    /** Coloured tiles that open another feed. */
    Categories,

    /** A title on its own. */
    Header,

    /** Something the extension draws itself, through [EchoFeed.canvas]. */
    Canvas,
}

class EchoFeedRow internal constructor(
    val id: String,
    val kind: EchoRowKind,
    val title: String,
    val subtitle: String?,
    val isGrid: Boolean,
    val cards: List<EchoMediaCard>,
    val more: EchoFeedLink?,
    internal val custom: ComposableFeedItem? = null,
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
    /** The track's place on its album, where the extension gives one. */
    val trackNumber: Int?,
    /** The feed this opens, for categories. */
    val link: EchoFeedLink?,
    /** The page this opens, for albums, artists and playlists. */
    val page: EchoMediaLink?,
    /** Where a track can lead. */
    val albumLink: EchoMediaLink?,
    val artistLinks: List<EchoMediaLink>,
    internal val item: MediaItem?,
    internal val queue: CardQueue?,
)

/** Where playing a track card starts from. */
internal class CardQueue(
    val tracks: List<Track>?,
    val index: Int,
    val source: QueueSource,
    /** Whether [tracks] are the feed's own, so pages that are not loaded yet can follow them. */
    val isWholeFeed: Boolean = false,
)

/** An album, artist or playlist page. Two links to the same item are equal. */
class EchoMediaLink internal constructor(
    val title: String,
    internal val extensionId: String,
    internal val item: MediaItem,
) {
    override fun equals(other: Any?): Boolean =
        other is EchoMediaLink && extensionId == other.extensionId &&
            item.id == other.item.id && item::class == other.item::class && title == other.title

    override fun hashCode(): Int = 31 * extensionId.hashCode() + item.id.hashCode()
}

internal fun mediaLink(extensionId: String, item: MediaItem): EchoMediaLink? =
    if (item.id.isBlank() || item.title.isBlank()) null else EchoMediaLink(item.title, extensionId, item)

/** The top of an album, artist or playlist page. */
data class EchoMediaState(
    val kind: EchoCardKind,
    val title: String,
    val typeLabel: String,
    val subtitle: String?,
    val artists: List<EchoMediaLink>,
    /** Date, number of tracks and length. */
    val details: String?,
    val about: String?,
    val artworkUri: String?,
    val artworkHeaders: Map<String, String>,
    /** A wide picture, which some extensions have for artists. */
    val bannerUri: String?,
    val bannerHeaders: Map<String, String>,
    val isLoading: Boolean,
    val errorTitle: String?,
    /** The extension to sign in to when that is what [errorTitle] is about. */
    val signInExtensionId: String?,
    val hasTracks: Boolean,
    val hasRelated: Boolean,
    val canLike: Boolean,
    val isLiked: Boolean,
    val canSave: Boolean,
    val isSaved: Boolean,
    val canFollow: Boolean,
    val isFollowing: Boolean,
    val canStartRadio: Boolean,
    val canShare: Boolean,
)

class EchoFeedLink internal constructor(
    val title: String,
    val subtitle: String?,
    internal val extensionId: String,
    internal val ref: FeedRef,
)

internal fun trackKey(extensionId: String, track: Track): String = "$extensionId:${track.id}"
