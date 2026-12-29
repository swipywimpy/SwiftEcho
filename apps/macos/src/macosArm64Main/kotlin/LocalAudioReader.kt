@file:OptIn(ExperimentalForeignApi::class, BetaInteropApi::class)

package dev.brahmkshatriya.echo.mac

import dev.brahmkshatriya.echo.app.playback.LocalAudioFile
import dev.brahmkshatriya.echo.app.playback.guessAudioMimeType
import dev.brahmkshatriya.echo.offline.audio.AudioMetadata
import dev.brahmkshatriya.echo.offline.audio.AudioMetadataParser
import dev.brahmkshatriya.echo.offline.audio.RandomAccessSource
import dev.brahmkshatriya.echo.runCatchingNonCancellation
import kotlinx.cinterop.BetaInteropApi
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.addressOf
import kotlinx.cinterop.convert
import kotlinx.cinterop.usePinned
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.IO
import kotlinx.coroutines.withContext
import platform.Foundation.NSData
import platform.Foundation.NSFileHandle
import platform.Foundation.NSFileManager
import platform.Foundation.NSURL
import platform.Foundation.closeFile
import platform.Foundation.create
import platform.Foundation.fileHandleForReadingAtPath
import platform.Foundation.seekToEndOfFile
import platform.Foundation.writeToFile
import platform.posix.memcpy

/** Reads tags and embedded artwork with the offline extension's parsers, then builds queue input. */
internal class LocalAudioReader(private val artworkDirectory: String) {

    suspend fun read(path: String): LocalAudioFile = withContext(Dispatchers.IO) {
        val fileName = path.substringAfterLast('/')
        var metadata: AudioMetadata? = null
        var artworkUri: String? = null
        FileHandleSource.open(path)?.use { source ->
            // Unreadable tags must not stop a playable file from playing.
            metadata = runCatchingNonCancellation {
                AudioMetadataParser.parse(source, fileName)
            }.getOrNull()
            artworkUri = metadata?.artwork?.let { ref ->
                runCatchingNonCancellation {
                    AudioMetadataParser.extractArtwork(source, ref)?.let { art ->
                        storeArtwork(art.bytes, art.contentHash, art.mimeType)
                    }
                }.getOrNull()
            }
        }
        LocalAudioFile(
            uri = fileUri(path),
            fileName = fileName,
            mimeType = videoMimeType(fileName) ?: guessAudioMimeType(fileName),
            title = metadata?.takeUnless { it.titleFromFilename }?.title,
            artist = metadata?.artists.orEmpty().joinToString(", "),
            album = metadata?.album.orEmpty(),
            artworkUri = artworkUri,
            durationMs = metadata?.durationMs,
        )
    }

    private fun storeArtwork(bytes: ByteArray, hash: String, mimeType: String): String? {
        val manager = NSFileManager.defaultManager
        val target = "$artworkDirectory/$hash.${mimeType.substringAfter('/')}"
        if (!manager.fileExistsAtPath(target)) {
            manager.createDirectoryAtPath(
                path = artworkDirectory,
                withIntermediateDirectories = true,
                attributes = null,
                error = null,
            )
            val written = bytes.usePinned { pinned ->
                NSData.create(bytes = pinned.addressOf(0), length = bytes.size.convert())
                    .writeToFile(target, atomically = true)
            }
            if (!written) return null
        }
        return fileUri(target)
    }

    private fun fileUri(path: String): String =
        NSURL.fileURLWithPath(path).absoluteString ?: "file://$path"
}

/** Null for everything but the video files macOS can play. */
internal fun videoMimeType(fileName: String): String? = when (fileName.substringAfterLast('.', "").lowercase()) {
    "mp4" -> "video/mp4"
    "m4v" -> "video/x-m4v"
    "mov" -> "video/quicktime"
    else -> null
}

private class FileHandleSource(
    private val handle: NSFileHandle,
    override val size: Long,
) : RandomAccessSource {
    override suspend fun readAt(offset: Long, length: Int): ByteArray {
        if (length <= 0 || offset < 0L || offset >= size) return ByteArray(0)
        if (!handle.seekToOffset(offset.toULong(), error = null)) return ByteArray(0)
        val data = handle.readDataUpToLength(length.convert(), error = null) ?: return ByteArray(0)
        val count = data.length.toInt()
        if (count == 0) return ByteArray(0)
        return ByteArray(count).also { out ->
            out.usePinned { memcpy(it.addressOf(0), data.bytes, data.length) }
        }
    }

    override fun close() = handle.closeFile()

    companion object {
        fun open(path: String): FileHandleSource? {
            val handle = NSFileHandle.fileHandleForReadingAtPath(path) ?: return null
            return FileHandleSource(handle, handle.seekToEndOfFile().toLong())
        }
    }
}
