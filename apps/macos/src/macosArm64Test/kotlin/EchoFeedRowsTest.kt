package dev.brahmkshatriya.echo.mac

import dev.brahmkshatriya.echo.app.playback.QueueMainTab
import dev.brahmkshatriya.echo.app.playback.QueueSource
import dev.brahmkshatriya.echo.app.ui.feed.FeedUiState
import dev.brahmkshatriya.echo.models.Album
import dev.brahmkshatriya.echo.models.Artist
import dev.brahmkshatriya.echo.models.FeedItem
import dev.brahmkshatriya.echo.models.Playability
import dev.brahmkshatriya.echo.models.StandardFeedItem
import dev.brahmkshatriya.echo.models.Track
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class EchoFeedRowsTest {
    private fun rows(vararg items: FeedItem) = buildFeedRows(
        FeedUiState(displayItems = items.toList()), "test", QueueSource.MainTab(QueueMainTab.Home, "test"),
    )

    private fun track(id: String) = Track(id = id, title = "Song $id")
    private fun loose(id: String) = StandardFeedItem.Media(track(id))
    private fun album(id: String) = Album(id = id, title = "Album $id")

    @Test
    fun neighbouringLooseSongsShareARow() {
        val rows = rows(loose("a"), loose("b"), StandardFeedItem.Media(album("c")), loose("d"))
        assertEquals(listOf(EchoRowKind.Tracks, EchoRowKind.Shelf, EchoRowKind.Tracks), rows.map { it.kind })
        assertEquals(listOf(2, 1, 1), rows.map { it.cards.size })
    }

    @Test
    fun searchResultsStayOneListInOrder() {
        val found = FeedUiState(displayItems = listOf(loose("a"), StandardFeedItem.Media(album("b")), loose("c")))
        val row = buildFeedRows(found, "test", QueueSource.Search("test", "song")).single()
        assertEquals(EchoRowKind.Tracks, row.kind)
        assertEquals(listOf("Song a", "Album b", "Song c"), row.cards.map { it.title })
        // Without a query there is something to browse, with covers.
        assertEquals(3, buildFeedRows(found, "test", QueueSource.Search("test", "")).size)
    }

    @Test
    fun artistsListTheirAlbumsAndAlbumsKeepCovers() {
        val feed = FeedUiState(displayItems = listOf(StandardFeedItem.Media(album("a")), StandardFeedItem.Media(album("b"))))
        val artist = Artist(id = "x", name = "Artist")
        assertEquals(EchoRowKind.Tracks, buildFeedRows(feed, "test", QueueSource.Media("test", artist)).single().kind)
        assertEquals(EchoRowKind.Shelf, buildFeedRows(feed, "test", QueueSource.Media("test", album("x"))).single().kind)
    }

    @Test
    fun repeatedIdsStayApart() {
        val rows = rows(
            StandardFeedItem.Section("same", "One", items = listOf(track("a"), track("a"))),
            StandardFeedItem.Section("same", "Two", items = listOf(album("a"))),
        )
        assertEquals(2, rows.map { it.id }.toSet().size)
        assertEquals(2, rows.first().cards.map { it.id }.toSet().size)
    }

    @Test
    fun emptySectionsAreLeftOutButHeadersStay() {
        val rows = rows(StandardFeedItem.Section("empty", "Empty", items = emptyList()), StandardFeedItem.Header("h", "Title"))
        assertEquals(listOf(EchoRowKind.Header), rows.map { it.kind })
    }

    @Test
    fun songsPlayAndAlbumsOpen() {
        val cards = rows(StandardFeedItem.Section("s", "Mixed", items = listOf(track("a"), album("b")))).single().cards
        assertNull(cards[0].page)
        assertNotNull(cards[1].page)
    }

    @Test
    fun songsThatCannotPlaySaySo() {
        val blocked = track("a").copy(playability = Playability.RegionLocked)
        val cards = rows(StandardFeedItem.Section("s", "Songs", items = listOf(blocked, track("b")))).single().cards
        assertEquals(listOf(false, true), cards.map { it.isPlayable })
        assertTrue(cards.all { it.kind == EchoCardKind.Track })
    }
}
