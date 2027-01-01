package app.piko.piko

import org.junit.Assert.*
import org.junit.Test

class ClipColorTest {
    @Test fun legacyNeutralAndExposureStops() {
        assertEquals(ClipColor(), ClipColor.fromMap(null))
        assertEquals(1f, ClipColor().redScale, 0f)
        assertEquals(2f, ClipColor(exposure = 1f).greenScale, 0.00001f)
        assertEquals(0.25f, ClipColor(exposure = -2f).greenScale, 0.00001f)
        assertEquals(4f, ClipColor(exposure = 2f).greenScale, 0.00001f)
    }

    @Test fun warmthBalancesRedAndBlueAndContrastStaysFinite() {
        val warm = ClipColor(exposure = 1f, warmth = 1f, contrast = 1f)
        assertTrue(warm.redScale > warm.greenScale)
        assertTrue(warm.blueScale < warm.greenScale)
        val cool = ClipColor(warmth = -1f, contrast = -1f)
        assertTrue(cool.redScale < cool.greenScale)
        assertTrue(cool.blueScale > cool.greenScale)
        assertEquals(0.5f, warm.mediaContrast, 0f)
        assertEquals(-0.5f, cool.mediaContrast, 0f)
    }

    @Test fun malformedAndUnsafeValuesAreRejectedAtTheBridgeBoundary() {
        val valid = mapOf<String, Any?>("exposure" to 0.5, "contrast" to -0.2,
            "saturation" to -1, "warmth" to 0.7)
        assertEquals(-1f, ClipColor.fromMap(valid).saturation, 0f)
        val bad = listOf(
            valid + ("exposure" to Double.NaN), valid + ("exposure" to 2.01),
            valid + ("contrast" to 1.01), valid + ("saturation" to -1.01),
            valid + ("warmth" to Float.POSITIVE_INFINITY), valid - "warmth",
            valid + ("contrast" to "zero"),
        )
        bad.forEach { value ->
            assertThrows(IllegalArgumentException::class.java) { ClipColor.fromMap(value) }
        }
    }

    @Test fun animatedAdjustFollowsKeysAndMatchesTheFixedMaths() {
        val anim = PropTracks.fromMap(mapOf(
            "color.exposure" to listOf(mapOf("ms" to 0, "v" to 0.0), mapOf("ms" to 1000, "v" to 1.0)),
            "color.saturation" to listOf(mapOf("ms" to 0, "v" to -1.0))))
        val rest = ClipColor(contrast = .4f, warmth = .5f)
        val mid = rest.at(anim, 500.0)
        assertEquals(.5f, mid.exposure, 1e-6f)
        assertEquals(.4f, mid.contrast, 0f) // not keyed: the resting value
        assertEquals(-1f, mid.saturation, 0f)
        val p = mid.params()
        assertEquals(mid.redScale, p[0], 0f)
        assertEquals(mid.blueScale, p[2], 0f)
        // Media3 Contrast: (1 + c) / (1.0001 - c) for the halved control value.
        assertEquals((1f + .2f) / (1.0001f - .2f), p[3], 1e-6f)
        assertEquals(-1f, p[4], 0f)
    }

    @Test fun overshootingEasingsAreClampedInsteadOfFailing() {
        val anim = PropTracks.fromMap(mapOf("color.contrast" to listOf(
            mapOf("ms" to 0, "v" to 0.0, "i" to "overshoot"), mapOf("ms" to 1000, "v" to 1.0))))
        for (ms in 0..1000 step 50) assertTrue(ClipColor().at(anim, ms.toDouble()).contrast in -1f..1f)
    }

    @Test fun colourKeysOutsideTheirRangeAreRefused() {
        assertThrows(IllegalArgumentException::class.java) {
            PropTracks.fromMap(mapOf("color.warmth" to listOf(mapOf("ms" to 0, "v" to 1.5))))
        }
    }
}
