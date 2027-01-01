package app.piko.piko

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin

class ShapeTrackerTest {
    private val w = 320
    private val h = 180

    /** [points] turned clockwise by [deg] (y down) and scaled by [k] about (0, 0), then moved by [dx], [dy]. */
    private fun moved(points: List<Pair<Float, Float>>, deg: Double, k: Double, dx: Float = 0f, dy: Float = 0f) =
        points.map { (x, y) ->
            val r = deg * PI / 180
            ((k * (x * cos(r) - y * sin(r))).toFloat() + dx) to ((k * (x * sin(r) + y * cos(r))).toFloat() + dy)
        }

    private val square = listOf(-10f to -10f, 10f to -10f, -10f to 10f, 10f to 10f)

    @Test fun fitsAnExactTurnAndScale() {
        val (k, deg) = ShapeTracker.fit(square, moved(square, 30.0, 1.5, 40f, -7f))!!
        assertEquals(1.5f, k, 1e-4f)
        assertEquals("clockwise is positive on a y-down picture", 30f, deg, 1e-3f)
        val (k2, deg2) = ShapeTracker.fit(square, moved(square, -100.0, .6))!!
        assertEquals(.6f, k2, 1e-4f)
        assertEquals(-100f, deg2, 1e-3f)
    }

    @Test fun needsTwoSeparatePoints() {
        assertNull(ShapeTracker.fit(square.take(1), square.take(1)))
        assertNull(ShapeTracker.fit(listOf(1f to 1f, 1f to 1f), listOf(2f to 2f, 3f to 3f)))
    }

    @Test fun aPointThatWentAstrayIsLeftOut() {
        val to = moved(square, 20.0, 1.2).toMutableList()
        to[3] = to[3].first + 30f to to[3].second - 25f
        val plain = ShapeTracker.fit(square, to)!!
        val (group, fit) = ShapeTracker.choose(listOf(0, 1, 2, 3), square, to, 4f, 1.15f, 18f)!!
        assertTrue("one stray point pulls a plain fit off (${plain.second})", abs(plain.second - 20f) > 2f)
        assertEquals(listOf(0, 1, 2), group)
        assertEquals(1.2f, fit.first, 1e-3f)
        assertEquals(20f, fit.second, 1e-2f)
    }

    @Test fun twoPointsThatJumpTogetherAreLeftOut() {
        // Two opposite corners slid toward the middle: on their own they agree, but they would shrink the box.
        val to = moved(square, 4.0, 1.0).toMutableList()
        to[0] = to[0].first + 7f to to[0].second + 7f
        to[3] = to[3].first - 7f to to[3].second - 7f
        val (group, fit) = ShapeTracker.choose(listOf(0, 1, 2, 3), square, to, 4f, 1f, 3f)!!
        assertEquals(listOf(1, 2), group)
        assertEquals(1f, fit.first, 1e-3f)
        assertEquals(4f, fit.second, 1e-2f)
    }

    @Test fun aJumpInSizeOrTurnIsNotBelieved() {
        assertNull(ShapeTracker.choose(listOf(0, 1, 2, 3), square, moved(square, 40.0, 1.0), 4f, 1f, 0f))
        assertNull(ShapeTracker.choose(listOf(0, 1, 2, 3), square, moved(square, 0.0, 1.6), 4f, 1f, 0f))
        assertNull(ShapeTracker.choose(listOf(2), square, moved(square, 0.0, 1.0), 4f, 1f, 0f))
    }

    @Test fun turnsAreCountedPastAHalfTurn() {
        assertEquals(190f, ShapeTracker.unwrap(-170f, 175f), 1e-3f)
        assertEquals(-350f, ShapeTracker.unwrap(10f, -340f), 1e-3f)
        assertEquals(20f, ShapeTracker.unwrap(20f, 10f), 1e-3f)
    }

    /** A still, busy background. */
    private fun background(i: Int, j: Int): Double {
        var n = (i * 73856093) xor (j * 19349663)
        n = (n xor (n ushr 13)) * 1274126177
        val grain = ((n ushr 8) and 0xFF) / 255.0
        return 90 + 25 * sin(i * .11 + j * .05) + 20 * cos(j * .17 - i * .03) + 18 * grain
    }

    /** A 64 px textured square at ([cx], [cy]) turned clockwise by [deg] and scaled by [k]. */
    private fun frame(cx: Double, cy: Double, deg: Double, k: Double): ByteArray {
        val out = ByteArray(w * h)
        val r = deg * PI / 180
        for (j in 0 until h) for (i in 0 until w) {
            val dx = i + .5 - cx
            val dy = j + .5 - cy
            // Back into the square's own coordinates.
            val u = (dx * cos(r) + dy * sin(r)) / k
            val v = (-dx * sin(r) + dy * cos(r)) / k
            val value = if (abs(u) < 32 && abs(v) < 32) {
                150 + 55 * sin(u * .33) * cos(v * .27) + 35 * sin((u + 2 * v) * .19) + 25 * cos((u - v) * .41)
            } else background(i, j)
            out[j * w + i] = value.coerceIn(0.0, 255.0).toInt().toByte()
        }
        return out
    }

