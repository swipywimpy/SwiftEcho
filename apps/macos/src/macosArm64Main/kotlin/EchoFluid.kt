@file:OptIn(ExperimentalForeignApi::class)

package dev.brahmkshatriya.echo.mac

import dev.brahmkshatriya.echo.app.platform.DeviceMotion
import dev.brahmkshatriya.echo.app.playback.PlayerBeatPlayback
import dev.brahmkshatriya.echo.app.playback.PlayerSession
import dev.brahmkshatriya.echo.app.ui.components.FluidFlowState
import androidx.compose.runtime.snapshotFlow
import kotlinx.cinterop.COpaquePointer
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.FloatVar
import kotlinx.cinterop.reinterpret
import kotlinx.cinterop.set
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import kotlin.random.Random
import kotlin.time.TimeSource

/** The movement behind the Shader player style, which follows the music's beat. Use it on the main thread. */
class EchoFluid internal constructor(private val session: PlayerSession, private val scope: CoroutineScope) {
    private val flow = FluidFlowState(initialElapsedSeconds = Random.nextFloat() * 600f)
    private val start = TimeSource.Monotonic.markNow()
    private val still = DeviceMotion()
    private var beat: PlayerBeatPlayback? = null
    private var job: Job? = null
    private var listeners = 0

    /** Listening for the beat costs some work, so every view that called this must [stop] once it is hidden. */
    fun start() {
        if (listeners++ > 0) return
        session.engine.setAudioAnalyzerActive(true)
        job = scope.launch {
            snapshotFlow { session.currentEntryId }.collectLatest { entryId ->
                coroutineScope {
                    beat = PlayerBeatPlayback(this, session, entryId) { true }
                    awaitCancellation()
                }
            }
        }
    }

    fun stop() {
        if (--listeners > 0) return
        job?.cancel()
        job = null
        beat = null
        session.engine.setAudioAnalyzerActive(false)
    }

    /** Moves on by [deltaSeconds] and writes [VALUE_COUNT] floats to [output], in the order the shader reads them. */
    fun advance(deltaSeconds: Float, output: COpaquePointer) {
        flow.update(still, deltaSeconds, beat?.level(start.elapsedNow().inWholeNanoseconds) ?: 0f)
        val values = output.reinterpret<FloatVar>()
        var index = 0
        fun put(vararg numbers: Float) = numbers.forEach { values[index++] = it }
        with(flow) {
            put(tilt.x, tilt.y, cameraOffset.x, cameraOffset.y, cameraAngle)
            put(phaseAX, phaseAY, phaseBX, phaseBY, phaseCX, phaseCY, morphAngle)
            put(foldGain, bassEnergy)
            put(vortex0X, vortex0Y, vortex0Spin, vortex1X, vortex1Y, vortex1Spin)
            put(*deformation)
        }
        check(index == VALUE_COUNT)
    }

    companion object {
        const val VALUE_COUNT = 118
    }
}
