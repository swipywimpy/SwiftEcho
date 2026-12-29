@file:OptIn(ExperimentalForeignApi::class)

package dev.brahmkshatriya.echo.mac

import androidx.compose.runtime.snapshotFlow
import androidx.lifecycle.ViewModelStore
import dev.brahmkshatriya.echo.app.extensions.EchoAppRuntime
import dev.brahmkshatriya.echo.app.platform.createPlaybackComponent
import dev.brahmkshatriya.echo.app.playback.QueueMainTab
import dev.brahmkshatriya.echo.app.playback.RepeatMode
import dev.brahmkshatriya.echo.app.playback.isPlayableAudioFile
import dev.brahmkshatriya.echo.app.playback.playLocalAudioFiles
import dev.brahmkshatriya.echo.app.playback.resolveAudioQualityInfo
import dev.brahmkshatriya.echo.app.ui.feed.FeedPageViewModel
import dev.brahmkshatriya.echo.app.ui.main.ExtensionFeedScreenViewModel
import dev.brahmkshatriya.echo.app.ui.main.HomeViewModel
import dev.brahmkshatriya.echo.app.ui.main.LibraryViewModel
import dev.brahmkshatriya.echo.app.ui.main.SearchViewModel
import dev.brahmkshatriya.echo.app.ui.media.MediaViewModel
import dev.brahmkshatriya.echo.app.ui.player.components.formatQualityOptionSubtitle
import dev.brahmkshatriya.echo.app.ui.player.components.formatQualityOptionTitle
import dev.brahmkshatriya.echo.extensions.kmplayer.avPlayer
import dev.brahmkshatriya.echo.extensions.kmplayer.kmplayerBuiltInExtension
import dev.brahmkshatriya.echo.extensions.kmplayer.registerVideoSurface
import dev.brahmkshatriya.echo.models.Capability
import dev.brahmkshatriya.echo.models.ItemAction
import dev.brahmkshatriya.echo.offline.MusicRoot
import dev.brahmkshatriya.echo.offline.OFFLINE_EXTENSION_ID
import dev.brahmkshatriya.echo.offline.OfflineLibraryController
import dev.brahmkshatriya.echo.offline.offlineBuiltInExtension
import dev.brahmkshatriya.echo.offline.source.NativeLocalMusicSource
import dev.brahmkshatriya.echo.runCatchingNonCancellation
import kotlin.time.Duration.Companion.milliseconds
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import platform.AVFoundation.AVPlayer
import platform.Foundation.NSData
import platform.Foundation.NSHomeDirectory
import platform.Foundation.NSURL
import platform.posix.setenv

private const val SHUTDOWN_TIMEOUT_MS = 1_500L

/**
 * The SwiftUI app's only entry point into Echo's engine. Create it once, on the main thread.
 *
 * Every callback arrives on the main thread. [EchoAppRuntime]'s player session stays headless:
 * nothing here calls `attachUi()`, so the session itself flushes Compose snapshot writes and
 * [snapshotFlow] keeps emitting without a composition.
 *
 * [dataName] keeps storage and caches apart from the Compose desktop app, which may be installed too.
 */
class EchoMac(resourceRoot: String, dataName: String) {
    init {
        // Both are read lazily by the engine, so they have to be set before the runtime exists.
        setenv("COMPOSE_RESOURCE_ROOT", resourceRoot, 1)
        setenv("ECHO_DESKTOP_DIR_NAME", dataName, 1)
        // Says which engine this is, so native extensions made for another one are turned down.
        setenv("ECHO_RUNTIME_LOADER_HOST_MANIFEST", "$resourceRoot/../runtime-loader-host.properties", 1)
    }

    /** Null until the offline extension has loaded. */
    private val offline = MutableStateFlow<OfflineLibraryController?>(null)

    internal val runtime = EchoAppRuntime.create(
        playback = createPlaybackComponent(),
        builtInExtensions = listOf(
            kmplayerBuiltInExtension(),
            offlineBuiltInExtension(onController = { offline.value = it }),
        ),
        appId = dataName,
        // The shared "Echo Link Opener" helper belongs to the Compose app.
        syncPlatformLinks = false,
    )
    private val session = runtime.playback.session
    private val scope = session.scope
    private val audioReader =
        LocalAudioReader("${NSHomeDirectory()}/Library/Caches/$dataName/local_artwork")

