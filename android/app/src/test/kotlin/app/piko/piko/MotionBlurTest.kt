package app.piko.piko

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin

class MotionBlurTest {
    private val eps = 1e-9

    private fun assertMatrix(expected: DoubleArray, actual: DoubleArray, tol: Double = eps) {
        for (i in 0 until 9) assertEquals("element $i", expected[i], actual[i], tol)
    }

    private fun apply(m: DoubleArray, x: Double, y: Double) =
        doubleArrayOf(m[0] * x + m[1] * y + m[2], m[3] * x + m[4] * y + m[5])

    /** android.graphics.Matrix post-operations, rebuilt: each one multiplies on the left. */
    private fun post(m: DoubleArray, op: DoubleArray) = MotionBlur.times(op, m)
    private fun scale(x: Double, y: Double) = doubleArrayOf(x, 0.0, 0.0, 0.0, y, 0.0, 0.0, 0.0, 1.0)
    private fun rotate(deg: Double): DoubleArray {
        val r = deg * PI / 180
        return doubleArrayOf(cos(r), -sin(r), 0.0, sin(r), cos(r), 0.0, 0.0, 0.0, 1.0)
    }
    private fun translate(x: Double, y: Double) = doubleArrayOf(1.0, 0.0, x, 0.0, 1.0, y, 0.0, 0.0, 1.0)

    private data class Case(val zoom: Double, val flip: Boolean, val turn: Double, val x: Double, val y: Double)

    @Test fun thePoseIsTheSamePlacementClipsAlwaysHad() {
        val aspect = 9.0 / 16
        for (k in listOf(Case(1.0, false, 0.0, 0.0, 0.0), Case(1.6, false, 30.0, 0.2, -0.3),
            Case(0.7, true, -75.0, -0.5, 0.4), Case(2.4, true, 180.0, 0.9, 0.9))) {
            var old = scale(if (k.flip) -k.zoom else k.zoom, k.zoom)
            if (k.turn != 0.0) {
                old = post(old, scale(aspect, 1.0)); old = post(old, rotate(-k.turn)); old = post(old, scale(1 / aspect, 1.0))
            }
            old = post(old, translate(k.x, -k.y))
            assertMatrix(old, MotionBlur.pose(k.zoom, k.flip, k.turn, k.x, k.y, aspect))
        }
    }

    @Test fun aTurnIsClockwiseAndKeepsPixelLengthsOnAWideCanvas() {
        val aspect = 16.0 / 9
        val m = MotionBlur.pose(1.0, false, 90.0, 0.0, 0.0, aspect)
        // The right edge's middle (half a width right of centre) goes half a width DOWN: clockwise, y up.
        val p = apply(m, 1.0, 0.0)
        assertEquals(0.0, p[0], eps)
        assertEquals(-aspect, p[1], eps)
        val w = 1920.0
        val h = 1080.0
        val m2 = MotionBlur.pose(1.0, false, 37.0, 0.0, 0.0, w / h)
        for ((x, y) in listOf(0.3 to 0.1, -0.8 to 0.5, 0.0 to -1.0)) {
            val q = apply(m2, x, y)
            assertEquals(hypot(x * w / 2, y * h / 2), hypot(q[0] * w / 2, q[1] * h / 2), 1e-6)
        }
    }

    @Test fun invertUndoesAPose() {
        val m = MotionBlur.pose(1.7, true, 23.0, -0.3, 0.6, 0.5625)
        assertMatrix(doubleArrayOf(1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0), MotionBlur.times(MotionBlur.invert(m), m), 1e-12)
        assertThrows(IllegalArgumentException::class.java) { MotionBlur.invert(DoubleArray(9)) }
    }

    @Test fun aStillPoseNeedsOneTapAtThePose() {
        val m = MotionBlur.pose(1.3, false, 10.0, 0.1, 0.2, 0.5625)
        val plan = MotionBlur.plan({ m }, 1_000_000, 33_333, 1080, 1920)
        assertEquals(1, plan.taps)
        assertFalse(plan.jitter)
        val inv = MotionBlur.invert(m)
        for (u in listOf(0.0, 0.5, 1.0)) {
            val r = plan.read(u, 0.4, -0.2)
            val e = apply(inv, 0.4, -0.2)
            assertEquals(e[0], r[0], 1e-9); assertEquals(e[1], r[1], 1e-9)
        }
    }

