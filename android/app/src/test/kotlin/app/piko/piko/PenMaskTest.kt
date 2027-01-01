package app.piko.piko

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class PenMaskTest {
    private val square = listOf(-.5f, -.5f, .5f, -.5f, .5f, .5f, -.5f, .5f)

    @Test fun penMasksParseTheirPoints() {
        val m = ClipMask.fromMap(mapOf("shape" to "pen", "w" to .4,
            "points" to listOf(listOf(0, .9), listOf(.8, -.5), listOf(-.8, -.5)), "smooth" to false))!!
        assertEquals("pen", m.shape)
        assertEquals(listOf(0f, .9f, .8f, -.5f, -.8f, -.5f), m.points)
        assertFalse(m.smooth)
        assertTrue(ClipMask.fromMap(mapOf("shape" to "pen", "points" to listOf(listOf(0, 1), listOf(1, 0), listOf(0, 0))))!!.smooth)
        // Other shapes ignore stray points.
        assertTrue(ClipMask.fromMap(mapOf("shape" to "rect", "points" to "junk"))!!.points.isEmpty())
    }

    @Test fun badPenMasksAreRejected() {
        val tooMany = List(17) { listOf(0, 0) }
        for (pts in listOf(null, "x", listOf(listOf(0, 0), listOf(1, 1)), tooMany, listOf(listOf(0, 0), listOf(1, 1), listOf(2, 0)),
            listOf(listOf(0, 0), listOf(1, 1), listOf(0)), listOf(listOf(0, 0), listOf(1, 1), listOf("a", 0)))) {
            assertThrows(pts.toString(), IllegalArgumentException::class.java) {
                ClipMask.fromMap(mapOf("shape" to "pen", "points" to pts))
            }
        }
    }

    @Test fun straightOutlineIsThePointsAndSmoothPassesThroughThem() {
        assertTrue(PenMask.outline(square, smooth = false).contentEquals(square.toFloatArray()))
        val curve = PenMask.outline(square, smooth = true, perEdge = 4)
        assertEquals(4 * 4 * 2, curve.size)
        for (i in 0 until 4) {
            assertEquals(square[i * 2], curve[i * 8], 1e-6f)
            assertEquals(square[i * 2 + 1], curve[i * 8 + 1], 1e-6f)
        }
        // Between corners the curve bulges outwards a little; pen_mask_test.dart checks the same sample.
        assertEquals(-0.296875f, curve[2], 1e-6f)
        assertEquals(-0.59375f, curve[3], 1e-6f)
    }

    @Test fun distanceIsSignedEvenOdd() {
        val o = square.toFloatArray()
        assertEquals(-.5f, PenMask.distance(o, 0f, 0f), 1e-6f)
        assertEquals(.25f, PenMask.distance(o, .75f, 0f), 1e-6f)
        assertEquals(-.1f, PenMask.distance(o, 0f, .4f), 1e-6f)
        assertEquals(sqrt2(.5f), PenMask.distance(o, 1f, 1f), 1e-5f)
        // A bow tie: the crossing point is on the edge, each lobe is inside.
        val bow = floatArrayOf(-1f, -1f, 1f, 1f, 1f, -1f, -1f, 1f)
        assertTrue(PenMask.distance(bow, .8f, 0f) < 0f)
        assertTrue(PenMask.distance(bow, 0f, .8f) > 0f)
    }

    @Test fun fieldRowsRunBottomUpAndPackingKeepsSixteenBits() {
        val o = floatArrayOf(-1f, -1f, 1f, -1f, 1f, 0f, -1f, 0f) // the lower half of the box
        val n = 8
        val f = PenMask.field(o, n)
        assertTrue(f[0 * n + n / 2] < 0f) // bottom row, inside
        assertTrue(f[(n - 1) * n + n / 2] > 0f) // top row, outside
        val bytes = PenMask.pack(f)
        for (i in f.indices) {
            val back = PenMask.decode(bytes[i * 4].toInt() and 0xFF, bytes[i * 4 + 1].toInt() and 0xFF)
            assertEquals(f[i], back, PenMask.D / 30000f)
            assertEquals(-1, bytes[i * 4 + 3].toInt())
        }
        // Far values clamp to the range.
        val far = PenMask.pack(floatArrayOf(100f, -100f))
        assertEquals(PenMask.D, PenMask.decode(far[0].toInt() and 0xFF, far[1].toInt() and 0xFF), 1e-6f)
        assertEquals(-PenMask.D, PenMask.decode(far[4].toInt() and 0xFF, far[5].toInt() and 0xFF), 1e-6f)
    }

    @Test fun texturesAreCachedPerShape() {
        val m = ClipMask(shape = "pen", points = square)
        val a = PenMask.texture(m)
        assertTrue(a === PenMask.texture(m.copy(x = .2f, feather = .5f)))
        assertFalse(a === PenMask.texture(m.copy(smooth = false)))
        assertEquals(PenMask.N * PenMask.N * 4, a.size)
    }

    @Test fun penMaskIsItsOwnPassAndShaderUsesEveryUniform() {
        val clock = ClipClock(0, 0, ClipSpeed.NORMAL)
        val fx = Compositing.effects(ClipMask(shape = "pen", points = square), null, PropTracks.NONE, clock)
        assertEquals(1, fx.size)
        assertTrue(fx[0] is PenMaskFx)
        for (u in listOf("uTexSampler", "uField", "uA", "uB", "uRes")) {
            assertTrue(u, Regex("""\b$u\b""").findAll(PenMask.FRAGMENT).count() >= 2)
        }
        assertTrue(PenMask.FRAGMENT.contains("const float N = 256.0;"))
        assertTrue(PenMask.FRAGMENT.contains("const float R = 1.1;"))
        for (reserved in listOf(" half ", " fixed ", " long ", " short ", " double ")) assertFalse(reserved, PenMask.FRAGMENT.contains(reserved))
    }

    private fun sqrt2(v: Float) = kotlin.math.sqrt(2f) * v
}
