package app.piko.piko

import org.junit.Assert.*
import org.junit.Test

class TransitionTimelineTest {
    @Test fun explicitGapsKeepTheirTimesAndSingleInputShowsEveryClip() {
        val t = TransitionTimeline(listOf(2000L, 3000L, 1000L), listOf(0L, 0L, 0L),
            gapsBeforeMs = listOf(1000L, 1500L, 0L))
        assertEquals(listOf(1000L, 4500L, 7500L), t.startsMs)
        assertEquals(8500L, t.durationMs)
        assertTrue(t.hasGaps)
        for (ms in listOf(0L, 999L, 3000L, 4499L, 8500L))
            assertEquals(0f, t.singleLaneState(ms * 1000).alpha, 0f)
        for (ms in listOf(1000L, 2999L, 4500L, 7499L, 7500L, 8499L))
            assertEquals(1f, t.singleLaneState(ms * 1000).alpha, 0f)
    }

    @Test fun gapSeparatesAJoinButOtherDissolvesStillWork() {
        val t = TransitionTimeline(listOf(3000L, 3000L, 3000L), listOf(0L, 500L, 500L),
            gapsBeforeMs = listOf(0L, 1000L, 0L))
        assertEquals(listOf(0L, 4000L, 6500L), t.startsMs)
        assertEquals(listOf(0L, 0L, 500L), t.overlapsMs)
        assertEquals(9500L, t.durationMs)
        assertTrue(t.hasDissolves)
        assertEquals(0f, t.laneState(0, 3500000).alpha, 0f)
        assertEquals(0f, t.laneState(1, 3500000).alpha, 0f)
    }

    @Test fun bridgeValidatesGapsWithoutChangingLegacyTiming() {
        val clip = mapOf<String,Any?>("sourceInMs" to 0, "sourceOutMs" to 2000)
        assertEquals(listOf(0L, 3000L), TransitionTimeline.fromClips(listOf(clip,
            clip + ("gapBeforeMs" to 1000))).startsMs)
        assertFalse(TransitionTimeline.fromClips(listOf(clip, clip)).hasGaps)
        for (bad in listOf(null, "1000", -1, 0.5, 86400001, Double.NaN))
            assertThrows(IllegalArgumentException::class.java) {
                TransitionTimeline.fromClips(listOf(clip + ("gapBeforeMs" to bad)))
            }
    }
    @Test fun variedDurationsNeverRequireThreeLayersOrReverseTime() {
        val random = java.util.Random(37)
        repeat(500) {
            val durations = List(8) { 1L+random.nextInt(5000) }
            val requests = List(8) { index -> if (index == 0) 0L else random.nextInt(2001).toLong() }
            val timeline = TransitionTimeline(durations, requests)
            for (index in durations.indices) {
                assertTrue(timeline.overlapsMs[index]+timeline.fadeOutMs(index) <= durations[index])
                if (index >= 2) assertTrue(timeline.startsMs[index-2]+durations[index-2] <= timeline.startsMs[index])
            }
            assertEquals(durations.sum()-timeline.overlapsMs.sum(), timeline.durationMs)
        }
    }
    private fun plan() = TransitionTimeline(listOf(3000L,3000L,3000L), listOf(0L,1000L,1000L))
    @Test fun timingReducesDurationAndCapsBothSidesOfShortClips() {
        val timeline = plan()
        assertEquals(listOf(0L,2000L,4000L), timeline.startsMs)
        assertEquals(7000L, timeline.durationMs)
        assertEquals(listOf(0L,1000L,1000L), TransitionTimeline(listOf(2000L,2000L,2000L), listOf(0L,2000L,2000L)).overlapsMs)
        assertEquals(listOf(0L,1L), TransitionTimeline(listOf(1L,1L), listOf(0L,1000L)).overlapsMs)
    }
    @Test fun topInputFadesOverOpaqueLowerInputWithoutDoubleAttenuation() {
        val timeline = plan()
        assertEquals(0.5f, timeline.alpha(0,2_500_000), 0.00001f)
        assertEquals(1f, timeline.alpha(1,2_500_000), 0f)
        assertEquals(0.5f, timeline.alpha(0,4_500_000), 0.00001f)
        assertEquals(1f, timeline.alpha(1,4_500_000), 0f)
    }
    @Test fun gapsAndHalfOpenEndsNeverExposeStaleFrames() {
        val timeline = plan()
        assertEquals(0f, timeline.alpha(1,0), 0f)
        assertEquals(0f, timeline.alpha(0,3_500_000), 0f)
        assertEquals(1f, timeline.alpha(1,3_500_000), 0f)
        assertEquals(0f, timeline.alpha(0,7_000_000), 0f)
        assertEquals(0f, timeline.alpha(1,7_000_000), 0f)
        assertEquals(1000L, timeline.fadeOutMs(0))
        assertEquals(0L, timeline.fadeOutMs(2))
    }
    @Test fun malformedBridgeTimingIsRejectedAndLegacyDefaultsToCuts() {
        val clip = mapOf<String,Any?>("sourceInMs" to 1000, "sourceOutMs" to 4000)
        assertFalse(TransitionTimeline.fromClips(listOf(clip,clip)).hasDissolves)
        for (bad in listOf(null, "1000", -1, 1.5, 2001, Double.NaN)) {
            assertThrows(IllegalArgumentException::class.java) {
                TransitionTimeline.fromClips(listOf(clip, clip + ("transitionInMs" to bad)))
            }
        }
        assertThrows(IllegalArgumentException::class.java) { TransitionTimeline(listOf(3000), listOf(1000)) }
    }
}
