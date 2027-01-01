package app.piko.piko

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.hypot

class TitlePathTest {
    private fun vertex(verts: FloatArray, cols: Int, row: Int, col: Int) =
        verts[(row * (cols + 1) + col) * 2] to verts[(row * (cols + 1) + col) * 2 + 1]

    @Test fun theCurvePassesThroughEveryPoint() {
        val path = listOf(.1f, .5f, .3f, .2f, .6f, .7f, .9f, .4f)
        val line = TitlePath.curve(path, 1000, 500)
        assertEquals(3 * TitlePath.STEPS + 1, line.size)
        for (i in 0 until 4) {
            val (x, y) = line[i * TitlePath.STEPS]
            assertEquals(path[i * 2] * 1000, x, 1e-3f)
            assertEquals(path[i * 2 + 1] * 500, y, 1e-3f)
        }
    }

    @Test fun aStraightLevelPathKeepsTheTextAsItIs() {
        // 800 px of path under 400 px of text: the text sits in the middle, unbent and full size.
        val cols = 8
        val (verts, w, h) = TitlePath.mesh(400, 60, listOf(.1f, .5f, .9f, .5f), 1000, 500, cols, 6)!!
        assertEquals(800 + 2 * (30 + 2), w)
        assertEquals(2 * (30 + 2), h)
        for (row in 0..6) for (col in 0..cols) {
            val (x, y) = vertex(verts, cols, row, col)
            // Picture x = pad + 200 (the margin each side on the path) + its own x.
            assertEquals(32f + 200f + 400f * col / cols, x, 1e-2f)
            // The margin above is half the text (30) plus 2.
            assertEquals(2f + 60f * row / 6, y, 1e-2f)
        }
    }

    @Test fun textLongerThanThePathIsShrunkToFit() {
        val cols = 10
        val (verts, _, h) = TitlePath.mesh(1000, 100, listOf(.2f, .5f, .4f, .5f), 1000, 500, cols, 6)!!
        // 200 px of path for 1000 px of text: a fifth of the size, both ways.
        val (x0, y0) = vertex(verts, cols, 0, 0)
        val (x1, _) = vertex(verts, cols, 0, cols)
        val (_, yb) = vertex(verts, cols, 6, 0)
        assertEquals(200f, x1 - x0, 1e-2f)
        assertEquals(20f, yb - y0, 1e-2f)
        assertEquals(2 * (10 + 2), h)
    }

    @Test fun textRunsDownAPathThatGoesDown() {
        // Running down the picture, the text is turned a quarter clockwise: the tops of the letters (row 0)
        // face right.
        val cols = 4
        val (verts, w, h) = TitlePath.mesh(200, 40, listOf(.5f, .1f, .5f, .9f), 1000, 1000, cols, 6)!!
        val (xTop, _) = vertex(verts, cols, 0, 2)
        val (xBottom, _) = vertex(verts, cols, 6, 2)
        assertEquals(40f, xTop - xBottom, 1e-2f)
        // Letters run down the page.
        val (_, yFirst) = vertex(verts, cols, 3, 0)
        val (_, yLast) = vertex(verts, cols, 3, cols)
        assertEquals(200f, yLast - yFirst, 1e-2f)
        assertEquals(2 * 22, w)
        assertEquals(800 + 2 * 22, h)
    }

    @Test fun theBentPictureIsCentredOnThePathBox() {
        // However the path bends, the picture is its box plus the same margin on every side.
        val path = listOf(.1f, .8f, .3f, .2f, .5f, .6f, .8f, .3f)
        val line = TitlePath.curve(path, 1200, 800)
        val minX = line.minOf { it.first }; val maxX = line.maxOf { it.first }
        val minY = line.minOf { it.second }; val maxY = line.maxOf { it.second }
        val (verts, w, h) = TitlePath.mesh(300, 50, path, 1200, 800, 12, 6)!!
        val pad = 25f + 2f
        assertEquals(kotlin.math.ceil(maxX - minX + 2 * pad).toInt(), w)
        assertEquals(kotlin.math.ceil(maxY - minY + 2 * pad).toInt(), h)
        // Every mesh point stays inside, and the middle row lies on the curve.
        for (i in verts.indices step 2) {
            assertTrue(verts[i] in 0f..w.toFloat() && verts[i + 1] in 0f..h.toFloat())
        }
        val (mx, my) = vertex(verts, 12, 3, 6)
        val qx = mx + minX - pad; val qy = my + minY - pad
        val nearest = line.zipWithNext().minOf { (a, b) ->
            val dx = b.first - a.first; val dy = b.second - a.second
            val t = (((qx - a.first) * dx + (qy - a.second) * dy) / (dx * dx + dy * dy).coerceAtLeast(1e-6f)).coerceIn(0f, 1f)
            hypot(a.first + dx * t - qx, a.second + dy * t - qy)
        }
        assertTrue("middle of the text is on the path ($nearest px off)", nearest < 3f)
    }

    @Test fun aTinyPathCarriesNothing() {
        assertNull(TitlePath.mesh(100, 20, listOf(.5f, .5f, .5f, .5f), 1000, 500))
    }

    @Test fun pathsAreChecked() {
        assertTrue(TitlePath.valid(listOf(0f, 0f, 1f, 1f)))
        assertFalse(TitlePath.valid(listOf(0f, 0f, 1f)))
        assertFalse(TitlePath.valid(listOf(0f, 0f)))
        assertFalse(TitlePath.valid(listOf(0f, 0f, 1.2f, 0f)))
        assertFalse(TitlePath.valid(listOf(0f, 0f, Float.NaN, 0f)))
        assertFalse(TitlePath.valid(List(2 * (TitlePath.MAX_POINTS + 1)) { .5f }))
    }

    @Test fun theLookReadsAPathAndRefusesABrokenOne() {
        val look = TitleLook.fromMap(mapOf("path" to listOf(.1, .5, .9, .5)))
        assertEquals(listOf(.1f, .5f, .9f, .5f), look.path)
        assertFalse(look.plain)
        assertNull(TitleLook.fromMap(mapOf("curve" to .3)).path)
        assertThrows(IllegalArgumentException::class.java) { TitleLook.fromMap(mapOf("path" to listOf(.1, "x", .9, .5))) }
    }
}