    @Test fun aSlideIsSmearedAcrossTheShutterCentredOnTheFrame() {
        // x runs at 1 NDC unit per second (half the frame width a second).
        val pose = { us: Long -> MotionBlur.pose(1.0, false, 0.0, us / 1e6, 0.0, 0.5625) }
        val shutter = MotionBlur.shutterUs(0.45)
        assertEquals(30_000L, shutter)
        val plan = MotionBlur.plan(pose, 200_000, shutter, 1080, 1920)
        // The content under a pixel travels 1 unit/s x 30 ms x 540 px = 16.2 px: 11 taps, under 1.5 px apart.
        assertEquals(11, plan.taps)
        assertFalse(plan.jitter)
        // Point u of the shutter reads the input where the picture was at 0.2 s + (u - 0.5) x shutter.
        for (u in listOf(0.0, 0.25, 0.5, 1.0)) {
            val t = 0.2 + (u - 0.5) * shutter / 1e6
            val r = plan.read(u, 0.5, 0.5)
            assertEquals(0.5 - t, r[0], 1e-6)
            assertEquals(0.5, r[1], 1e-9)
        }
    }

    @Test fun aSpinIsFollowedAlongItsArc() {
        // A quarter turn a second, about the centre: the quadratic must track the true arc, not a straight chord.
        val pose = { us: Long -> MotionBlur.pose(1.0, false, 90.0 * us / 1e6, 0.0, 0.0, 0.5625) }
        val shutter = MotionBlur.MAX_SHUTTER_US
        val t = 1_500_000L
        val plan = MotionBlur.plan(pose, t, shutter, 1080, 1920)
        var worst = 0.0
        for (k in 0..10) {
            val u = k / 10.0
            val exact = apply(MotionBlur.invert(pose(t + ((u - 0.5) * shutter).toLong())), 0.9, 0.9)
            val r = plan.read(u, 0.9, 0.9)
            worst = maxOf(worst, hypot(exact[0] - r[0], exact[1] - r[1]))
        }
        assertTrue("arc error $worst", worst < 2e-4)
        // The middle of the shutter is the frame's own pose, exactly.
        val mid = apply(MotionBlur.invert(pose(t)), 0.9, 0.9)
        val r = plan.read(0.5, 0.9, 0.9)
        assertEquals(mid[0], r[0], 1e-9); assertEquals(mid[1], r[1], 1e-9)
    }

    @Test fun aWhipCapsTheTapsAndTurnsStepsIntoGrain() {
        val pose = { us: Long -> MotionBlur.pose(1.0, false, 0.0, 20.0 * us / 1e6, 0.0, 0.5625) }
        val plan = MotionBlur.plan(pose, 50_000, MotionBlur.MAX_SHUTTER_US, 1080, 1920)
        assertEquals(MotionBlur.MAX_TAPS, plan.taps)
        assertTrue(plan.jitter)
    }

    @Test fun aZoomSmearsTheEdgesMoreThanTheCentre() {
        val pose = { us: Long -> MotionBlur.pose(1.0 + us / 1e6, false, 0.0, 0.0, 0.0, 0.5625) }
        val plan = MotionBlur.plan(pose, 500_000, MotionBlur.shutterUs(1.0), 1080, 1920)
        assertTrue(plan.taps > 1)
        val c0 = plan.read(0.0, 0.0, 0.0)
        val c1 = plan.read(1.0, 0.0, 0.0)
        assertEquals(0.0, hypot(c1[0] - c0[0], c1[1] - c0[1]), 1e-12)
        val e0 = plan.read(0.0, 1.0, 1.0)
        val e1 = plan.read(1.0, 1.0, 1.0)
        assertTrue(hypot(e1[0] - e0[0], e1[1] - e0[1]) > 0.03)
    }

    @Test fun shutterAndColumns() {
        assertEquals(0L, MotionBlur.shutterUs(0.0))
        assertEquals(MotionBlur.MAX_SHUTTER_US, MotionBlur.shutterUs(1.0))
        assertEquals(MotionBlur.MAX_SHUTTER_US, MotionBlur.shutterUs(3.0))
        assertEquals(0L, MotionBlur.shutterUs(-1.0))
        val c = MotionBlur.columns(doubleArrayOf(1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 9.0))
        assertEquals(listOf(1f, 4f, 7f, 2f, 5f, 8f, 3f, 6f, 9f), c.toList())
    }

    @Test fun theShaderIsComplete() {
        val src = MotionBlur.FRAGMENT
        for (u in listOf("uA", "uB", "uC", "uTaps", "uJitter", "uTexSampler")) assertTrue(u, src.contains(u))
        assertTrue(src.contains("const int MAX_TAPS = ${MotionBlur.MAX_TAPS};"))
        assertEquals(src.count { it == '{' }, src.count { it == '}' })
        assertEquals(src.count { it == '(' }, src.count { it == ')' })
    }
}
