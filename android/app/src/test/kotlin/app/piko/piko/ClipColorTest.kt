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
}