    @Test fun followsAnObjectThatTurnsAndGrows() {
        val t = ShapeTracker(w, h, frame(160.0, 90.0, 0.0, 1.0), 160f, 90f, 64f, 64f)
        for (n in 1..15) {
            val deg = 2.0 * n
            val k = 1 + .01 * n
            t.step(frame(160 + 1.5 * n, 90 - .8 * n, deg, k))
            assertEquals("turn at frame $n", deg.toFloat(), t.rotation, 2.5f)
            assertEquals("size at frame $n", k.toFloat(), t.scale, .05f)
            assertEquals("x at frame $n", (160 + 1.5 * n).toFloat(), t.x, 1f)
            assertEquals("y at frame $n", (90 - .8 * n).toFloat(), t.y, 1f)
        }
    }

    @Test fun anOffCentreSpotIsCarriedRoundAsTheThingSpins() {
        // The box is on the top-right quarter of a square that spins about its own middle.
        val t = ShapeTracker(w, h, frame(160.0, 90.0, 0.0, 1.0), 176f, 74f, 30f, 30f)
        for (n in 1..40) {
            val r = 2.0 * n * PI / 180
            t.step(frame(160.0, 90.0, 2.0 * n, 1.0))
            val wantX = 160 + 16 * cos(r) + 16 * sin(r)
            val wantY = 90 + 16 * sin(r) - 16 * cos(r)
            assertEquals("x at frame $n", wantX.toFloat(), t.x, 1.5f)
            assertEquals("y at frame $n", wantY.toFloat(), t.y, 1.5f)
        }
    }

    @Test fun keepsCountAcrossAFastLongTurn() {
        val t = ShapeTracker(w, h, frame(160.0, 90.0, 0.0, 1.0), 160f, 90f, 64f, 64f)
        for (n in 1..30) {
            val deg = 2.0 * n
            val k = 1 + .005 * n
            t.step(frame(160 + 1.0 * n, 90 - .5 * n, deg, k))
            assertEquals("turn at frame $n", deg.toFloat(), t.rotation, 1f)
            assertEquals("size at frame $n", k.toFloat(), t.scale, .02f)
        }
    }

    @Test fun followsAShrinkingObjectTurningTheOtherWay() {
        val t = ShapeTracker(w, h, frame(150.0, 95.0, 0.0, 1.0), 150f, 95f, 64f, 64f)
        for (n in 1..20) {
            val deg = -1.5 * n
            val k = 1 - .015 * n
            t.step(frame(150 - .7 * n, 95 + .4 * n, deg, k))
            assertEquals("turn at frame $n", deg.toFloat(), t.rotation, 1f)
            assertEquals("size at frame $n", k.toFloat(), t.scale, .02f)
        }
    }

    @Test fun aBigBoxIsFollowedOnASmallerFrameAndQuickly() {
        val bw = 640; val bh = 360
        fun big(cx: Double, cy: Double, deg: Double, k: Double): ByteArray {
            val out = ByteArray(bw * bh)
            val r = deg * PI / 180
            for (j in 0 until bh) for (i in 0 until bw) {
                val dx = i + .5 - cx; val dy = j + .5 - cy
                val u = (dx * cos(r) + dy * sin(r)) / k / 3
                val v = (-dx * sin(r) + dy * cos(r)) / k / 3
                val value = if (abs(u) < 32 && abs(v) < 32) {
                    150 + 55 * sin(u * .33) * cos(v * .27) + 35 * sin((u + 2 * v) * .19) + 25 * cos((u - v) * .41)
                } else background(i / 3, j / 3)
                out[j * bw + i] = value.coerceIn(0.0, 255.0).toInt().toByte()
            }
            return out
        }
        val frames = (0..12).map { n -> big(320 + 3.0 * n, 180 - 1.5 * n, 1.5 * n, 1 + .008 * n) }
        val t = ShapeTracker(bw, bh, frames[0], 320f, 180f, 192f, 192f)
        val began = System.nanoTime()
        for (n in 1..12) t.step(frames[n], 3f, -1.5f)
        val ms = (System.nanoTime() - began) / 1e6 / 12
        assertEquals(18f, t.rotation, 1f)
        assertEquals(1.096f, t.scale, .02f)
        assertTrue("a frame took $ms ms", ms < 40)
    }

    @Test fun aStillObjectStaysAtOneAndZero() {
        val still = frame(140.0, 80.0, 0.0, 1.0)
        val t = ShapeTracker(w, h, still, 140f, 80f, 64f, 64f)
        repeat(6) { t.step(still) }
        assertEquals(1f, t.scale, .01f)
        assertEquals(0f, t.rotation, .5f)
    }
}
