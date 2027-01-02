package app.piko.piko

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.ceil
import kotlin.math.hypot

class LayerBlurTest {
    private val wide = 16.0 / 9
    private fun at(m: DoubleArray, x: Double, y: Double) = doubleArrayOf(m[0] * x + m[1] * y + m[2], m[3] * x + m[4] * y + m[5])
    private fun near(expected: DoubleArray, actual: DoubleArray, tol: Double = 1e-9) = assertArrayEquals(expected, actual, tol)

    private fun fixture() = mapOf<String, Any?>("path" to "/owned/video.mp4", "sourceInMs" to 0,
        "sourceOutMs" to 3000, "sourceDurationMs" to 4000, "startMs" to 1000,
        "sourceWidth" to 640, "sourceHeight" to 360, "x" to .25, "y" to .25,
        "width" to .5, "opacity" to 1.0, "volume" to 0.0)

    @Test fun poseSpansTheLayersRectangle() {
        // x .25, y .1 (top-left, y down), .5 wide, .3 tall: centre (0, .5) in NDC with y up.
        val m = LayerBlur.pose(OverlayPose(.25, .1, .5, .3, 1.0), wide)
        near(doubleArrayOf(0.0, .5), at(m, 0.0, 0.0))
        near(doubleArrayOf(.5, .8), at(m, 1.0, 1.0))
        near(doubleArrayOf(-.5, .2), at(m, -1.0, -1.0))
    }

    @Test fun aTurnIsClockwiseAndKeepsPixelLengthsOnAWideCanvas() {
        val w = .2
        val m = LayerBlur.pose(OverlayPose(.4, .4, w, .2, 1.0, rotation = 90.0), wide)
        val centre = at(m, 0.0, 0.0)
        val right = at(m, 1.0, 0.0)
        // The layer's right edge turns to point down, still half its width away in pixels (1920 x 1080).
        assertEquals(centre[0], right[0], 1e-9)
        assertTrue(right[1] < centre[1])
        assertEquals(w * 1920 / 2, (centre[1] - right[1]) * 1080 / 2, 1e-6)
    }

    @Test fun aStillLayerReadsOnceAtItsPlace() {
        val m = LayerBlur.pose(OverlayPose(.25, .25, .5, .5, 1.0), wide)
        val plan = LayerBlur.plan({ m }, 1_000_000, MotionBlur.MAX_SHUTTER_US, 1920, 1080)
        assertEquals(1, plan.taps)
        assertFalse(plan.jitter)
        // The canvas centre reads the layer's centre; the layer's corner reads its corner.
        near(doubleArrayOf(0.0, 0.0), plan.read(.5, 0.0, 0.0))
        near(doubleArrayOf(1.0, 1.0), plan.read(.5, .5, .5))
    }

    @Test fun aSlideIsSpreadOverTheShutterCentredOnTheFrame() {
        // 1 NDC unit a second to the right: over 1/15 s that is 0.0667 NDC = 64 px on a 1920 canvas.
        val pose = { t: Long -> LayerBlur.pose(OverlayPose(.25 + t / 2e6, .25, .5, .5, 1.0), wide) }
        val plan = LayerBlur.plan(pose, 1_000_000, MotionBlur.MAX_SHUTTER_US, 1920, 1080)
        val travel = 1920.0 / 2 * MotionBlur.MAX_SHUTTER_US / 1e6
        assertEquals(ceil(travel / MotionBlur.TAP_SPACING).toInt(), plan.taps)
        // The middle of the shutter is the frame's own placement; the ends are half the travel either side.
        val mid = MotionBlur.invert(pose(1_000_000))
        near(at(mid, .3, .1), plan.read(.5, .3, .1), 1e-6)
        val start = plan.read(0.0, 0.0, 0.0)
        val end = plan.read(1.0, 0.0, 0.0)
        assertEquals(travel, hypot((end[0] - start[0]) * .5 * 1920 / 2, 0.0), 1e-3)
    }

    @Test fun aFastTurnIsCappedAndJittered() {
        val pose = { t: Long -> LayerBlur.pose(OverlayPose(.3, .3, .4, .4, 1.0, rotation = t / 1000.0), wide) }
        val plan = LayerBlur.plan(pose, 500_000, MotionBlur.MAX_SHUTTER_US, 1920, 1080)
        assertEquals(MotionBlur.MAX_TAPS, plan.taps)
        assertTrue(plan.jitter)
    }

    @Test fun blurIsReadFromThePayload() {
        assertFalse(VideoOverlaySpec.read(fixture(), 1920, 1080, 8_000_000)!!.blurred)
        val spec = VideoOverlaySpec.read(fixture() + ("blur" to .5), 1920, 1080, 8_000_000)!!
        assertEquals(.5f, spec.blur)
        assertTrue(spec.blurred)
        for (bad in listOf(-.1, 1.5, Double.NaN)) {
            assertThrows(IllegalArgumentException::class.java) { VideoOverlaySpec.read(fixture() + ("blur" to bad), 1920, 1080, 8_000_000) }
        }
    }

    @Test fun theMatrixMatchesThePoseAndStaysInsideTheLayer() {
        val slideIn = mapOf("enter" to "slide", "enterMs" to 500, "enterEdge" to "left",
            "exit" to "none", "exitMs" to 0, "exitEdge" to "right")
        val spec = VideoOverlaySpec.read(fixture() + ("animation" to slideIn) + ("blur" to 1.0), 1920, 1080, 8_000_000)!!
        val mid = 2_000_000L
        near(LayerBlur.pose(spec.pose(mid), wide), spec.matrix(mid, wide))
        // Before the layer starts, the pose read is its first frame (slid off to the left), not its resting place.
        near(spec.matrix(spec.startUs, wide), spec.matrix(spec.startUs - 30_000, wide))
        assertTrue(spec.matrix(spec.startUs, wide)[2] < spec.matrix(mid, wide)[2])
        near(spec.matrix(spec.endUs - 1, wide), spec.matrix(spec.endUs + 30_000, wide))
    }

    @Test fun theShaderAveragesByAlphaAndClearsAroundTheLayer() {
        val f = LayerBlur.FRAGMENT
        assertTrue(f.contains("sum += vec4(s.rgb * w, w)"))
        assertTrue(f.contains("sum.rgb / sum.a"))
        assertTrue(f.contains("vec4(0.0)"))
        for (u in listOf("uA", "uB", "uC", "uTaps", "uJitter", "uTexSampler")) assertTrue(u, f.contains("uniform") && f.contains(u))
    }
}
