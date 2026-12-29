package dev.brahmkshatriya.echo.mac

import androidx.compose.runtime.snapshotFlow
import androidx.lifecycle.ViewModel
import dev.brahmkshatriya.echo.app.extensions.EchoAppRuntime
import dev.brahmkshatriya.echo.app.extensions.ExtensionComponent
import dev.brahmkshatriya.echo.app.extensions.SeededTrackPage
import dev.brahmkshatriya.echo.app.playback.QueueMainTab
import dev.brahmkshatriya.echo.app.playback.QueueSource
import dev.brahmkshatriya.echo.app.ui.feed.FeedPageViewModel
import dev.brahmkshatriya.echo.app.ui.feed.FeedUiState
import dev.brahmkshatriya.echo.app.ui.main.ExtensionFeedScreenViewModel
import dev.brahmkshatriya.echo.models.Capability
import dev.brahmkshatriya.echo.models.FeedSearch
import dev.brahmkshatriya.echo.models.Tab
import dev.brahmkshatriya.echo.models.Track
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.launch

/** One feed screen, driven by the same view models as the Compose app. Use it on the main thread. */
class EchoFeed internal constructor(
    private val runtime: EchoAppRuntime,
    private val scope: CoroutineScope,
    private val model: FeedModel,
    private val onClose: () -> Unit = {},
) {
    fun observe(onChange: (EchoFeedState) -> Unit): EchoSubscription {
        val job = scope.launch {
            snapshotFlow(model::snapshot).distinctUntilChanged().collect { onChange(it.toFeedState()) }
        }
        return EchoSubscription { job.cancel() }
    }

    fun selectTab(id: String) {
        model.state.tabs.firstOrNull { it.id == id }?.let(model::selectTab)
    }

    fun refresh() = model.refresh()

    fun retry() = model.retry()

    fun loadMore() = model.loadMore()

    /** Tries again after [EchoFeedState.noticeTitle], keeping what is on screen. */
    fun retryNotice() = if (model.state.appendError != null) model.loadMore() else model.refresh()

    fun setFilterText(text: String) = model.setSearchQuery(text)

    /** Runs the filter now. Some feeds only search when asked to. */
    fun submitFilter() = model.submitSearch()

    /** Plays a track in its surrounding list, or everything in an album, artist, playlist or radio. */
    fun play(card: EchoMediaCard) {
        val item = card.item ?: return
        val extensionId = model.snapshot().extensionId ?: return
        val queue = card.queue
        if (item !is Track || queue == null) {
            launchPlayback(extensionId, item.title) { runtime.playbackBridge.playMediaItem(extensionId, item) }
        } else if (queue.tracks != null && queue.isWholeFeed && model.state.nextCursor != null) {
            launchPlayback(extensionId, item.title) {
                runtime.playbackBridge.playSeededTracks(
                    extensionId, model.trackSeed(), queue.source.title,
                    startIndex = queue.index, source = queue.source,
                )
            }
        } else if (queue.tracks != null) {
            runtime.playbackBridge.playTracks(
                extensionId = extensionId,
                tracks = queue.tracks,
                startIndex = queue.index,
                queueTitle = queue.source.title,
                source = queue.source,
            )
        } else {
            runtime.playbackBridge.playTrack(extensionId, item, queue.source.title, queue.source)
        }
    }

    fun playNext(card: EchoMediaCard) {
        val track = card.item as? Track ?: return
        model.snapshot().extensionId?.let { runtime.playbackBridge.playNext(it, track) }
    }

    fun addToQueue(card: EchoMediaCard) {
        val track = card.item as? Track ?: return
        model.snapshot().extensionId?.let { runtime.playbackBridge.addToQueue(it, track) }
    }

    fun playAll(shuffle: Boolean) {
        val snapshot = model.snapshot()
        val extensionId = snapshot.extensionId ?: return
        val source = snapshot.source ?: return
        val state = snapshot.state
        val custom = state.buttons.customTracks
        launchPlayback(extensionId, source.title) {
            if (custom != null) {
                runtime.playbackBridge.playFeedTracks(
                    extensionId, custom, source.title, shuffle, state.activeCustomQuery, source,
                )
            } else {
                runtime.playbackBridge.playSeededTracks(
                    extensionId, model.trackSeed(), source.title, shuffle, source = source,
                )
            }
        }
    }

    /** Shows a [EchoRowKind.Canvas] row. [onHeight] says how tall it wants to be, and [onChange] when to draw again. */
    fun canvas(
        row: EchoFeedRow,
        onHeight: (Int) -> Unit,
        onChange: () -> Unit,
        onOpenMedia: (EchoMediaLink) -> Unit,
        onOpenFeed: (EchoFeedLink) -> Unit,
    ): EchoCanvas {
        val snapshot = model.snapshot()
        val extensionId = snapshot.extensionId.orEmpty()
        val source = snapshot.source
        return EchoCanvas(
            runtime, scope, row, extensionId,
            play = { if (source != null) runtime.playbackBridge.playTrack(extensionId, it, source.title, source) },
            onHeight, onChange, onOpenMedia, onOpenFeed,
        )
    }

    /** Stops loading. The feed must not be used afterwards. */
    fun close() = onClose()

    private fun launchPlayback(extensionId: String, title: String, play: suspend () -> Result<Unit>) {
        scope.launch {
            play().onFailure {
                runtime.playback.session.reportError(
                    title = "Could not play “$title”",
                    error = it,
                    entryId = null,
                    extensionId = extensionId,
                    header = "Extension Error",
                )
            }
        }
    }
}

