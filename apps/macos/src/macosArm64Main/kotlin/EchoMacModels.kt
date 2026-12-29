package dev.brahmkshatriya.echo.mac

/** Plain snapshots handed to Swift. They never expose Compose state or engine types. */
data class EchoPlayerState(
    val entryId: Int,
    val hasMedia: Boolean,
    val title: String,
    val artist: String,
    val album: String,
    val artworkUri: String?,
    val artworkHeaders: Map<String, String>,
    /** Matches [EchoMediaCard.trackKey] for the track that is loaded. */
    val trackKey: String?,
    val albumLink: EchoMediaLink?,
    val artistLinks: List<EchoMediaLink>,
    /** What the queue was started from, like an album or a playlist. */
    val sourceTitle: String?,
    val isPlaying: Boolean,
    val isLoading: Boolean,
    val canGoNext: Boolean,
    val canGoPrevious: Boolean,
    val isShuffled: Boolean,
    val repeatMode: EchoRepeatMode,
    /** From 0 to 1. */
    val volume: Float,
    val canLike: Boolean,
    val isLiked: Boolean,
    val canStartRadio: Boolean,
    val canShare: Boolean,
)

/** What the current track plays at, and what else its source offers. */
data class EchoAudioQuality(
    /** Short, like "160 kbps". */
    val label: String,
    val options: List<EchoAudioQualityOption>,
    /** Auto is only a choice when there are several options. */
    val canUseAuto: Boolean,
    val isAuto: Boolean,
)

data class EchoAudioQualityOption(
    val id: String,
    val title: String,
    val details: String?,
    /** The one playing, whether it was picked by hand or by Auto. */
    val isPlaying: Boolean,
)

/** Where sound can go. */
data class EchoAudioOutputs(
    /** Empty when the system alone decides. */
    val devices: List<EchoOption>,
    /** Null follows the system. */
    val selectedId: String?,
)

enum class EchoRepeatMode { Off, All, One }

data class EchoTimeline(
    val entryId: Int,
    val positionMs: Double,
    val durationMs: Double,
)

data class EchoQueueItem(
    val id: Int,
    val title: String,
    val artist: String,
    val album: String,
    val artworkUri: String?,
    val artworkHeaders: Map<String, String>,
    val albumLink: EchoMediaLink?,
    val artistLinks: List<EchoMediaLink>,
)

data class EchoPlaybackError(
    val id: Long,
    val header: String,
    val title: String,
)

/** Handle returned by every `observe…` call. Cancelling stops further callbacks. */
class EchoSubscription internal constructor(private val onCancel: () -> Unit) {
    fun cancel() = onCancel()
}