    /** The track whose like was changed by hand, which a slower answer must not undo. */
    private var toggledLikeId: String? = null

    init {
        // The engine only asks whether a track is liked once its stream is loaded,
        // which leaves a paused track from the last session without an answer.
        scope.launch {
            snapshotFlow {
                val media = session.currentMedia
                Triple(media?.id, media?.isStreamResolved, media?.extensionId?.let { runtime.extensions.get(it)?.handle })
            }.distinctUntilChanged().collectLatest { loadPausedLike() }
        }
    }

    private suspend fun loadPausedLike() {
        toggledLikeId = null
        val media = session.currentMedia ?: return
        if (media.isStreamResolved || session.isPlaying) return
        val track = media.sourceTrack ?: return
        val handle = media.extensionId?.let { runtime.extensions.get(it)?.handle } ?: return
        if (Capability.Like !in handle.capabilities) return
        val isLiked = runCatchingNonCancellation {
            withContext(Dispatchers.Default) {
                // Some extensions keep the answer in the loaded track.
                handle.isLiked(if (Capability.TrackLoad in handle.capabilities) handle.loadTrack(track) else track)
            }
        }.getOrNull() ?: return
        if (session.currentMedia?.id == media.id && toggledLikeId != media.id) {
            session.setFavouriteLocal(media.id, isLiked)
        }
    }

    // region Observation

    fun observePlayer(onChange: (EchoPlayerState) -> Unit): EchoSubscription =
        observe(::playerState, onChange)

    fun observeTimeline(onChange: (EchoTimeline) -> Unit): EchoSubscription =
        observe(::timeline, onChange)

    /** Null while nothing is loaded. */
    fun observeAudioQuality(onChange: (EchoAudioQuality?) -> Unit): EchoSubscription =
        observe(::audioQuality, onChange)

    fun observeAudioOutputs(onChange: (EchoAudioOutputs) -> Unit): EchoSubscription {
        val job = scope.launch {
            session.audioOutputs.state.map { EchoAudioOutputs(it.options(), it.selectedDeviceId) }.distinctUntilChanged()
                .collect { onChange(it) }
        }
        return EchoSubscription { job.cancel() }
    }

    /** The player behind what is playing. It changes between songs, and may not have a picture. */
    fun observeVideoPlayer(onChange: (AVPlayer?) -> Unit): EchoSubscription =
        observe({ session.activeDeck }) { onChange(it?.avPlayer()) }

    /** Call while the video is on screen, and cancel the result when it no longer is. */
    fun showVideo(): EchoSubscription {
        val surface = session.activeDeck?.registerVideoSurface()
        return EchoSubscription { surface?.close() }
    }

    fun observeErrors(onChange: (List<EchoPlaybackError>) -> Unit): EchoSubscription =
        observe(
            {
                session.pendingErrors.map { EchoPlaybackError(it.id, it.header, it.title) }
            },
            onChange,
        )

    private fun <T> observe(read: () -> T, onChange: (T) -> Unit): EchoSubscription {
        val job = scope.launch {
            snapshotFlow(read).distinctUntilChanged().collect { onChange(it) }
        }
        return EchoSubscription { job.cancel() }
    }

    private fun playerState(): EchoPlayerState {
        val media = session.currentMedia
        // Files opened directly have no extension, so there is no page to go to.
        val extensionId = media?.extensionId?.takeIf { runtime.extensions.get(it) != null }
        val capabilities = extensionId?.let { runtime.extensions.get(it)?.handle?.capabilities }.orEmpty()
        val actions = media?.sourceTrack?.actions.orEmpty()
        return EchoPlayerState(
            entryId = session.currentEntryId,
            hasMedia = media != null,
            title = media?.title.orEmpty(),
            artist = media?.artist.orEmpty(),
            album = media?.album.orEmpty(),
            artworkUri = media?.artworkUri,
            artworkHeaders = media?.sourceTrack?.cover.displayHeaders(),
            trackKey = media?.sourceTrack?.let { trackKey(media.extensionId.orEmpty(), it) },
            albumLink = extensionId?.let { id -> media.sourceTrack?.album?.let { mediaLink(id, it) } },
            artistLinks = extensionId?.let { id ->
                media.sourceTrack?.artists.orEmpty().mapNotNull { mediaLink(id, it) }
            }.orEmpty(),
            sourceTitle = session.sourceFor(session.currentEntryId)?.title?.takeIf { it.isNotBlank() },
            isPlaying = session.isPlaying,
            isLoading = session.isLoading,
            canGoNext = session.nextEntryId() != null,
            canGoPrevious = media != null,
            isShuffled = session.shuffleEnabled,
            repeatMode = when (session.repeatMode) {
                RepeatMode.Off -> EchoRepeatMode.Off
                RepeatMode.All -> EchoRepeatMode.All
                RepeatMode.One -> EchoRepeatMode.One
            },
            volume = session.volume.floatValue,
            canLike = media?.sourceTrack != null && Capability.Like in capabilities,
            isLiked = session.isFavourite(session.currentEntryId),
            canStartRadio = Capability.Radio in capabilities && ItemAction.Radio in actions,
            canShare = Capability.Share in capabilities && ItemAction.Share in actions,
        )
    }