/** The state a feed screen is built from, read inside a snapshot. */
internal data class FeedSnapshot(
    val state: FeedUiState,
    val extensionId: String?,
    val source: QueueSource?,
    val isWaiting: Boolean,
    val emptyTitle: String,
    val emptyMessage: String?,
)

/** Evens out the main tabs' view model and the one behind "See All" pages. */
internal interface FeedModel {
    val state: FeedUiState
    fun snapshot(): FeedSnapshot
    fun selectTab(tab: Tab)
    fun refresh()
    fun retry()
    fun loadMore()
    fun setSearchQuery(query: String)
    fun submitSearch()
    fun trackSeed(): SeededTrackPage
}

internal class MainFeedModel(
    private val extensions: ExtensionComponent,
    private val viewModel: ExtensionFeedScreenViewModel,
    private val capability: Capability,
    private val tab: QueueMainTab,
) : FeedModel {
    private val isHome = tab == QueueMainTab.Home
    override val state get() = viewModel.feedState

    override fun snapshot(): FeedSnapshot {
        val extension = extensions.selectedContentExtension
            ?: return FeedSnapshot(
                state = FeedUiState(),
                extensionId = null,
                source = null,
                isWaiting = extensions.isDiscovering,
                emptyTitle = "No Music Extension",
                emptyMessage = "Install or enable a music extension to fill this screen.",
            )
        val name = extension.name
        val supported = capability in extension.capabilities
        val isBound = viewModel.boundExtensionId == extension.id
        return FeedSnapshot(
            state = if (supported && isBound) state else FeedUiState(),
            extensionId = extension.id,
            source = QueueSource.MainTab(
                tab = tab,
                extensionId = extension.id,
                activeTab = state.selectedTab.takeIf { isBound },
                fallbackTitle = if (isHome) name else "$name Library",
            ),
            isWaiting = supported && !isBound,
            emptyTitle = when {
                !supported -> if (isHome) "$name has no home feed" else "$name has no library"
                isHome -> "Nothing on $name yet"
                state.tabs.size > 1 -> "Nothing in ${state.selectedTab?.title ?: name} yet"
                else -> "Your $name library is empty"
            },
            emptyMessage = when {
                !supported -> "Switch to another extension to see something here."
                isHome -> "Refresh, or try another extension."
                else -> "Likes, playlists and saved items will appear here."
            },
        )
    }

    override fun selectTab(tab: Tab) = viewModel.selectTab(tab)
    override fun refresh() = viewModel.refresh()
    override fun retry() = viewModel.retry()
    override fun loadMore() = viewModel.loadMore()
    override fun setSearchQuery(query: String) = viewModel.setSearchQuery(query)
    override fun submitSearch() = viewModel.submitSearch()
    override fun trackSeed() = viewModel.createTrackPaginationSeed()
}

internal class FeedPageModel(
    private val extensions: ExtensionComponent,
    private val viewModel: FeedPageViewModel,
    private val link: EchoFeedLink,
) : FeedModel {
    override val state get() = viewModel.feedState

    override fun snapshot() = FeedSnapshot(
        state = state,
        extensionId = link.extensionId,
        source = QueueSource.Feed(link.extensionId, link.ref, link.title, link.subtitle),
        isWaiting = extensions.get(link.extensionId)?.handle == null && extensions.isDiscovering,
        emptyTitle = "Nothing Here",
        emptyMessage = null,
    )

    override fun selectTab(tab: Tab) = viewModel.selectTab(tab)
    override fun refresh() = viewModel.refresh()
    override fun retry() = viewModel.retry()
    override fun loadMore() = viewModel.loadMore()
    override fun setSearchQuery(query: String) = viewModel.setSearchQuery(query)
    override fun submitSearch() = viewModel.submitSearch()
    override fun trackSeed() = viewModel.createTrackPaginationSeed()
}

internal class ClosedFeed : ViewModel()

private fun FeedSnapshot.toFeedState(): EchoFeedState {
    val rows = if (extensionId != null && source != null) buildFeedRows(state, extensionId, source) else emptyList()
    val isLoading = isWaiting || state.isInitialLoading || state.isQueryLoading
    val error = state.error?.title
    val isEmpty = !isLoading && !state.isRefreshing && error == null && rows.isEmpty()
    val isFiltered = state.searchQuery.isNotBlank()
    return EchoFeedState(
        tabs = state.tabs.map { EchoTab(it.id, it.title) },
        selectedTabId = state.selectedTab?.id,
        rows = rows,
        isLoading = isLoading,
        isAppending = state.isAppending || state.isLoadingAllForTransform,
        canLoadMore = state.nextCursor != null && state.appendError == null,
        canPlayAll = state.buttons.showPlayAndShuffle && rows.isNotEmpty(),
        canFilter = state.buttons.search !is FeedSearch.Disabled && (rows.isNotEmpty() || isFiltered),
        filterText = state.searchQuery,
        errorTitle = error,
        signInExtensionId = extensionId.takeIf { state.error?.isLoginRequired == true },
        emptyTitle = if (!isEmpty) null else if (isFiltered) "No Matches" else emptyTitle,
        emptyMessage = if (!isEmpty || isFiltered) null else emptyMessage,
        noticeTitle = (state.appendError ?: state.staleError)?.title,
    )
}
