package dev.brahmkshatriya.echo.mac

import androidx.compose.runtime.snapshotFlow
import dev.brahmkshatriya.echo.app.extensions.EchoAppRuntime
import dev.brahmkshatriya.echo.app.playback.ReplayGainConfig
import dev.brahmkshatriya.echo.app.settings.AppSettingsSnapshot
import dev.brahmkshatriya.echo.app.settings.ReplayGainMode
import dev.brahmkshatriya.echo.app.settings.StreamQualityPreference
import dev.brahmkshatriya.echo.app.settings.createAppSettingsStore
import dev.brahmkshatriya.kaudiooutput.AudioOutputSelection
import dev.brahmkshatriya.kaudiooutput.AudioOutputState
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.launch

/** One entry of a menu. [id] is what the setter takes. */
data class EchoOption(val id: String, val title: String, val summary: String?)

data class EchoSettingsState(
    val streamQuality: String,
    val fadeSeconds: Int,
    val keepsQueue: Boolean,
    val startsRadio: Boolean,
    val replayGainMode: String,
    val preampDb: Int,
    val untaggedPreampDb: Int,
    val preventsClipping: Boolean,
    /** Empty when the system alone decides where sound goes. */
    val outputs: List<EchoOption>,
    /** Null follows the system. */
    val outputId: String?,
)

/** The playback settings the Compose app has too, saved in the same format. */
class EchoSettings internal constructor(
    private val runtime: EchoAppRuntime,
    private val scope: CoroutineScope,
) {
    private val session = runtime.playback.session
    private val store = createAppSettingsStore(runtime.extensions)
    private val loaded = snapshotFlow { store.snapshot.takeIf { store.loaded } }.filterNotNull()

    init {
        scope.launch { store.load() }
        // The Compose app does this from its UI.
        scope.launch { loaded.distinctUntilChanged().collect(::apply) }
    }

    val streamQualities = StreamQualityPreference.entries.map { EchoOption(it.name, it.label, it.summary) }
    val replayGainModes = ReplayGainMode.entries.map { EchoOption(it.name, it.label, it.summary) }

    fun observe(onChange: (EchoSettingsState) -> Unit): EchoSubscription {
        val job = scope.launch {
            combine(loaded, session.audioOutputs.state) { settings, output ->
                EchoSettingsState(
                    streamQuality = settings.streamQuality.name,
                    fadeSeconds = settings.audioFadeSeconds,
                    keepsQueue = settings.keepPlayerQueue,
                    startsRadio = settings.autoStartRadio,
                    replayGainMode = settings.replayGainMode.name,
                    preampDb = settings.replayGainPreampDb,
                    untaggedPreampDb = settings.replayGainFallbackPreampDb,
                    preventsClipping = settings.replayGainPreventClipping,
                    outputs = output.options(),
                    outputId = output.selectedDeviceId,
                )
            }.distinctUntilChanged().collect { onChange(it) }
        }
        return EchoSubscription { job.cancel() }
    }

    fun setStreamQuality(id: String) = store.update { it.copy(streamQuality = StreamQualityPreference.valueOf(id)) }

    fun setFadeSeconds(seconds: Int) = store.update { it.copy(audioFadeSeconds = seconds) }

    fun setKeepsQueue(enabled: Boolean) = store.update { it.copy(keepPlayerQueue = enabled) }

    fun setStartsRadio(enabled: Boolean) = store.update { it.copy(autoStartRadio = enabled) }

    fun setReplayGainMode(id: String) = store.update { it.copy(replayGainMode = ReplayGainMode.valueOf(id)) }

    fun setPreampDb(db: Int) = store.update { it.copy(replayGainPreampDb = db) }

    fun setUntaggedPreampDb(db: Int) = store.update { it.copy(replayGainFallbackPreampDb = db) }

    fun setPreventsClipping(enabled: Boolean) = store.update { it.copy(replayGainPreventClipping = enabled) }

    fun setOutput(id: String?) = session.selectAudioOutput(id)

    private fun apply(settings: AppSettingsSnapshot) {
        val bridge = runtime.playbackBridge
        bridge.preferredStreamQuality = settings.streamQuality
        bridge.autoStartRadio = settings.autoStartRadio
        bridge.setKeepPlayerQueue(settings.keepPlayerQueue)
        session.engine.setAudioFadeDurationMs(settings.audioFadeSeconds * 1_000L)
        session.engine.setReplayGainConfig(
            ReplayGainConfig(
                mode = settings.replayGainMode,
                preampDb = settings.replayGainPreampDb,
                fallbackPreampDb = settings.replayGainFallbackPreampDb,
                preventClipping = settings.replayGainPreventClipping,
            ),
        )
    }
}

/** Empty when the system alone decides where sound goes. */
internal fun AudioOutputState.options(): List<EchoOption> =
    if (selection == AudioOutputSelection.Direct) devices.map { EchoOption(it.id, it.name, null) } else emptyList()