    private fun audioQuality(): EchoAudioQuality? {
        val entryId = session.currentEntryId
        val media = session.currentMedia ?: return null
        val current = session.qualityFor(entryId) ?: return null
        val live = session.audioInfoFor(entryId)
        val options = media.availableQualities
        return EchoAudioQuality(
            label = resolveAudioQualityInfo(current, live).pillLabel(),
            options = options.map { option ->
                val isPlaying = option.id == current.id
                val info = resolveAudioQualityInfo(option, live.takeIf { isPlaying })
                val title = formatQualityOptionTitle(option, info)
                EchoAudioQualityOption(
                    id = option.id,
                    title = title,
                    details = formatQualityOptionSubtitle(option, info, title, isPlayingViaAuto = false),
                    isPlaying = isPlaying,
                )
            },
            canUseAuto = options.size > 1,
            isAuto = session.isAutoQualityActiveFor(entryId),
        )
    }

    private fun timeline(): EchoTimeline {
        val state = session.activeTimeline?.second
        return EchoTimeline(
            entryId = session.currentEntryId,
            positionMs = state?.positionMs?.toDouble() ?: 0.0,
            durationMs = state?.durationMs?.toDouble() ?: 0.0,
        )
    }

    /** The colours Echo picks from a cover, given as the pixels of a [PixelImage]. Null if that fails. */
    fun coverColors(pixels: NSData, width: Int, height: Int, onResult: (EchoCoverColors?) -> Unit) {
        scope.launch {
            val colors = withContext(Dispatchers.Default) {
                runCatching { coverColors(PixelImage(pixels, width, height)) }.getOrNull()
            }
            onResult(colors)
        }
    }

    /** Colours made from [seed], for when there is no cover. */
    fun plainColors(seed: Int): EchoCoverColors = coverColors(seed)

    // endregion

    val settings = EchoSettings(runtime, scope)

    val extensions = EchoExtensions(runtime, scope, ::selectSource)

    val fluid: EchoFluid by lazy { EchoFluid(session, scope) }

    val lyrics: EchoLyrics by lazy { EchoLyrics(runtime, scope) }

    // region Queue

    /** The whole queue in playing order, including what already played. */
    fun observeQueue(onChange: (List<EchoQueueItem>) -> Unit): EchoSubscription =
        observe(
            {
                session.entries.map { entry ->
                    val media = entry.media
                    val track = media.sourceTrack
                    val extensionId = media.extensionId?.takeIf { runtime.extensions.get(it) != null }
                    EchoQueueItem(
                        id = entry.id,
                        title = media.title,
                        artist = media.artist,
                        album = media.album,
                        artworkUri = media.artworkUri,
                        artworkHeaders = track?.cover.displayHeaders(),
                        albumLink = extensionId?.let { id -> track?.album?.let { mediaLink(id, it) } },
                        artistLinks = extensionId?.let { id ->
                            track?.artists.orEmpty().mapNotNull { mediaLink(id, it) }
                        }.orEmpty(),
                    )
                }
            },
            onChange,
        )

    fun playQueueItem(id: Int) {
        session.selectEntry(id)
        session.play()
    }

    /** [toIndex] is the item's place once moved. */
    fun moveQueueItem(id: Int, toIndex: Int) = session.moveQueueEntry(id, toIndex)

    fun removeQueueItem(id: Int) = session.removeQueueEntries(setOf(id))

    fun clearUpcoming() = session.clearUpcoming()

