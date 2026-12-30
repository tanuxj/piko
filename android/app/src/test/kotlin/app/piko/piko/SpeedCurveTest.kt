package app.piko.piko

import androidx.media3.common.C
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class SpeedCurveTest {
    // The curve the Dart test (speed_curve_test.dart) also uses.
    private fun golden(smooth: Boolean = true) = SpeedCurve(longArrayOf(1000, 3000, 5000), doubleArrayOf(1.0, .25, 2.0), smooth)

    private fun clipMap(vararg points: Pair<Int, Double>, smooth: Boolean? = null, speed: Double? = null,
        from: Int = 500, to: Int = 6500): Map<String, Any?> = buildMap {
        put("sourceInMs", from)
        put("sourceOutMs", to)
        if (speed != null) put("speed", speed)
        put("speedCurve", buildMap {
            put("points", points.map { mapOf("ms" to it.first, "speed" to it.second) })
            if (smooth != null) put("smooth", smooth)
        })
    }

    @Test fun matchesTheDartImplementationExactly() {
        val time = SpeedCurveTime(golden(), 500, 6500)
        assertEquals(8013140L, time.durationUs)
        assertEquals(1022102L, time.timelineUs(1_000_000))
        assertEquals(3866929L, time.timelineUs(2_345_678))
        assertEquals(8013140L, time.timelineUs(5_999_999))
        assertEquals(980394.7582843292, time.sourceUs(1_000_000.0), 1e-6)
        assertEquals(2380312.803966416, time.sourceUs(4_000_000.0), 1e-6)
    }

    @Test fun holdsEndSpeedsAndHitsEachPoint() {
        val c = golden()
        assertEquals(1.0, c.at(0.0), 0.0)
        assertEquals(1.0, c.at(1000.0), 0.0)
        assertEquals(.25, c.at(3000.0), 0.0)
        assertEquals(2.0, c.at(5000.0), 0.0)
        assertEquals(2.0, c.at(9000.0), 0.0)
    }

    @Test fun smoothEasesAndStraightDoesNot() {
        val smooth = SpeedCurve(longArrayOf(0, 1000), doubleArrayOf(1.0, 3.0), true)
        val straight = SpeedCurve(longArrayOf(0, 1000), doubleArrayOf(1.0, 3.0), false)
        assertEquals(2.0, smooth.at(500.0), 1e-12)
        assertEquals(1.5, straight.at(250.0), 1e-12)
        assertTrue(smooth.at(100.0) < straight.at(100.0))
    }

    @Test fun constantCurveIsPlainArithmetic() {
        assertEquals(2_000_000L, SpeedCurveTime(SpeedCurve(longArrayOf(0), doubleArrayOf(2.0), true), 0, 4000).durationUs)
        val half = SpeedCurveTime(SpeedCurve(longArrayOf(0), doubleArrayOf(.5), true), 300, 3300)
        assertEquals(6_000_000L, half.durationUs)
        assertEquals(2_000_000L, half.timelineUs(1_000_000))
    }

    @Test fun sourceAndTimelineAreInverses() {
        val time = SpeedCurveTime(golden(), 500, 6500)
        var offset = 0L
        while (offset <= 6_000_000) {
            assertEquals(offset.toDouble(), time.sourceUs(time.timelineUs(offset).toDouble()), 3.0)
            offset += 137_000
        }
        assertEquals(0.0, time.sourceUs(-5.0), 0.0)
        assertEquals(6_000_000.0, time.sourceUs(1e12), 0.0)
    }

    @Test fun timeNeverRunsBackwards() {
        val time = SpeedCurveTime(golden(), 500, 6500)
        var last = -1L
        var offset = 0L
        while (offset <= 6_000_000) {
            val t = time.timelineUs(offset)
            assertTrue(t >= last)
            last = t
            offset += 997
        }
    }

    @Test fun aMomentPlaysTheSameHoweverTheClipIsTrimmed() {
        val whole = SpeedCurveTime(golden(), 0, 8000)
        val trimmed = SpeedCurveTime(golden(), 1000, 6000)
        val a = whole.timelineUs(4_000_000) - whole.timelineUs(2_000_000)
        val b = trimmed.timelineUs(3_000_000) - trimmed.timelineUs(1_000_000)
        assertTrue(Math.abs(a - b) <= 1)
    }

    @Test fun providerStepsMatchThePiecesAndMergeEqualOnes() {
        val time = SpeedCurveTime(golden(), 500, 6500)
        val provider = time.provider()
        // Speed at the very start is the first grid step's speed; the end holds.
        assertEquals(1f, provider.getSpeed(0), 0f)
        assertEquals(2f, provider.getSpeed(5_999_999), 0f)
        // Before the first point (source 500..1000) the speed is 1x on every step, so they merge into one.
        assertEquals(500_000L, provider.getNextSpeedChangeTimeUs(0))
        // Every reported change is strictly later than the time asked about, and the end of the clip reports none.
        var t = 0L
        var changes = 0
        while (t != C.TIME_UNSET) {
            val next = provider.getNextSpeedChangeTimeUs(t)
            if (next == C.TIME_UNSET) break
            assertTrue("next $next must follow $t", next > t)
            t = next
            changes++
            assertTrue(changes < 400)
        }
        assertTrue(changes > 100)
    }

    @Test fun providerIntegratesToTheClipDuration() {
        val time = SpeedCurveTime(golden(), 500, 6500)
        val provider = time.provider()
        var t = 0L
        var total = 0.0
        val end = 6_000_000L
        while (t < end) {
            val next = provider.getNextSpeedChangeTimeUs(t).let { if (it == C.TIME_UNSET) end else minOf(it, end) }
            total += (next - t) / provider.getSpeed(t).toDouble()
            t = next
        }
        assertEquals(time.durationUs.toDouble(), total, 5.0)
    }

    @Test fun clipTimeChoosesCurveOrFixedSpeed() {
        val fixed = ClipTime.fromClip(mapOf("sourceInMs" to 0, "sourceOutMs" to 4000, "speed" to 2.0))
        assertEquals(ClipSpeed.TWICE, fixed)
        val curve = ClipTime.fromClip(clipMap(0 to 2.0, from = 0, to = 4000))
        assertTrue(curve is SpeedCurveTime)
        assertEquals(2_000_000L, curve.timelineUs(4_000_000))
        assertEquals(2_000_000L, ClipSpeed.durationUs(clipMap(0 to 2.0, from = 0, to = 4000)))
        assertTrue(ClipTime.fromClip(mapOf("sourceInMs" to 0, "sourceOutMs" to 4000)).isIdentity)
    }

    @Test fun aCurveAndAFixedSpeedTogetherAreRefused() {
        assertThrows(IllegalArgumentException::class.java) {
            ClipTime.fromClip(clipMap(0 to 1.0, speed = 2.0, from = 0, to = 4000))
        }
    }

    @Test fun badCurvesAreRefused() {
        assertThrows(IllegalArgumentException::class.java) { SpeedCurve(longArrayOf(), doubleArrayOf(), true) }
        assertThrows(IllegalArgumentException::class.java) { SpeedCurve(longArrayOf(0), doubleArrayOf(0.01), true) }
        assertThrows(IllegalArgumentException::class.java) { SpeedCurve(longArrayOf(0), doubleArrayOf(9.0), true) }
        assertThrows(IllegalArgumentException::class.java) { SpeedCurve(longArrayOf(0, 10), doubleArrayOf(1.0, 1.0), true) }
        assertThrows(IllegalArgumentException::class.java) { SpeedCurve(longArrayOf(-1), doubleArrayOf(1.0), true) }
        assertThrows(IllegalArgumentException::class.java) { SpeedCurve.fromMap("nope") }
        assertThrows(IllegalArgumentException::class.java) { SpeedCurve.fromMap(mapOf("points" to listOf(mapOf("ms" to 1.5, "speed" to 1.0)))) }
    }

    @Test fun smoothFlagReadsFromTheClip() {
        val straight = ClipTime.fromClip(clipMap(0 to 1.0, 1000 to 3.0, smooth = false, from = 0, to = 1000))
        val smooth = ClipTime.fromClip(clipMap(0 to 1.0, 1000 to 3.0, from = 0, to = 1000))
        assertNotNull(straight)
        // A straight ramp is quicker off the mark, so the first half of the footage takes less time.
        assertTrue(straight.timelineUs(500_000) < smooth.timelineUs(500_000))
    }

    @Test fun titlesAndSourceSpecsStillWorkWithACurve() {
        val time = SpeedCurveTime(golden(), 500, 6500)
        val window = TitleTiming.intersect(10_000, 500, 6500, 1000, 3000, time, 10_000_000)!!
        assertEquals(10_000_000L + time.timelineUs(500_000), window.startUs)
        assertEquals(10_000_000L + time.timelineUs(2_500_000), window.endUs)
        val image = mapOf<String, Any?>("kind" to "image", "sourceInMs" to 0, "sourceOutMs" to 2000, "sourceDurationMs" to 2000,
            "speedCurve" to mapOf("points" to listOf(mapOf("ms" to 0, "speed" to 2.0))))
        assertThrows(IllegalArgumentException::class.java) { VideoSourceSpec.fromMap(image) }
    }

    @Test fun anAudioChainFollowsACurveForKeyframeTime() {
        val time = SpeedCurveTime(SpeedCurve(longArrayOf(0), doubleArrayOf(2.0), true), 0, 4000)
        // At a constant 2x, one second of output is two seconds of source.
        assertEquals(2_000_000.0, time.sourceUs(1_000_000.0), 1.0)
        assertEquals(1_000_000.0, FixedRate(1f).sourceUs(1_000_000.0), 0.0)
    }
}
