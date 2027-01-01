package app.piko.piko

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.abs

class TitleRunsTest {
    private fun fails(block: () -> Unit) {
        try { block() } catch (_: IllegalArgumentException) { return }
        throw AssertionError("expected a rejection")
    }

    @Test fun readsRunsInOrder() {
        val runs = TextRun.listFrom(listOf(
            mapOf("s" to 0, "e" to 3, "c" to 0xFFFF0000L, "w" to 800),
            mapOf("s" to 4, "e" to 9, "i" to true, "u" to true, "z" to 1.5),
        ), 12)
        assertEquals(2, runs.size)
        assertEquals(0xFFFF0000L.toInt(), runs[0].argb)
        assertEquals(800, runs[0].weight)
        assertEquals(false, runs[0].italic)
        assertEquals(1f, runs[0].scale)
        assertTrue(runs[1].italic && runs[1].underline)
        assertEquals(1.5f, runs[1].scale)
        assertEquals(emptyList<TextRun>(), TextRun.listFrom(null, 5))
    }

    @Test fun rejectsBadRuns() {
        fails { TextRun.listFrom(listOf(mapOf("s" to 0, "e" to 4), mapOf("s" to 3, "e" to 5)), 10) } // overlap
        fails { TextRun.listFrom(listOf(mapOf("s" to 5, "e" to 6), mapOf("s" to 0, "e" to 2)), 10) } // out of order
        fails { TextRun.listFrom(listOf(mapOf("s" to 0, "e" to 11)), 10) } // past the end
        fails { TextRun.listFrom(listOf(mapOf("s" to 2, "e" to 2)), 10) } // empty
        fails { TextRun.listFrom(listOf(mapOf("s" to 0, "e" to 2, "w" to 750)), 10) }
        fails { TextRun.listFrom(listOf(mapOf("s" to 0, "e" to 2, "z" to 2.5)), 10) }
        fails { TextRun.listFrom(listOf(mapOf("s" to 0, "e" to 2, "c" to -1)), 10) }
        fails { TextRun.listFrom(List(TextRun.MAX + 1) { mapOf("s" to it, "e" to it + 1) }, 100) }
        fails { TextRun.listFrom(listOf("junk"), 10) }
    }

    @Test fun indexMapFollowsWrapping() {
        // A space turned into a line break keeps every index.
        assertArrayEquals(intArrayOf(0, 1, 2, 3, 4, 5), TitleIndexMap.of("ab cd", "ab\ncd"))
        // A second space dropped at the break.
        assertArrayEquals(intArrayOf(0, 1, 2, 3, 3, 4, 5), TitleIndexMap.of("ab  cd", "ab\ncd"))
        // A long word broken in the middle: the break is skipped.
        assertArrayEquals(intArrayOf(0, 1, 2, 4, 5, 6, 7), TitleIndexMap.of("abcdef", "abc\ndef"))
        // Typed line breaks and unchanged text.
        assertArrayEquals(intArrayOf(0, 1, 2, 3, 4, 5), TitleIndexMap.of("ab\ncd", "ab\ncd"))
        assertArrayEquals(intArrayOf(0, 1, 2), TitleIndexMap.of("hi", "hi"))
        // Always in order.
        val map = TitleIndexMap.of("the  quick   brown fox", "the\nquick\nbrown fox")
        for (i in 1 until map.size) assertTrue(map[i] >= map[i - 1])
        assertEquals("brown fox".length + "the\nquick\n".length, map.last())
    }

    @Test fun halfCircleArchSize() {
        val width = 314; val height = 20
        val (verts, w, h) = TitleCurve.mesh(width, height, 1f, cols = 64, rows = 4, pad = 1f)
        val r = width / PI.toFloat()
        assertEquals(r, TitleCurve.radius(width, height, 1f), 0.01f)
        // Ends reach sideways by the outer radius; the top of the middle is the highest point.
        assertEquals(2 * (r + height / 2f) + 2, w.toFloat(), 2f)
        assertEquals(r + height / 2f + 2, h.toFloat(), 2f)
        assertEquals((64 + 1) * (4 + 1) * 2, verts.size)
        // Top row, middle column sits at the top; ends are lower.
        val mid = 32 * 2
        assertEquals(1f, verts[mid + 1], 0.01f)
        assertTrue(verts[1] > verts[mid + 1] + 50f)
    }

    @Test fun bowsDownAndMirrors() {
        val cols = 20; val rows = 2
        val (up, _, _) = TitleCurve.mesh(400, 40, .5f, cols, rows)
        val (down, _, _) = TitleCurve.mesh(400, 40, -.5f, cols, rows)
        val row = 1 // middle line
        fun y(v: FloatArray, col: Int) = v[(row * (cols + 1) + col) * 2 + 1]
        fun x(v: FloatArray, col: Int) = v[(row * (cols + 1) + col) * 2]
        assertTrue("arch: middle above the ends", y(up, cols / 2) < y(up, 0))
        assertTrue("bow: middle below the ends", y(down, cols / 2) > y(down, 0))
        // Left and right are mirror images.
        val centre = x(up, cols / 2)
        assertEquals(centre - x(up, 0), x(up, cols) - centre, 0.01f)
        assertEquals(y(up, 0), y(up, cols), 0.01f)
        // Half the curve is half the sweep: the middle line's arc is the text's width.
        val r = TitleCurve.radius(400, 40, .5f)
        assertEquals(400 / (.5f * PI.toFloat()), r, 0.01f)
    }

    @Test fun tightCurveNeverFolds() {
        // Short text, tall block: the radius is held at 0.6 of the height so the inner edge stays positive.
        assertEquals(60f, TitleCurve.radius(30, 100, 1f), 0.01f)
        val (v, w, h) = TitleCurve.mesh(30, 100, -1f, 8, 6)
        assertTrue(w > 0 && h > 0)
        assertTrue(v.all { it.isFinite() })
        assertEquals(8, TitleCurve.columns(10))
        assertEquals(96, TitleCurve.columns(5000))
    }

    @Test fun lookReadsCurve() {
        assertEquals(.4f, TitleLook.fromMap(mapOf("curve" to .4)).curve)
        assertEquals(0f, TitleLook.fromMap(mapOf<String, Any?>()).curve)
        assertTrue(TitleLook.fromMap(null).plain)
        assertTrue(!TitleLook.fromMap(mapOf("curve" to -.2)).plain)
        fails { TitleLook.fromMap(mapOf("curve" to 1.5)) }
        assertTrue(abs(TitleLook.fromMap(mapOf("curve" to -1)).curve + 1f) < 1e-6)
    }

    @Test fun specRejectsRunsPastTheText() {
        fails {
            TitleSpec(TitleWindow(0, 1000), "hi", 40f, 0f, 0f, "white", true, false, runs = listOf(TextRun(0, 3)))
        }
    }
}
