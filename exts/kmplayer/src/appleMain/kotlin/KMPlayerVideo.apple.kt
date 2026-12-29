package dev.brahmkshatriya.echo.extensions.kmplayer

import dev.brahmkshatriya.echo.app.playback.PlayerDeck
import dev.brahmkshatriya.kmplayer.KMResult
import dev.brahmkshatriya.kmplayer.avPlayer
import platform.AVFoundation.AVPlayer

/** What this deck plays with, for apps that show its video without Compose. */
fun PlayerDeck.avPlayer(): AVPlayer? = (this as? KMPlayerDeck)?.kmPlayer?.avPlayer

/** Tells the player that its video is on screen, until the result is closed. [KMPlayerEngine.VideoSurface] does the same. */
fun PlayerDeck.registerVideoSurface(): AutoCloseable? =
    ((this as? KMPlayerDeck)?.kmPlayer?.registerVideoSurface() as? KMResult.Success)?.value