    /** Fetches more of a paged album or playlist. Does nothing when there is no more. */
    fun loadMoreQueue() {
        session.queues.lastOrNull()?.let { session.requestQueueLoadMore(it.id) }
    }

    // endregion

    // region Feeds

    private val viewModels = ViewModelStore()

    /** Created on first use, like the Compose app's tabs, and kept until [shutdown]. */
    val home: EchoFeed by lazy {
        mainFeed("home", HomeViewModel(runtime.extensions), Capability.HomeFeed, QueueMainTab.Home)
    }

    val library: EchoFeed by lazy {
        mainFeed("library", LibraryViewModel(runtime.extensions), Capability.LibraryFeed, QueueMainTab.Library)
    }

    /** Created on first use, like [home]. */
    val search: EchoSearch by lazy {
        val viewModel = SearchViewModel(runtime.extensions)
        viewModels.put("search", viewModel)
        EchoSearch(runtime, scope, viewModel)
    }

    private fun mainFeed(
        key: String,
        viewModel: ExtensionFeedScreenViewModel,
        capability: Capability,
        tab: QueueMainTab,
    ): EchoFeed {
        viewModels.put(key, viewModel)
        return EchoFeed(runtime, scope, MainFeedModel(runtime.extensions, viewModel, capability, tab))
    }

    /** Opens the feed behind a "See All" link or a category. Call [EchoFeed.close] when it leaves the screen. */
    fun openFeed(link: EchoFeedLink): EchoFeed {
        val key = "feed:${nextFeedId++}"
        val viewModel = FeedPageViewModel(runtime.extensions, link.extensionId, link.ref)
        viewModels.put(key, viewModel)
        return EchoFeed(runtime, scope, FeedPageModel(runtime.extensions, viewModel, link)) {
            // Replacing a stored view model clears the old one.
            viewModels.put(key, ClosedFeed())
        }
    }

    /** Opens an album, artist or playlist. Call [EchoMediaPage.close] when it leaves the screen. */
    fun openMedia(link: EchoMediaLink): EchoMediaPage {
        val key = "media:${nextFeedId++}"
        val viewModel = MediaViewModel(runtime.extensions, link.extensionId, link.item, initiallyLoaded = false)
        viewModels.put(key, viewModel)
        return EchoMediaPage(runtime, scope, viewModel, link.extensionId) {
            viewModels.put(key, ClosedFeed())
        }
    }

    private var nextFeedId = 0

    /** Extensions that can fill Home and Library. */
    fun observeSources(onChange: (List<EchoSource>) -> Unit): EchoSubscription =
        observe(
            {
                val selected = runtime.extensions.selectedContentExtension?.id
                runtime.extensions.contentExtensions.map { EchoSource(it.id, it.name, it.id == selected, it.id == OFFLINE_EXTENSION_ID) }
            },
            onChange,
        )

    fun selectSource(id: String) {
        scope.launch {
            runtime.extensions.selectContentExtension(id).onFailure {
                session.reportError("Could not switch extension", it, entryId = null, extensionId = id, header = "Extension Error")
            }
        }
    }

    /** Emits nothing until the local library is ready. */
    @OptIn(ExperimentalCoroutinesApi::class)
    fun observeMusicFolders(onChange: (EchoMusicFolders) -> Unit): EchoSubscription {
        val job = scope.launch {
            offline.filterNotNull()
                .flatMapLatest { controller ->
                    combine(controller.roots, controller.scanState) { roots, scan ->
                        EchoMusicFolders(roots.map { it.toFolder() }, scan.isScanning, scan.scannedFiles, scan.totalFiles)
                    }
                }
                .distinctUntilChanged()
                .collect { onChange(it) }
        }
        return EchoSubscription { job.cancel() }
    }

    /** Adds a folder to the local library, switches to that library and scans the folder. */
    fun addMusicFolder(path: String) {
        selectSource(OFFLINE_EXTENSION_ID)
        scope.launch {
            try {
                offline.filterNotNull().first().addRoot(NativeLocalMusicSource.rootForPath(path))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                session.reportError(
                    "Could not add the music folder", e,
                    entryId = null, extensionId = OFFLINE_EXTENSION_ID, header = "Library Error",
                )
            }
        }
    }

