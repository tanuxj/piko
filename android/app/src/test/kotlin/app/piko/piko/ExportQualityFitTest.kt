package app.piko.piko

import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Test

class ExportQualityFitTest {
    /** An encoder that takes up to [maxBitrate] bits a second at 1920x1080. */
    private fun upTo(maxBitrate: Int): (ExportOptions) -> Boolean = { it.bitrate(1920, 1080) <= maxBitrate }

    @Test fun aRenderStepsDownToTheBestQualityTheEncoderTakes() {
        val higher = ExportOptions(quality = "higher")
        // Higher at 1080p30 is about 13.7 Mbps, balanced 8.7, smaller 5.0.
        assertEquals("balanced", ExportSupport.fitQuality(higher, upTo(10_000_000)).quality)
        assertEquals("smaller", ExportSupport.fitQuality(higher, upTo(6_000_000)).quality)
        assertSame(higher, ExportSupport.fitQuality(higher, upTo(20_000_000)))
    }

    @Test fun nothingLowerIsTriedPastSmallerOrWithAnExplicitBitrate() {
        val higher = ExportOptions(quality = "higher")
        assertSame(higher, ExportSupport.fitQuality(higher, upTo(1_000_000)))
        val explicit = ExportOptions(quality = "higher", bitrateMbps = 40.0)
        assertSame(explicit, ExportSupport.fitQuality(explicit, upTo(1_000_000)))
        // It only ever steps down.
        val balanced = ExportOptions(quality = "balanced")
        assertEquals("smaller", ExportSupport.fitQuality(balanced, upTo(6_000_000)).quality)
    }
}
