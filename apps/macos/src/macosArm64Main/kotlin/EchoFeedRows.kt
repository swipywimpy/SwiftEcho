package dev.brahmkshatriya.echo.mac

import dev.brahmkshatriya.echo.app.extensions.ComposableFeedItem
import dev.brahmkshatriya.echo.app.playback.QueueSource
import dev.brahmkshatriya.echo.app.ui.feed.FeedUiState
import dev.brahmkshatriya.echo.app.ui.feed.buildTrackIndicesForMediaItems
import dev.brahmkshatriya.echo.app.ui.feed.formatDurationMs
import dev.brahmkshatriya.echo.app.ui.feed.formatMediaSubtitle
import dev.brahmkshatriya.echo.offline.OFFLINE_EXTENSION_ID
import dev.brahmkshatriya.echo.models.Album
import dev.brahmkshatriya.echo.models.Artist
import dev.brahmkshatriya.echo.models.FeedItem
import dev.brahmkshatriya.echo.models.FeedRef
import dev.brahmkshatriya.echo.models.ImageSource
import dev.brahmkshatriya.echo.models.MediaItem
import dev.brahmkshatriya.echo.models.Playability
import dev.brahmkshatriya.echo.models.Playlist
import dev.brahmkshatriya.echo.models.Radio
import dev.brahmkshatriya.echo.models.StandardFeedItem
import dev.brahmkshatriya.echo.models.Track

/**
 * Flattens a feed into rows. Neighbouring loose items become one row, as in the Compose app.
 */
internal fun buildFeedRows(state: FeedUiState, extensionId: String, source: QueueSource): List<EchoFeedRow> =
    FeedRowBuilder(state, extensionId, source).build()

