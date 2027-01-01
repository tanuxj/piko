package app.piko.piko

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin

class MotionTrackerTest {
    private val w = 320
    private val h = 180

    /** A still, busy background. */
    private fun background(i: Int, j: Int): Double {
        var n = (i * 73856093) xor (j * 19349663)
        n = (n xor (n ushr 13)) * 1274126177
        val grain = ((n ushr 8) and 0xFF) / 255.0
        return 90 + 25 * sin(i * .11 + j * .05) + 20 * cos(j * .17 - i * .03) + 18 * grain
    }

    /** A 30 px textured square centred at ([cx], [cy]); positions may be fractional. */
    private fun frame(cx: Double, cy: Double, gain: Double = 1.0, lift: Double = 0.0, show: Boolean = true): ByteArray {
        val out = ByteArray(w * h)
        for (j in 0 until h) for (i in 0 until w) {
            val dx = i + .5 - cx
            val dy = j + .5 - cy
            val v = if (show && kotlin.math.abs(dx) < 15 && kotlin.math.abs(dy) < 15) {
                150 + 60 * sin(dx * .45) * cos(dy * .3) + 35 * sin((dx + 2 * dy) * .25)
            } else background(i, j)
            out[j * w + i] = (v * gain + lift).coerceIn(0.0, 255.0).toInt().toByte()
        }
        return out
    }

    private fun tracker(cx: Double, cy: Double) = MotionTracker(w, h, frame(cx, cy), cx.toFloat(), cy.toFloat(), 30f, 30f)

    @Test fun followsASteadyMoveToWithinAPixel() {
        val t = tracker(80.0, 60.0)
        for (k in 1..40) {
            val cx = 80 + 3.3 * k
            val cy = 60 + 1.7 * k
            val s = t.step(frame(cx, cy))
            assertTrue("frame $k score $s", s > .8f)
            assertTrue("frame $k at ${t.x},${t.y} not $cx,$cy", hypot(t.x - cx, t.y - cy) < 1.0)
        }
        assertFalse(t.lost)
    }

    @Test fun findsHalfPixelMoves() {
        val t = tracker(100.0, 90.0)
        var worst = 0.0
        for (k in 1..12) {
            t.step(frame(100 + .5 * k, 90 - .25 * k))
            worst = maxOf(worst, hypot(t.x - (100 + .5 * k), t.y - (90 - .25 * k)))
        }
        assertTrue("worst error $worst", worst < .35)
    }

    @Test fun keepsUpWithAFastMoveAndALightingChange() {
        val t = tracker(40.0, 90.0)
        for (k in 1..18) {
            val cx = 40 + 13.0 * k
            t.step(frame(cx, 90.0, gain = 1 - k * .02, lift = k * 2.0))
            assertTrue("frame $k at ${t.x} not $cx", kotlin.math.abs(t.x - cx) < 1.0)
        }
    }

    @Test fun saysSoWhenTheThingIsGone() {
        val t = tracker(160.0, 90.0)
        t.step(frame(162.0, 90.0))
        assertFalse(t.lost)
        var frames = 0
        while (!t.lost && frames < 10) { t.step(frame(0.0, 0.0, show = false)); frames++ }
        assertTrue(t.lost)
        assertEquals(MotionTracker.LOST_FRAMES, frames)
        assertEquals(0f, t.step(frame(162.0, 90.0)), 0f)
    }

    @Test fun staysInsideTheFrame() {
        val t = MotionTracker(w, h, frame(160.0, 90.0), 2f, 178f, 30f, 30f)
        assertEquals(15f, t.x, 1e-6f)
        assertEquals(165f, t.y, 1e-6f)
        assertThrows(IllegalArgumentException::class.java) { MotionTracker(w, h, ByteArray(10), 10f, 10f, 20f, 20f) }
        assertThrows(IllegalArgumentException::class.java) { t.step(ByteArray(5)) }
    }

    @Test fun scoreIsNormalisedCrossCorrelation() {
        val img = frame(160.0, 90.0)
        val p = MotionTracker.normalised(MotionTracker.cut(img, w, 145, 75, 30, 30))
        assertEquals(1f, MotionTracker.score(img, w, 145, 75, p, 30, 30), 1e-4f)
        val flipped = ByteArray(img.size) { (255 - (img[it].toInt() and 0xFF)).toByte() }
        assertEquals(-1f, MotionTracker.score(flipped, w, 145, 75, p, 30, 30), 1e-4f)
        val flat = ByteArray(w * h) { 77 }
        assertEquals(0f, MotionTracker.score(flat, w, 0, 0, p, 30, 30), 0f)
        assertTrue(MotionTracker.normalised(FloatArray(9) { 5f }).all { it == 0f })
    }

    @Test fun captureKeepsTheCanvasShape() {
        assertEquals(360 to 640, MotionTrack.sizeFor(1080, 1920))
        assertEquals(640 to 360, MotionTrack.sizeFor(1920, 1080))
        assertEquals(640 to 640, MotionTrack.sizeFor(1080, 1080))
        assertEquals(100 to 50, MotionTrack.sizeFor(100, 50))
    }
}
