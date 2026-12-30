package app.piko.piko

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ScopesTest {
    private fun solid(w: Int, h: Int, r: Int, g: Int, b: Int): ByteArray {
        val a = ByteArray(w * h * 4)
        for (i in 0 until w * h) { a[i * 4] = r.toByte(); a[i * 4 + 1] = g.toByte(); a[i * 4 + 2] = b.toByte(); a[i * 4 + 3] = -1 }
        return a
    }

    private fun at(a: ByteArray, i: Int) = a[i].toInt() and 255

    @Test fun whiteFrameFillsTopHistogramBinAndTopWaveRow() {
        val f = Scopes.analyse(solid(32, 18, 255, 255, 255), 32, 18, bottomUp = false)
        assertTrue(at(f.hist, Scopes.BINS - 1) > 200)
        assertEquals(0, at(f.hist, 0))
        assertTrue(at(f.wave, 0) > 0)                                  // row 0 (top), column 0
        assertEquals(0, at(f.wave, (Scopes.WAVE_ROWS - 1) * Scopes.WAVE_COLS))
    }

    @Test fun blackFrameSitsAtTheBottom() {
        val f = Scopes.analyse(solid(32, 18, 0, 0, 0), 32, 18, bottomUp = false)
        assertTrue(at(f.hist, 0) > 200)
        assertTrue(at(f.wave, (Scopes.WAVE_ROWS - 1) * Scopes.WAVE_COLS) > 0)
    }

    @Test fun greyIsTheVectorscopeCentreAndRedGoesUpAndRight() {
        val c = Scopes.VECTOR
        val grey = Scopes.analyse(solid(16, 16, 128, 128, 128), 16, 16, bottomUp = false)
        assertTrue(at(grey.vector, (c / 2) * c + c / 2) > 0 || at(grey.vector, (c / 2 - 1) * c + c / 2) > 0 || at(grey.vector, (c / 2) * c + c / 2 - 1) > 0)
        val red = Scopes.analyse(solid(16, 16, 255, 0, 0), 16, 16, bottomUp = false)
        var x = -1; var y = -1
        for (i in red.vector.indices) if (at(red.vector, i) > 0) { x = i % c; y = i / c }
        assertTrue("red should be above centre", y < c / 2)
        assertTrue("red has negative Cb, so it sits left of centre", x < c / 2)
    }

    @Test fun greenIsAboveBlueInTheParade() {
        val f = Scopes.analyse(solid(32, 16, 0, 255, 0), 32, 16, bottomUp = false)
        val rows = Scopes.WAVE_ROWS; val cols = Scopes.PARADE_COLS
        assertTrue(at(f.parade, (rows + 0) * cols) > 0)                 // green plane, top row
        assertEquals(0, at(f.parade, 0))                                // red plane, top row empty
        assertTrue(at(f.parade, (2 * rows + rows - 1) * cols) > 0)      // blue plane, bottom row
    }

    @Test fun readbackIsFlippedWhenBottomUp() {
        // Top half white, bottom half black, in top-down order.
        val w = 8; val h = 8
        val topDown = ByteArray(w * h * 4)
        for (y in 0 until h) for (x in 0 until w) {
            val v = if (y < h / 2) 255 else 0
            val i = (y * w + x) * 4
            topDown[i] = v.toByte(); topDown[i + 1] = v.toByte(); topDown[i + 2] = v.toByte(); topDown[i + 3] = -1
        }
        // A bottom-up buffer is the same picture with rows reversed.
        val bottomUp = ByteArray(topDown.size)
        for (y in 0 until h) System.arraycopy(topDown, y * w * 4, bottomUp, (h - 1 - y) * w * 4, w * 4)
        val a = Scopes.analyse(topDown, w, h, bottomUp = false)
        val b = Scopes.analyse(bottomUp, w, h, bottomUp = true)
        assertTrue(a.wave.contentEquals(b.wave))
        assertTrue(a.hist.contentEquals(b.hist))
    }

    @Test fun busOnlyAsksForPixelsWhileSomeoneIsPolling() {
        ScopeBus.clear()
        assertTrue(!ScopeBus.wanted(1_000_000L + 10_000))
        ScopeBus.poll(1_000_000L)
        assertTrue(ScopeBus.wanted(1_000_000L + 500))
        assertTrue(!ScopeBus.wanted(1_000_000L + 2_000))
    }
}