private class FeedRowBuilder(
    private val state: FeedUiState,
    private val extensionId: String,
    private val source: QueueSource,
) {
    private val items: List<FeedItem> = state.displayItems
    private val rows = mutableListOf<EchoFeedRow>()

    /** What a search finds, or an artist made, stays one list in the extension's order, whatever kinds it mixes. */
    private val isList = when (source) {
        is QueueSource.Search -> source.query.isNotBlank()
        is QueueSource.Media -> source.item is Artist
        else -> false
    }

    fun build(): List<EchoFeedRow> {
        var index = 0
        while (index < items.size) {
            val item = items[index]
            var end = index + 1
            when (item) {
                is StandardFeedItem.Section -> addSection(index, item)
                is StandardFeedItem.TrackList -> addRow(
                    index, item.id, EchoRowKind.Tracks, item.title, item.subtitle, item.more,
                    isGrid = item.layout == StandardFeedItem.Layout.Grid,
                    cards = sectionCards(item.tracks, item.title, item.more),
                )
                is StandardFeedItem.Categories -> addRow(
                    index, item.id, EchoRowKind.Categories, item.title, item.subtitle, item.more,
                    isGrid = item.layout == StandardFeedItem.Layout.Grid,
                    cards = item.categories.mapIndexed(::categoryCard),
                )
                is StandardFeedItem.Header ->
                    addRow(index, item.id, EchoRowKind.Header, item.title, item.subtitle)
                is StandardFeedItem.Media -> {
                    val isTrack = item.item is Track
                    end = runEnd(index) {
                        it is StandardFeedItem.Media && (isList || (it.item is Track) == isTrack)
                    }
                    addRow(
                        index, item.id, if (isTrack || isList) EchoRowKind.Tracks else EchoRowKind.Shelf,
                        isGrid = true, cards = (index until end).map(::looseCard),
                    )
                }
                is StandardFeedItem.Category -> {
                    end = runEnd(index) { it is StandardFeedItem.Category }
                    addRow(
                        index, item.id, EchoRowKind.Categories, isGrid = true,
                        cards = (index until end).map { categoryCard(it, items[it] as StandardFeedItem.Category) },
                    )
                }
                // SwiftEcho says on its own what the offline extension's banner does.
                is ComposableFeedItem -> if (extensionId != OFFLINE_EXTENSION_ID) {
                    rows += EchoFeedRow(
                        id = "$index:${item.id}", kind = EchoRowKind.Canvas, title = "", subtitle = null,
                        isGrid = false, cards = emptyList(), more = null, custom = item,
                    )
                }
                else -> Unit
            }
            index = end
        }
        return rows
    }

    private inline fun runEnd(start: Int, matches: (FeedItem) -> Boolean): Int {
        var end = start + 1
        while (end < items.size && matches(items[end])) end++
        return end
    }

    /** Extensions may repeat an ID, so rows and cards also carry their position. */
    private fun addRow(
        index: Int,
        id: String,
        kind: EchoRowKind,
        title: String = "",
        subtitle: String? = null,
        more: FeedRef? = null,
        isGrid: Boolean = false,
        cards: List<EchoMediaCard> = emptyList(),
    ) {
        if (kind != EchoRowKind.Header && cards.isEmpty()) return
        rows += EchoFeedRow(
            id = "$index:$id",
            kind = kind,
            title = title,
            subtitle = subtitle?.takeIf { it.isNotBlank() },
            isGrid = isGrid,
            cards = cards,
            more = more?.let { link(it, title, subtitle) },
        )
    }

    private fun addSection(index: Int, section: StandardFeedItem.Section) = addRow(
        index, section.id, EchoRowKind.Shelf, section.title, section.subtitle, section.more,
        isGrid = section.layout == StandardFeedItem.Layout.Grid,
        cards = sectionCards(section.items, section.title, section.more),
    )

    /** Playing a track in a section queues the section's other tracks too. */
    private fun sectionCards(media: List<MediaItem>, title: String, more: FeedRef?): List<EchoMediaCard> {
        val tracks = media.filterIsInstance<Track>()
        val indices = buildTrackIndicesForMediaItems(media)
        val source = shelfSource(title, more)
        return media.mapIndexed { index, item ->
            mediaCard(index, item, CardQueue(tracks, indices[index], source))
        }
    }

    /** Loose tracks queue the whole feed only when it offers Play and Shuffle, as in the Compose app. */
    private fun looseCard(index: Int): EchoMediaCard {
        val item = (items[index] as StandardFeedItem.Media).item
        val tracks = if (state.buttons.showPlayAndShuffle) state.extractedTracks else null
        return mediaCard(index, item, CardQueue(tracks, state.extractedTrackIndexByItemIndex[index], source, isWholeFeed = true))
    }

    private fun mediaCard(index: Int, item: MediaItem, queue: CardQueue): EchoMediaCard {
        val track = item as? Track
        return EchoMediaCard(
            id = "$index:${item.id}",
            kind = item.cardKind(),
            title = item.title,
            subtitle = formatMediaSubtitle(item, omitDuration = true),
            duration = formatDurationMs(track?.durationMs),
            artworkUri = item.cover.displayUri(),
            artworkHeaders = item.cover.displayHeaders(),
            colorHex = null,
            isPlayable = track == null || track.playability == Playability.Playable,
            trackKey = track?.let { trackKey(extensionId, it) },
            trackNumber = track?.albumOrderNumber,
            link = null,
            page = item.pageLink(extensionId),
            albumLink = track?.album?.let { mediaLink(extensionId, it) },
            artistLinks = track?.artists.orEmpty().mapNotNull { mediaLink(extensionId, it) },
            item = item,
            queue = queue.takeIf { track != null },
        )
    }

    private fun categoryCard(index: Int, category: StandardFeedItem.Category) = EchoMediaCard(
        id = "$index:${category.id}",
        kind = EchoCardKind.Category,
        title = category.title,
        subtitle = category.subtitle?.takeIf { it.isNotBlank() },
        duration = null,
        artworkUri = category.image.displayUri(),
        artworkHeaders = category.image.displayHeaders(),
        colorHex = category.backgroundColor,
        isPlayable = false,
        trackKey = null,
        trackNumber = null,
        link = category.feed?.let { link(it, category.title, category.subtitle) },
        page = null,
        albumLink = null,
        artistLinks = emptyList(),
        item = null,
        queue = null,
    )

    private fun link(ref: FeedRef, title: String, subtitle: String?) = EchoFeedLink(
        title = ref.title?.takeIf { it.isNotBlank() } ?: title.ifBlank { "Feed" },
        subtitle = ref.subtitle?.takeIf { it.isNotBlank() } ?: subtitle?.takeIf { it.isNotBlank() },
        extensionId = extensionId,
        ref = ref,
    )

    private fun shelfSource(title: String, more: FeedRef?): QueueSource = when {
        more != null -> link(more, title, null).let { QueueSource.Feed(extensionId, more, it.title, it.subtitle) }
        source is QueueSource.MainTab && title.isNotBlank() -> source.copy(shelfTitle = title)
        source is QueueSource.Search && title.isNotBlank() -> source.copy(shelfTitle = title)
        else -> source
    }
}

internal fun ImageSource?.displayUri(): String? = when (this) {
    is ImageSource.Url -> url
    is ImageSource.Uri -> uri
    else -> null
}

internal fun ImageSource?.displayHeaders(): Map<String, String> = (this as? ImageSource.Url)?.headers.orEmpty()

internal fun MediaItem.cardKind(): EchoCardKind = when (this) {
    is Track -> EchoCardKind.Track
    is Album -> EchoCardKind.Album
    is Artist -> EchoCardKind.Artist
    is Playlist -> EchoCardKind.Playlist
    is Radio -> EchoCardKind.Radio
}

/** Tracks and radios play instead of opening a page. */
internal fun MediaItem.pageLink(extensionId: String): EchoMediaLink? =
    if (this is Track || this is Radio) null else mediaLink(extensionId, this)
