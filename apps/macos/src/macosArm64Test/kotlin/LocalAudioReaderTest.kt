@file:OptIn(ExperimentalForeignApi::class)

package dev.brahmkshatriya.echo.mac

import dev.brahmkshatriya.echo.app.playback.LocalAudioFile
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.addressOf
import kotlinx.cinterop.usePinned
import kotlinx.coroutines.runBlocking
import platform.Foundation.NSFileManager
import platform.Foundation.NSTemporaryDirectory
import platform.Foundation.NSUUID
import platform.posix.fclose
import platform.posix.fopen
import platform.posix.fwrite
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class LocalAudioReaderTest {
    private val folder = NSTemporaryDirectory() + "SwiftEchoTests-" + NSUUID().UUIDString

    @BeforeTest
    fun createFolder() {
        NSFileManager.defaultManager.createDirectoryAtPath(folder, true, null, null)
    }

    @AfterTest
    fun removeFolder() {
        NSFileManager.defaultManager.removeItemAtPath(folder, null)
    }

    @Test
    fun readsTags() {
        val song = read("tagged #1.mp3", id3("TIT2" to "Orange", "TPE1" to "Someone", "TALB" to "Colours"))
        assertEquals("Orange", song.title)
        assertEquals("Someone", song.artist)
        assertEquals("Colours", song.album)
        // A raw "#" would cut the address short.
        assertEquals(true, song.uri.endsWith("tagged%20%231.mp3"))
    }

    @Test
    fun brokenFilesStillGiveSomethingToPlay() {
        val song = read("broken.mp3", ByteArray(64) { 7 })
        assertEquals("broken.mp3", song.fileName)
        assertNull(song.title)
        assertNull(song.artworkUri)
    }

    @Test
    fun missingFilesDoNotCrash() {
        val song = runBlocking { LocalAudioReader("$folder/covers").read("$folder/missing.mp3") }
        assertNull(song.title)
    }

    @Test
    fun videosAreToldFromSongs() {
        assertEquals("video/quicktime", videoMimeType("Clip.MOV"))
        assertEquals("video/mp4", read("clip.mp4", ByteArray(64)).mimeType)
        assertNull(videoMimeType("song.m4a"))
    }

    private fun read(name: String, bytes: ByteArray): LocalAudioFile {
        val path = "$folder/$name"
        val file = checkNotNull(fopen(path, "wb"))
        bytes.usePinned { fwrite(it.addressOf(0), 1u, bytes.size.toULong(), file) }
        fclose(file)
        return runBlocking { LocalAudioReader("$folder/covers").read(path) }
    }

    /** An ID3v2.3 tag with text frames, followed by silence. */
    private fun id3(vararg frames: Pair<String, String>): ByteArray {
        val body = frames.fold(ByteArray(0)) { all, (id, text) ->
            val content = byteArrayOf(0) + text.encodeToByteArray()
            all + id.encodeToByteArray() + byteArrayOf(0, 0, 0, content.size.toByte(), 0, 0) + content
        }
        return "ID3".encodeToByteArray() + byteArrayOf(3, 0, 0, 0, 0, 0, body.size.toByte()) + body + ByteArray(256)
    }
}
