package app.piko.piko

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class CaptionPlanTest {
    private fun track(
        mode: String? = null,
        words: List<List<Any?>>? = null,
        look: Map<String, Any?>? = null,
        text: String = "hello big world",
        start: Int = 1000,
        end: Int = 4000,
    ): Map<String, Any?> = mapOf(
        "style" to buildMap<String, Any?> {
            put("size", 44.0); put("color", "white"); put("bold", true); put("background", false); put("y", .78)
            if (mode != null) put("mode", mode)
            if (look != null) put("look", look)
            put("highlight", 0xFF00FF00L)
        },
        "captions" to listOf(buildMap<String, Any?> {
            put("id", "a"); put("startMs", start); put("endMs", end); put("text", text)
            if (words != null) put("words", words)
        }),
    )

    private val spoken = listOf(listOf("hello", 1100, 1500), listOf("big", 2000, 2400), listOf("world", 3000, 3500))

    @Test fun oldStyleWithoutNewKeysIsOneSpecPerCaption() {
        val specs = CaptionPlan.read(track(), 10_000_000)
        assertEquals(1, specs.size)
        assertEquals(1_000_000L, specs[0].window.startUs)
        assertEquals(4_000_000L, specs[0].window.endUs)
        assertTrue(specs[0].marks.isEmpty())
    }

    @Test fun karaokeFillsWordsAsTheyAreSaid() {
        val specs = CaptionPlan.read(track("karaoke", spoken), 10_000_000)
        assertEquals(3, specs.size)
        // The first piece starts with the caption, the others at their word.
        assertEquals(listOf(1_000_000L, 2_000_000L, 3_000_000L), specs.map { it.window.startUs })
        assertEquals(listOf(2_000_000L, 3_000_000L, 4_000_000L), specs.map { it.window.endUs })
        assertEquals(listOf(WordMark(0, 1, 0xFF00FF00.toInt())), specs[0].marks)
        assertEquals(listOf(WordMark(0, 3, 0xFF00FF00.toInt())), specs[2].marks)
        assertTrue(specs.all { it.text == "hello big world" })
    }

    @Test fun spotlightLightsOnlyTheCurrentWord() {
        val specs = CaptionPlan.read(track("spotlight", spoken), 10_000_000)
        assertEquals(listOf(WordMark(1, 2, 0xFF00FF00.toInt())), specs[1].marks)
    }

    @Test fun buildUpHidesTheWordsNotYetSaid() {
        val specs = CaptionPlan.read(track("build", spoken), 10_000_000)
        assertEquals(listOf(WordMark(1, 3, 0)), specs[0].marks)
        assertEquals(listOf(WordMark(2, 3, 0)), specs[1].marks)
        assertTrue(specs[2].marks.isEmpty())
    }

    @Test fun wordPopShowsOneWordAtATime() {
        val specs = CaptionPlan.read(track("pop", spoken), 10_000_000)
        assertEquals(listOf("hello", "big", "world"), specs.map { it.text })
    }

    @Test fun captionsWithoutRecognisedTimesSpreadTheWordsByLength() {
        val specs = CaptionPlan.read(track("karaoke", null, text = "aa bbbbbb cc", start = 0, end = 1300), 10_000_000)
        assertEquals(3, specs.size)
        // weights 3, 7, 3 of 13
        assertEquals(0L, specs[0].window.startUs)
        assertEquals(300_000L, specs[1].window.startUs)
        assertEquals(1_000_000L, specs[2].window.startUs)
        assertEquals(1_300_000L, specs[2].window.endUs)
    }

    @Test fun windowsNeverOverlapAndStayInTheCaption() {
        val messy = listOf(listOf("hello", 900, 1500), listOf("big", 900, 2400), listOf("world", 9000, 9500))
        val specs = CaptionPlan.read(track("karaoke", messy), 10_000_000)
        TitleTiming(specs.map { it.window }) // throws if they overlap or are empty
        assertTrue(specs.first().window.startUs >= 1_000_000L)
        assertTrue(specs.last().window.endUs <= 4_000_000L)
    }

    @Test fun theVideoEndCutsWordWindows() {
        val specs = CaptionPlan.read(track("karaoke", spoken), 2_500_000)
        assertEquals(2, specs.size)
        assertEquals(2_500_000L, specs.last().window.endUs)
    }

    @Test fun wordEffectsTurnOffEntranceAnimationsButPopKeepsThem() {
        val look = mapOf("animIn" to "scale", "animInMs" to 160)
        assertEquals("none", CaptionPlan.read(track("karaoke", spoken, look), 10_000_000)[0].look.animIn)
        assertEquals("scale", CaptionPlan.read(track("pop", spoken, look), 10_000_000)[0].look.animIn)
        assertEquals("scale", CaptionPlan.read(track("line", null, look), 10_000_000)[0].look.animIn)
    }

    @Test fun aSingleWordIsJustShownAsALine() {
        val specs = CaptionPlan.read(track("karaoke", null, text = "wow"), 10_000_000)
        assertEquals(1, specs.size)
    }

    @Test(expected = IllegalArgumentException::class) fun wordCountMustMatchTheText() {
        CaptionPlan.read(track("karaoke", spoken.take(2)), 10_000_000)
    }

    @Test(expected = IllegalArgumentException::class) fun unknownEffectIsRejected() {
        CaptionPlan.read(track("sparkle"), 10_000_000)
    }
}
