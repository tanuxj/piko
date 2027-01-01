package app.piko.piko

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class PreviewBufferTest {
    @Test
    fun firstLayoutGetsABufferAtLeastAsWideAsTheScreen() {
        assertEquals(720 to 720, PreviewBuffer.sizeFor(null, 685, 685, 720))
        assertEquals(1080 to 1920, PreviewBuffer.sizeFor(null, 1080, 1920, 720))
        assertEquals(404 to 720, PreviewBuffer.sizeFor(null, 342, 608, 720))
    }

    @Test
    fun aPanelThatKeepsTheShapeKeepsTheBuffer() {
        assertNull(PreviewBuffer.sizeFor(720 to 720, 416, 416, 720))
        assertNull(PreviewBuffer.sizeFor(720 to 720, 417, 416, 720))
        assertNull(PreviewBuffer.sizeFor(404 to 720, 235, 417, 720))
    }

    @Test
    fun anotherAspectRatioGetsANewBuffer() {
        assertEquals(404 to 720, PreviewBuffer.sizeFor(720 to 720, 342, 608, 720))
    }

    @Test
    fun noLayoutYetKeepsTheBuffer() {
        assertNull(PreviewBuffer.sizeFor(null, 0, 500, 720))
        assertNull(PreviewBuffer.sizeFor(720 to 720, 500, 0, 720))
    }
}
