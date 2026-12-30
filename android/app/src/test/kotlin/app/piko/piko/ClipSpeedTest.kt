package app.piko.piko

import androidx.media3.common.C
import androidx.media3.common.audio.SpeedProvider
import androidx.media3.common.util.SpeedProviderUtil
import org.junit.Assert.*
import org.junit.Test

class ClipSpeedTest {
    private fun clip(speed: Number = 1, sourceIn: Long = 500, sourceOut: Long = 3500, overlap: Long = 0) =
        mapOf<String, Any?>("speed" to speed, "sourceInMs" to sourceIn, "sourceOutMs" to sourceOut, "transitionInMs" to overlap)

    @Test fun rationalDurationMatchesMedia3FlooringForEveryPresetAndOddTrim() {
        for (speed in ClipSpeed.entries) {
            val provider = object : SpeedProvider {
                override fun getSpeed(timeUs: Long) = speed.multiplier
                override fun getNextSpeedChangeTimeUs(timeUs: Long) = C.TIME_UNSET
            }
            for (ms in listOf(1L, 101, 1000, 1001, 3001, 9876543)) {
                assertEquals(SpeedProviderUtil.getDurationAfterSpeedProviderApplied(provider, ms * 1000), speed.timelineUs(ms * 1000))
            }
        }
    }

    @Test fun preciseTimelineAccumulatesFractionalItemsWithoutMillisecondDrift() {
        val t = TransitionTimeline.fromClips(List(1000) { clip(1.5, 0, 1000) })
        assertEquals(666666000L, t.durationUs)
        assertEquals(666666L, t.durationMs)
        assertEquals(666666L * 999, t.startsUs.last())
    }

    @Test fun dissolvesFitOutputDurationAndNeverOverlapThreeClips() {
        val t = TransitionTimeline.fromClips(listOf(clip(), clip(2, 0, 101, 1000), clip(overlap = 1000)))
        assertEquals(listOf(0L, 25L, 25L), t.overlapsMs)
        assertEquals(listOf(0L, 2975000L, 3000500L), t.startsUs)
        assertEquals(6000500L, t.durationUs)
        assertEquals(0f, t.alpha(0, 6000500), 0f)
    }

    @Test fun sourceAnchoredTitlesRetimingAndSplitWindowsStayHalfOpen() {
        for (speed in ClipSpeed.entries) {
            val window = TitleTiming.intersect(2000, 500, 3500, 1000, 3000, speed)!!
            assertEquals(2000000 + speed.timelineUs(500000), window.startUs)
            assertEquals(2000000 + speed.timelineUs(2500000), window.endUs)
            val left = TitleTiming.intersect(2000, 500, 1750, 1000, 3000, speed)!!
            val rightStartUs = 2000000 + speed.timelineUs(1250000)
            val right = TitleTiming.intersect(rightStartUs / 1000, 1750, 3500, 1000, 3000, speed, rightStartUs)!!
            assertEquals(left.endUs, right.startUs)
            val timing = TitleTiming(listOf(left, right))
            assertEquals(0, timing.activeAt(left.endUs - 1))
            assertEquals(1, timing.activeAt(left.endUs))
        }
    }

    @Test fun motionTracksSourceTimeAcrossSpeedsSplitAndBackwardSeek() {
        val motion = ClipMotion(500, 3500, MotionPose(1f, -.3f, 0f), MotionPose(2f, .3f, 0f))
        for (speed in ClipSpeed.entries) {
            for (sourceOffset in listOf(2500000L, 500000L, 1500000L, 0L, 3000000L)) {
                val t = 2000000 + speed.timelineUs(sourceOffset)
                val expected = (sourceOffset / 3000000.0).toFloat()
                val pose = motion.atCompositionTime(t, 2000, 500, speed)
                assertEquals(1 + expected, pose.zoom, .00001f)
                assertEquals(-.3f + .6f * expected, pose.x, .00001f)
            }
            val time = 2000000 + speed.timelineUs(2000000)
            val splitStartUs = 2000000 + speed.timelineUs(1250000)
            val whole = motion.atCompositionTime(time, 2000, 500, speed)
            val right = motion.atCompositionTime(time, splitStartUs / 1000, 1750, speed, splitStartUs)
            assertEquals(whole.zoom, right.zoom, .00001f)
            assertEquals(whole.x, right.x, .00001f)
        }
    }

    @Test fun sourceAudioCapUsesOutputDurationAfterTimeStretchAndAfterSeek() {
        for (speed in ClipSpeed.entries) {
            val duration = speed.timelineUs(3000000)
            val cap = AudioFrameWindow(duration)
            cap.reset(48000, 0)
            assertEquals((duration * 48000 / 1000000).toInt(), cap.take(1000000))
            cap.reset(48000, duration / 2)
            assertEquals((duration * 48000 / 1000000 - (duration / 2) * 48000 / 1000000).toInt(), cap.take(1000000))
        }
    }

    @Test fun malformedSpeedsAndSourceRangesFailBeforeBuildingAComposition() {
        assertEquals(ClipSpeed.NORMAL, ClipSpeed.fromClip(emptyMap()))
        for (bad in listOf(null, 0, -1, .25, 1.25, 3, Double.NaN, Double.POSITIVE_INFINITY, "2")) {
            assertThrows(IllegalArgumentException::class.java) { ClipSpeed.fromValue(bad) }
        }
        for (changes in listOf(mapOf("sourceInMs" to -1), mapOf("sourceOutMs" to 500), mapOf("sourceInMs" to .5))) {
            assertThrows(IllegalArgumentException::class.java) { TransitionTimeline.fromClips(listOf(clip() + changes)) }
        }
    }
}
