package dev.brahmkshatriya.echo.mac

import androidx.compose.runtime.snapshotFlow
import dev.brahmkshatriya.echo.app.extensions.EchoAppRuntime
import dev.brahmkshatriya.echo.app.playback.QueueSource
import dev.brahmkshatriya.echo.app.ui.feed.FeedHandle
import dev.brahmkshatriya.echo.app.ui.feed.mediaTypeLabel
import dev.brahmkshatriya.echo.app.ui.media.MediaViewModel
import dev.brahmkshatriya.echo.app.ui.media.buildInfoPrimaryLine
import dev.brahmkshatriya.echo.models.Album
import dev.brahmkshatriya.echo.models.Artist
import dev.brahmkshatriya.echo.models.MediaList
import dev.brahmkshatriya.echo.models.Playlist
import dev.brahmkshatriya.echo.models.Radio
import dev.brahmkshatriya.echo.models.Tab
import dev.brahmkshatriya.echo.models.Track
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.launch

/** An album, artist or playlist page, driven by the same view model as the Compose app. */
class EchoMediaPage internal constructor(
    runtime: EchoAppRuntime,
    private val scope: CoroutineScope,
    private val viewModel: MediaViewModel,
    private val extensionId: String,
    private val onClose: () -> Unit,
) {
    private val session = runtime.playback.session
    private val playbackBridge = runtime.playbackBridge

    val tracks = EchoFeed(runtime, scope, MediaFeedModel(viewModel, extensionId, viewModel.tracksFeed, "No Songs"))

    /** Whatever else the extension shows here, such as an artist's albums. */
    val related = EchoFeed(runtime, scope, MediaFeedModel(viewModel, extensionId, viewModel.relatedFeed, "Nothing Here"))

    fun observe(onChange: (EchoMediaState) -> Unit): EchoSubscription {
        val job = scope.launch {
            snapshotFlow(::state).distinctUntilChanged().collect { onChange(it) }
        }
        return EchoSubscription { job.cancel() }
    }

    fun play(shuffle: Boolean) = viewModel.playPrimary(playbackBridge, shuffle, ::report)

    fun toggleLike() = viewModel.toggleLike(session, ::report)

    fun toggleSave() = viewModel.toggleSave(::report)

    fun toggleFollow() = viewModel.toggleFollow(::report)

    fun startRadio() = viewModel.startRadio(playbackBridge, ::report)

    /** [onUrl] is not called when the extension has no link for this item. */
    fun fetchShareUrl(onUrl: (String) -> Unit) = viewModel.fetchShareUrl(onUrl, onMessage = {}, onError = ::report)

    fun refresh() = viewModel.refresh()

    /** Stops loading. The page and its feeds must not be used afterwards. */
    fun close() = onClose()

    private fun report(error: Throwable, title: String, retry: (() -> Unit)?) =
        session.reportError(
            title, error,
            entryId = null, extensionId = extensionId, header = "Extension Error", onRetry = retry,
        )

    private fun state(): EchoMediaState {
        val state = viewModel.uiState
        val item = state.item
        val banner = (item as? Artist)?.banners?.firstOrNull() ?: item.background
        return EchoMediaState(
            kind = when (item) {
                is Track -> EchoCardKind.Track
                is Album -> EchoCardKind.Album
                is Artist -> EchoCardKind.Artist
                is Playlist -> EchoCardKind.Playlist
                is Radio -> EchoCardKind.Radio
            },
            title = item.title,
            typeLabel = mediaTypeLabel(item),
            subtitle = item.subtitle?.takeIf { it.isNotBlank() },
            artists = (item as? MediaList)?.artists.orEmpty().mapNotNull { mediaLink(extensionId, it) },
            details = buildInfoPrimaryLine(item, state.followerCount),
            about = item.description?.trim()?.takeIf { it.isNotEmpty() },
            artworkUri = item.cover.displayUri(),
            artworkHeaders = item.cover.displayHeaders(),
            bannerUri = banner.displayUri(),
            bannerHeaders = banner.displayHeaders(),
            isLoading = state.isLoadingDetails,
            errorTitle = state.detailsError?.title,
            hasTracks = state.hasTracksSection,
            hasRelated = state.hasRelatedSection,
            canLike = state.supportsLike,
            isLiked = state.isLiked == true,
            canSave = state.supportsSave,
            isSaved = state.isSaved == true,
            canFollow = state.supportsFollow,
            isFollowing = state.isFollowing == true,
            canStartRadio = state.supportsRadio && item !is Radio,
            canShare = state.supportsShare,
        )
    }
}

private class MediaFeedModel(
    private val viewModel: MediaViewModel,
    private val extensionId: String,
    private val feed: FeedHandle,
    private val emptyTitle: String,
) : FeedModel {
    override val state get() = feed.state

    override fun snapshot(): FeedSnapshot {
        val page = viewModel.uiState
        return FeedSnapshot(
            state = state,
            extensionId = extensionId,
            source = QueueSource.Media(extensionId = extensionId, item = page.item),
            isWaiting = page.isLoadingDetails && state.rawItems.isEmpty(),
            emptyTitle = emptyTitle,
            emptyMessage = null,
        )
    }

    override fun selectTab(tab: Tab) = feed.selectTab(tab)

    /** The page reloads as a whole, since its feeds depend on its item. */
    override fun refresh() = viewModel.refresh()
    override fun retry() = feed.retry()
    override fun loadMore() = feed.loadMore()
    override fun setSearchQuery(query: String) = feed.setSearchQuery(query)
    override fun submitSearch() = feed.submitSearch()
    override fun trackSeed() = feed.createTrackPaginationSeed()
}
