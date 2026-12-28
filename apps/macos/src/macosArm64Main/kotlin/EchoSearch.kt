package dev.brahmkshatriya.echo.mac

import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.runtime.snapshotFlow
import dev.brahmkshatriya.echo.app.extensions.EchoAppRuntime
import dev.brahmkshatriya.echo.app.extensions.ExtensionComponent
import dev.brahmkshatriya.echo.app.playback.QueueSource
import dev.brahmkshatriya.echo.app.ui.feed.FeedUiState
import dev.brahmkshatriya.echo.app.ui.feed.formatMediaSubtitle
import dev.brahmkshatriya.echo.app.ui.feed.mediaTypeLabel
import dev.brahmkshatriya.echo.app.ui.main.SearchViewModel
import dev.brahmkshatriya.echo.models.Capability
import dev.brahmkshatriya.echo.models.QuickSearchItem
import dev.brahmkshatriya.echo.models.Tab
import dev.brahmkshatriya.echo.models.Track
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.launch

data class EchoSearchState(
    val extensionId: String?,
    val extensionName: String?,
    /** Whether the selected extension can search at all. */
    val isSupported: Boolean,
    /** What the results are for. Blank while browsing. */
    val query: String,
    /** Newest first. */
    val recentQueries: List<String>,
    val isSuggesting: Boolean,
    val suggestions: List<EchoSuggestion>,
)

/** A recent search, a suggested one, or an item that matches directly. */
class EchoSuggestion internal constructor(internal val item: QuickSearchItem, extensionId: String) {
    private val media = (item as? QuickSearchItem.Media)?.item
    private val query = item as? QuickSearchItem.Query

    val title: String = media?.title ?: query?.query.orEmpty()
    val subtitle: String? = media?.let {
        listOfNotNull(mediaTypeLabel(it), formatMediaSubtitle(it, omitDuration = true)).joinToString(" · ")
    }
    val isRecent: Boolean = query?.isHistory == true

    /** Null for searches. */
    val kind: EchoCardKind? = media?.cardKind()
    val artworkUri: String? = media?.cover.displayUri()
    val artworkHeaders: Map<String, String> = media?.cover.displayHeaders()
    val page: EchoMediaLink? = media?.pageLink(extensionId)

    override fun equals(other: Any?): Boolean = other is EchoSuggestion && item == other.item
    override fun hashCode(): Int = item.hashCode()
}

/** The Search screen, driven by the same view model as the Compose app. Use it on the main thread. */
class EchoSearch internal constructor(
    private val runtime: EchoAppRuntime,
    private val scope: CoroutineScope,
    private val viewModel: SearchViewModel,
) {
    /** The results, or whatever the extension offers to browse while the query is blank. */
    val results = EchoFeed(runtime, scope, SearchFeedModel(runtime.extensions, viewModel))

    fun observe(onChange: (EchoSearchState) -> Unit): EchoSubscription {
        val job = scope.launch {
            snapshotFlow(::state).distinctUntilChanged().collect { onChange(it) }
        }
        return EchoSubscription { job.cancel() }
    }

    private fun state(): EchoSearchState {
        val extension = runtime.extensions.selectedContentExtension
        val extensionId = extension?.id
        return EchoSearchState(
            extensionId = extensionId,
            extensionName = extension?.name,
            isSupported = extension != null && Capability.SearchFeed in extension.capabilities,
            query = viewModel.submittedQuery,
            recentQueries = viewModel.recentQueries,
            isSuggesting = viewModel.isSuggestionsOpen,
            suggestions = extensionId?.let { id -> viewModel.suggestions.map { EchoSuggestion(it, id) } }.orEmpty(),
        )
    }

    /** Updates the suggestions as the user types. */
    fun setDraft(text: String) {
        viewModel.searchTextFieldState.setTextAndPlaceCursorAtEnd(text)
        if (!viewModel.isSuggestionsOpen) viewModel.openSuggestions()
    }

    /** Shows suggestions, which are recent searches while nothing is typed. */
    fun openSuggestions() = viewModel.openSuggestions()

    fun closeSuggestions() = viewModel.closeSuggestions()

    fun submit(query: String) = viewModel.submitQuery(query)

    /** Goes back to browsing. */
    fun clear() = viewModel.clearSearch()

    fun deleteRecent(query: String) = viewModel.deleteSuggestion(QuickSearchItem.Query(query, isHistory = true))

    fun clearRecents() = viewModel.recentQueries.forEach(::deleteRecent)

    /** For suggestions with neither a page nor a query, which are tracks and radios. */
    fun play(suggestion: EchoSuggestion) {
        val item = (suggestion.item as? QuickSearchItem.Media)?.item ?: return
        val extensionId = viewModel.boundExtensionId ?: return
        if (item is Track) {
            runtime.playbackBridge.playTrack(extensionId, item)
            return
        }
        scope.launch {
            runtime.playbackBridge.playMediaItem(extensionId, item).onFailure {
                runtime.playback.session.reportError(
                    "Could not play “${item.title}”", it,
                    entryId = null, extensionId = extensionId, header = "Extension Error",
                )
            }
        }
    }
}

private class SearchFeedModel(
    private val extensions: ExtensionComponent,
    private val viewModel: SearchViewModel,
) : FeedModel {
    private val feed = viewModel.feed
    override val state get() = feed.state

    override fun snapshot(): FeedSnapshot {
        val extension = extensions.selectedContentExtension
        val query = viewModel.submittedQuery
        val supported = extension != null && Capability.SearchFeed in extension.capabilities
        val isBound = extension != null && viewModel.boundExtensionId == extension.id
        return FeedSnapshot(
            state = if (supported && isBound) state else FeedUiState(),
            extensionId = extension?.id,
            source = extension?.let { QueueSource.Search(it.id, query, activeTab = state.selectedTab.takeIf { isBound }) },
            isWaiting = if (extension == null) extensions.isDiscovering else supported && !isBound,
            emptyTitle = when {
                extension == null -> "No Music Extension"
                !supported -> "${extension.name} can’t search"
                query.isBlank() -> "Search ${extension.name}"
                else -> "No Results for “$query”"
            },
            emptyMessage = when {
                extension == null -> "Install or enable a music extension to search."
                !supported -> "Switch to another extension, or browse Home and Library."
                query.isBlank() -> "Find songs, artists, albums and playlists."
                else -> "Check the spelling, or try a different search."
            },
        )
    }

    override fun selectTab(tab: Tab) = feed.selectTab(tab)
    override fun refresh() = viewModel.refresh()
    override fun retry() = feed.retry()
    override fun loadMore() = feed.loadMore()
    override fun setSearchQuery(query: String) = feed.setSearchQuery(query)
    override fun submitSearch() = feed.submitSearch()
    override fun trackSeed() = feed.createTrackPaginationSeed()
}
