package app.piko.piko

import org.junit.Assert.*
import org.junit.Test

class LogoLayoutTest {
    @Test fun eachCornerPinsTheMatchingCornerInsideTheFrame() {
        val (bg, oa) = LogoLayout.anchors("topRight")
        assertEquals(.95f, bg.first, 1e-6f); assertEquals(.95f, bg.second, 1e-6f)
        assertEquals(1f, oa.first, 0f); assertEquals(1f, oa.second, 0f)
        val (bl, ol) = LogoLayout.anchors("bottomLeft")
        assertEquals(-.95f, bl.first, 1e-6f); assertEquals(-.95f, bl.second, 1e-6f)
        assertEquals(-1f, ol.first, 0f); assertEquals(-1f, ol.second, 0f)
        for (c in LogoSpec.CORNERS) {
            val (b, o) = LogoLayout.anchors(c)
            assertTrue(b.first in -1f..1f && b.second in -1f..1f && o.first in -1f..1f && o.second in -1f..1f)
        }
        assertThrows(IllegalArgumentException::class.java) { LogoLayout.anchors("middle") }
    }

    @Test fun scaleMakesTheLogoTheRequestedShareOfTheFrame() {
        assertEquals(.8f, LogoLayout.scaleFor(200, 1000, .16f), 1e-6f)
        assertEquals(.16f * 1080f / 512f, LogoLayout.scaleFor(512, 1080, .16f), 1e-6f)
        assertThrows(IllegalArgumentException::class.java) { LogoLayout.scaleFor(0, 1080, .1f) }
    }

    @Test fun hugeLogosAreDownsampledInPowersOfTwo() {
        assertEquals(1, LogoLayout.sampleSize(800, 600))
        assertEquals(1, LogoLayout.sampleSize(1024, 10))
        assertEquals(2, LogoLayout.sampleSize(2000, 1000))
        assertEquals(8, LogoLayout.sampleSize(8000, 3000))
    }

    @Test fun specsParseAndRejectBadValues() {
        assertNull(LogoSpec.fromMap(null))
        val ok = LogoSpec.fromMap(mapOf("path" to "/x.png", "corner" to "bottomRight", "scale" to .2, "opacity" to .5))!!
        assertEquals("bottomRight", ok.corner)
        assertEquals("topRight", LogoSpec.fromMap(mapOf("path" to "/x.png"))!!.corner)
        assertThrows(IllegalArgumentException::class.java) { LogoSpec.fromMap(mapOf("path" to "/x.png", "corner" to "centre")) }
        assertThrows(IllegalArgumentException::class.java) { LogoSpec.fromMap(mapOf("path" to "/x.png", "scale" to 0.9)) }
        assertThrows(IllegalArgumentException::class.java) { LogoSpec.fromMap(mapOf("path" to "/x.png", "opacity" to 0.0)) }
        assertThrows(IllegalArgumentException::class.java) { LogoSpec.fromMap(mapOf("path" to "")) }
    }
}
