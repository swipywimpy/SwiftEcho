package dev.brahmkshatriya.echo.mac

import dev.brahmkshatriya.echo.app.ui.player.song.lyrics.LineLyric
import dev.brahmkshatriya.echo.app.ui.player.song.lyrics.Lyrics
import dev.brahmkshatriya.echo.app.ui.player.song.lyrics.LyricsPosition
import dev.brahmkshatriya.echo.app.ui.player.song.lyrics.TimedToken
import dev.brahmkshatriya.echo.app.ui.player.song.lyrics.Translation
import dev.brahmkshatriya.echo.app.ui.player.song.lyrics.WordsLyric
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class EchoLyricsTest {
    @Test
    fun plainTextBecomesUntimedLines() {
        val lines = Lyrics.Simple("\n first \n\nsecond\n").toLines()
        assertEquals(listOf("first", "", "second"), lines.map { it.text })
        assertTrue(lines.all { it.startMs == 0.0 && it.words.isEmpty() })
    }

    @Test
    fun timedLinesKeepTheirTimeTranslationAndSide() {
        val line = Lyrics.Line(
            listOf(LineLyric(1500, 2000, " hola ", listOf(Translation("en", "hello")), LyricsPosition.End)),
        ).toLines().single()
        assertEquals(1500.0, line.startMs)
        assertEquals("hola", line.text)
        assertEquals("hello", line.translation)
        assertTrue(line.isTrailing)
    }

    /** The app colours the line word by word, so the words have to add up to its text. */
    @Test
    fun wordsJoinToTheLine() {
        val tokens = listOf(TimedToken("one", 0, 400, " "), TimedToken("two", 400, 900))
        val line = Lyrics.Word(listOf(WordsLyric(0, 900, tokens))).toLines().single()
        assertEquals("one two", line.text)
        assertEquals(line.text, line.words.joinToString("") { it.text })
        assertEquals(400.0, line.words[1].startMs)
        assertNull(line.backgroundVocals)
    }
}