    /** Takes a folder out of the local library. The files stay where they are. */
    fun removeMusicFolder(id: String) {
        scope.launch {
            try {
                offline.filterNotNull().first().removeRoot(id)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                session.reportError(
                    "Could not remove the music folder", e,
                    entryId = null, extensionId = OFFLINE_EXTENSION_ID, header = "Library Error",
                )
            }
        }
    }

    private fun MusicRoot.toFolder() =
        EchoMusicFolder(id, label, NSURL.URLWithString(uri)?.path ?: uri)

    // endregion

    // region Playback

    /** Replaces the queue with [paths]. [onResult] gets false when none of them can be played. */
    fun playLocalFiles(paths: List<String>, onResult: (Boolean) -> Unit) {
        val playable = paths.filter { isPlayableAudioFile(it.substringAfterLast('/')) || videoMimeType(it) != null }
        if (playable.isEmpty()) {
            onResult(false)
            return
        }
        scope.launch {
            val files = playable.map { audioReader.read(it) }
            runtime.playbackBridge.ensureReadyForPlayback()
            onResult(session.playLocalAudioFiles(files))
        }
    }

    fun togglePlayPause() = session.togglePlayPause()

    fun next() = session.next()

    fun previous() = session.previous()

    fun seekTo(positionMs: Double) = session.seekTo(positionMs.toFloat())

    fun toggleShuffle() = session.setShuffle(!session.shuffleEnabled)

    /** Off, then all, then one. */
    fun cycleRepeatMode() {
        session.repeatMode = session.repeatMode.next()
    }

    /** The extension is told in the background. The like is undone if that fails. */
    fun toggleLike() {
        val entryId = session.currentEntryId
        toggledLikeId = session.currentMedia?.id
        session.setFavourite(entryId, !session.isFavourite(entryId))
    }

    fun startTrackRadio() {
        val media = session.currentMedia ?: return
        val extensionId = media.extensionId ?: return
        val track = media.sourceTrack ?: return
        scope.launch {
            runtime.playbackBridge.startRadio(extensionId, track).onFailure {
                session.reportError("Could not start radio", it, extensionId = extensionId, header = "Extension Error")
            }
        }
    }

    /** [onUrl] is not called when the extension has no link for the track. */
    fun fetchTrackUrl(onUrl: (String) -> Unit) {
        val media = session.currentMedia ?: return
        val extensionId = media.extensionId ?: return
        val track = media.sourceTrack ?: return
        val handle = runtime.extensions.get(extensionId)?.handle ?: return
        scope.launch {
            try {
                handle.shareUrl(track).takeIf { it.isNotBlank() }?.let(onUrl)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                session.reportError(
                    "Could not share '${track.title}'", e, extensionId = extensionId, header = "Extension Error",
                )
            }
        }
    }

    fun selectAudioQuality(id: String) = session.selectQuality(session.currentEntryId, id)

    /** Null follows the system. */
    fun selectAudioOutput(id: String?) = session.selectAudioOutput(id)

    fun selectAutoAudioQuality() = session.selectAutoQuality(session.currentEntryId)

    fun setVolume(volume: Float) = session.setVolume(volume.coerceIn(0f, 1f))

    fun dismissError(id: Long) = session.dismissError(id)

    // endregion

    /**
     * Installs an extension package from disk, replacing an older version of it, and switches to it
     * when it can fill Home or Library. Failures arrive through [observeErrors].
     */
    fun installExtension(path: String, onFinished: () -> Unit) {
        scope.launch {
            runtime.extensions.installLocalFilePath(path)
                .onSuccess { installed ->
                    installed.firstOrNull { it.isOpenableContent }?.let { selectSource(it.id) }
                }
                .onFailure {
                    session.reportError(
                        "Could not add “${path.substringAfterLast('/')}”", it,
                        entryId = null, extensionId = null, header = "Extension Error",
                    )
                }
            onFinished()
        }
    }

    fun setAppInForeground(foreground: Boolean) =
        runtime.extensions.setAppInForeground(foreground)

    /** Saves the playback position and stops helper processes. Call before the app terminates. */
    fun shutdown(onFinished: () -> Unit) {
        viewModels.clear()
        // The session scope is cancelled while closing, so this has to outlive it.
        kotlinx.coroutines.MainScope().launch {
            val finished = withTimeoutOrNull(SHUTDOWN_TIMEOUT_MS.milliseconds) {
                runtime.closeAndJoin()
                true
            }
            if (finished != true) runtime.close()
            onFinished()
        }
    }
}
