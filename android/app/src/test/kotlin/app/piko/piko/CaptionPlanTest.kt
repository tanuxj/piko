package app.piko.piko

import org.junit.Assert.*
import org.junit.Test

class CaptionPlanTest {
    private val style = mapOf("size" to 44, "y" to .78, "color" to "white", "bold" to true, "background" to true)
    private fun cue(start: Int, end: Int, text: String = "Hello") = mapOf("startMs" to start, "endMs" to end, "text" to text)
    private fun track(vararg cues: Map<String, Any?>) = mapOf("style" to style, "captions" to cues.toList())

    @Test fun missingTrackMeansNoCaptions() { assertTrue(CaptionPlan.read(null, 10_000_000).isEmpty()) }
    @Test fun cuesBecomeTimelineWindowsInOrder() {
        val specs = CaptionPlan.read(track(cue(3000, 4000, "B"), cue(0, 1000, "A")), 10_000_000)
        assertEquals(listOf("A", "B"), specs.map { it.text })
        assertEquals(TitleWindow(0, 1_000_000), specs[0].window)
        assertEquals(.78f, specs[0].y, 1e-6f)
    }
    @Test fun windowsAreClippedToTheVideoAndLaterCuesAreNotRendered() {
        val specs = CaptionPlan.read(track(cue(1000, 9000), cue(9500, 12000)), 5_000_000)
        assertEquals(1, specs.size)
        assertEquals(TitleWindow(1_000_000, 5_000_000), specs[0].window)
    }
    @Test fun overlapsAndBadTimingAreRejected() {
        assertThrows(IllegalArgumentException::class.java) { CaptionPlan.read(track(cue(0, 2000), cue(1000, 3000)), 10_000_000) }
        assertThrows(IllegalArgumentException::class.java) { CaptionPlan.read(track(cue(0, 50)), 10_000_000) }
        assertThrows(IllegalArgumentException::class.java) { CaptionPlan.read(track(cue(0, 1000, "  ")), 10_000_000) }
    }
    @Test fun resultFeedsTitleTiming() {
        val timing = TitleTiming(CaptionPlan.read(track(cue(0, 1000), cue(1000, 2000)), 10_000_000).map { it.window })
        assertEquals(0, timing.activeAt(500_000)); assertEquals(1, timing.activeAt(1_000_000)); assertEquals(-1, timing.activeAt(2_000_000))
    }
}
