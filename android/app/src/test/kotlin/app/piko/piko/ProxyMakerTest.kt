package app.piko.piko

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ProxyMakerTest {
    @Test fun scalesTheShortSideTo720AndKeepsTheShape() {
        assertEquals(1280 to 720, ProxyMaker.proxySize(3840, 2160))
        assertEquals(720 to 1280, ProxyMaker.proxySize(2160, 3840))
        assertEquals(1280 to 720, ProxyMaker.proxySize(1920, 1080))
        // Odd results round to even sizes the encoder accepts.
        val (w, h) = ProxyMaker.proxySize(2000, 1001)!!
        assertEquals(0, w % 2)
        assertEquals(720, h)
    }

    @Test fun smallVideosNeedNoCopy() {
        assertNull(ProxyMaker.proxySize(1280, 720))
        assertNull(ProxyMaker.proxySize(640, 360))
        assertNull(ProxyMaker.proxySize(720, 720))
    }

    @Test fun bitrateStaysModest() {
        val b = ProxyMaker.proxyBitrate(1280, 720)
        assertTrue(b in 1_500_000..6_000_000)
        assertEquals(1_500_000, ProxyMaker.proxyBitrate(2, 2))
    }
}
