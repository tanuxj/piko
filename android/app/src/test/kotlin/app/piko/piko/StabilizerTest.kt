package app.piko.piko

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin
import kotlin.random.Random

class StabilizerTest {
    /** A smooth, busy picture: a sum of waves, defined everywhere (centred pixels, y down). */
    private class Texture(seed: Int) {
        private val r = Random(seed)
        private val waves = List(14) { Triple(r.nextDouble(.04, .35), r.nextDouble(0.0, 2 * PI), r.nextDouble(0.0, 2 * PI)) }
        fun at(x: Double, y: Double): Double = 128 + waves.sumOf { (f, dir, ph) -> 9 * sin(f * (x * cos(dir) + y * sin(dir)) + ph) }
    }

    /** A w x h frame of [t] moved by [m]: the content at p comes from R(-turn)·(p - d). */
    private fun frame(t: Texture, w: Int, h: Int, m: FrameMove = FrameMove.STILL): ByteArray {
        val r = -m.turn * PI / 180
        return ByteArray(w * h) { i ->
            val x = i % w - w / 2.0 - m.dx
            val y = i / w - h / 2.0 - m.dy
            t.at(cos(r) * x - sin(r) * y, sin(r) * x + cos(r) * y).toInt().coerceIn(0, 255).toByte()
        }
    }

    @Test fun aShiftAndTurnBetweenFramesIsMeasuredToAFractionOfAPixel() {
        val t = Texture(3)
        val w = 320
        val h = 180
        val motion = GlobalMotion(w, h)
        for (want in listOf(FrameMove(3.4, -2.2, .8), FrameMove(-15.6, 9.3, -1.5), FrameMove(.3, .2, 0.0))) {
            val got = motion.estimate(frame(t, w, h), frame(t, w, h, want))!!
            assertEquals("dx of $want", want.dx, got.dx, .15)
            assertEquals("dy of $want", want.dy, got.dy, .15)
            assertEquals("turn of $want", want.turn, got.turn, .05)
        }
    }

    @Test fun somethingMovingInTheSceneDoesNotPullTheMove() {
        // Patches in one corner move their own way; the rest agree on the camera's move.
        val want = FrameMove(4.0, 1.0, .5)
        val r = want.turn * PI / 180
        val from = ArrayList<Pair<Double, Double>>()
        val to = ArrayList<Pair<Double, Double>>()
        for (j in -2..1) for (i in -3..2) {
            val p = i * 45.0 + 20 to j * 38.0 + 15
            from.add(p)
            val q = cos(r) * p.first - sin(r) * p.second + want.dx to sin(r) * p.first + cos(r) * p.second + want.dy
            to.add(if (i < -1 && j < 0) q.first + 11 to q.second - 7 else q)
        }
        val got = GlobalMotion.fitMove(from, to)!!
        assertEquals(want.dx, got.dx, 1e-6)
        assertEquals(want.dy, got.dy, 1e-6)
        assertEquals(want.turn, got.turn, 1e-6)
        assertNull("too few points", GlobalMotion.fitMove(from.take(3), to.take(3)))
    }

    @Test fun aFlatPictureGivesNoMove() {
        val flat = ByteArray(320 * 180) { 90 }
        assertNull(GlobalMotion(320, 180).estimate(flat, flat))
    }

    @Test fun movesAddUpToTheCameraPath() {
        // Drift right 10 px a frame on a 200 px wide frame, then a 90 degree turn about the centre.
        val path = Stabilizer.path(listOf(0L, 40L, 80L), listOf(FrameMove(10.0, 0.0, 0.0), FrameMove(0.0, 0.0, 90.0)), 200)
        assertEquals(.05, path[1].x, 1e-9)
        // The turn carries the centre's offset round with it: right becomes down.
        assertEquals(0.0, path[2].x, 1e-9)
        assertEquals(.05, path[2].y, 1e-9)
        assertEquals(90.0, path[2].a, 1e-9)
        assertEquals("a missing move is still", path[1].x, Stabilizer.path(listOf(0L, 40L, 80L), listOf(FrameMove(10.0, 0.0, 0.0), null), 200)[2].x, 1e-9)
    }

    @Test fun smoothingKeepsSteadyMotionAndIronsOutWobble() {
        val path = (0..200).map { i -> Stabilizer.Pose(i * 30L, .001 * i + .01 * sin(i * 1.7), 0.0, .5 * sin(i * 2.3)) }
        val smooth = Stabilizer.smooth(path, 250.0)
        for (i in 40..160) {
            assertEquals("the pan stays at $i", .001 * i, smooth[i].x, .0015)
            assertEquals("the wobble goes at $i", 0.0, smooth[i].a, .05)
        }
    }

    @Test fun aSteadyPanIsKeptRightToTheEnds() {
        // Uneven frame times, a pan and a slow turn: nothing to steady, so nothing moves and nothing zooms.
        var ms = 0L
        val path = (0..90).map { i -> ms += 30 + (i % 3) * 4; Stabilizer.Pose(ms, -.004 * ms / 33, .001 * ms / 33, .02 * ms / 33) }
        val smooth = Stabilizer.smooth(path, Stabilizer.Level.STEADY.sigmaMs)
        for (i in path.indices) {
            assertEquals(path[i].x, smooth[i].x, 1e-9)
            assertEquals(path[i].y, smooth[i].y, 1e-9)
            assertEquals(path[i].a, smooth[i].a, 1e-9)
        }
        assertEquals(1.0, Stabilizer.plan(path, Stabilizer.Level.STEADY, 16.0 / 9).zoom, 1e-9)
    }

    @Test fun zoomCoversTheMovedEdges() {
        assertEquals(1.0, Stabilizer.zoomFor(Stabilizer.Fix.NONE, 16.0 / 9), 1e-12)
        // A shift of 5% of the width needs the half width to shrink from .5 to .45.
        assertEquals(.5 / .45, Stabilizer.zoomFor(Stabilizer.Fix(0, 0.0, .05, 0.0), 16.0 / 9), 1e-9)
        // A turn of a wide frame: cos + aspect·sin.
        val a = 16.0 / 9
        val turn = 2.0
        val r = turn * PI / 180
        assertEquals(cos(r) + a * sin(r), Stabilizer.zoomFor(Stabilizer.Fix(0, turn, 0.0, 0.0), a), 1e-9)
        assertTrue(Stabilizer.zoomFor(Stabilizer.Fix(0, 0.0, .6, 0.0), a).isInfinite())
    }

    @Test fun eachFixPutsTheCameraOnItsSmoothedPath() {
        val path = (0..150).map { i -> Stabilizer.Pose(i * 33L, .002 * i + .008 * sin(i * 1.3), .006 * cos(i * 1.9), .4 * sin(i * 1.1)) }
        val plan = Stabilizer.plan(path, Stabilizer.Level.SMOOTH, 16.0 / 9)
        val smooth = Stabilizer.smooth(path, Stabilizer.Level.SMOOTH.sigmaMs)
        for (i in path.indices) {
            val f = plan.fixes[i]
            val r = f.turn * PI / 180
            val p = path[i]
            // The first frame's centre, moved by the fix, lands where the smoothed camera has it.
            assertEquals(smooth[i].x, cos(r) * p.x - sin(r) * p.y + f.vx, 1e-9)
            assertEquals(smooth[i].y, sin(r) * p.x + cos(r) * p.y + f.vy, 1e-9)
            assertEquals(smooth[i].a, p.a + f.turn, 1e-9)
        }
        assertTrue(plan.zoom > 1.0 && plan.zoom < 1.2)
        assertEquals(plan.zoom, plan.fixes.maxOf { Stabilizer.zoomFor(it, 16.0 / 9) }, 1e-9)
    }

    @Test fun aWildShakeIsCutBackToTheZoomLimit() {
        val path = (0..150).map { i -> Stabilizer.Pose(i * 33L, .15 * sin(i * .9), .1 * cos(i * 1.4), 6 * sin(i * .7)) }
        val plan = Stabilizer.plan(path, Stabilizer.Level.STEADY, 16.0 / 9)
        assertTrue(plan.zoom <= Stabilizer.MAX_ZOOM + 1e-9)
        for (f in plan.fixes) assertTrue(Stabilizer.zoomFor(f, 16.0 / 9) <= Stabilizer.MAX_ZOOM + 1e-9)
        // It still steadies: the corrected centre wanders much less than the raw one.
        val raw = path.map { hypot(it.x, it.y) }.average()
        val fixed = path.indices.map { i ->
            val f = plan.fixes[i]; val r = f.turn * PI / 180; val p = path[i]
            hypot(cos(r) * p.x - sin(r) * p.y + f.vx, sin(r) * p.x + cos(r) * p.y + f.vy)
        }.average()
        assertTrue("raw $raw, fixed $fixed", fixed < raw * .8)
    }

    @Test fun strongerLevelsNeedMoreZoom() {
        val path = (0..300).map { i -> Stabilizer.Pose(i * 33L, .003 * i + .01 * sin(i * 1.3) + .03 * sin(i * .05), .008 * cos(i * 1.7), .5 * sin(i * .9)) }
        val zooms = Stabilizer.Level.entries.map { Stabilizer.plan(path, it, 16.0 / 9).zoom }
        assertTrue(zooms.toString(), zooms[0] < zooms[1] && zooms[1] < zooms[2])
    }

    @Test fun fixesAreBlendedBetweenFramesAndHeldAtTheEnds() {
        val fixes = listOf(Stabilizer.Fix(100, 1.0, .01, 0.0), Stabilizer.Fix(200, 3.0, .03, -.02))
        val mid = Stabilizer.at(fixes, 150.0)
        assertEquals(2.0, mid.turn, 1e-12)
        assertEquals(.02, mid.vx, 1e-12)
        assertEquals(-.01, mid.vy, 1e-12)
        assertEquals(fixes[0], Stabilizer.at(fixes, 0.0))
        assertEquals(fixes[1], Stabilizer.at(fixes, 900.0))
    }

    @Test fun theMatrixMovesThePictureTheWayTheFixSays() {
        val a = 16.0 / 9
        fun apply(m: FloatArray, x: Double, y: Double) = m[0] * x + m[1] * y + m[2] to m[3] * x + m[4] * y + m[5]
        val still = Stabilizer.ndc(Stabilizer.Fix.NONE, 1.0, a)
        listOf(1f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 1f).forEachIndexed { i, v -> assertEquals(v, still[i], 0f) }
        // A tenth of the width right is a fifth of the -1..1 span; a tenth of the width down is 2·a/10 of it, downwards.
        val moved = Stabilizer.ndc(Stabilizer.Fix(0, 0.0, .1, .1), 1.0, a)
        assertEquals(.2, apply(moved, 0.0, 0.0).first, 1e-6)
        assertEquals(-.2 * a, apply(moved, 0.0, 0.0).second, 1e-6)
        // A quarter turn clockwise on a square picture: the right edge goes to the bottom.
        val turned = apply(Stabilizer.ndc(Stabilizer.Fix(0, 90.0, 0.0, 0.0), 1.0, 1.0), 1.0, 0.0)
        assertEquals(0.0, turned.first, 1e-6)
        assertEquals(-1.0, turned.second, 1e-6)
        // On a wide picture the turn happens in pixels: the right edge (half a width out) lands half a width below.
        val wide = apply(Stabilizer.ndc(Stabilizer.Fix(0, 90.0, 0.0, 0.0), 1.0, a), 1.0, 0.0)
        assertEquals(-a, wide.second, 1e-5)
        assertEquals(1.2, apply(Stabilizer.ndc(Stabilizer.Fix.NONE, 1.2, a), 1.0, 0.0).first, 1e-6)
    }

    @Test fun savedSteadinessIsCheckedWhenRead() {
        val good = mapOf("level" to "smooth", "aspect" to 1.7778, "path" to listOf(listOf(0, 0.0, 0.0, 0.0), listOf(33, .01, 0.0, .2)))
        val saved = Stabilizer.read(good)!!
        assertEquals(Stabilizer.Level.SMOOTH, saved.level)
        assertEquals(33L, saved.path[1].ms)
        assertNull(Stabilizer.read(null))
        for (bad in listOf(
            good + ("level" to "max"),
            good + ("aspect" to 0),
            good + ("path" to listOf(listOf(0, 0.0, 0.0, 0.0))),
            good + ("path" to listOf(listOf(50, 0.0, 0.0, 0.0), listOf(33, 0.0, 0.0, 0.0))),
            good + ("path" to listOf(listOf(0, 0.0, 0.0, 0.0), listOf(33, "x", 0.0, 0.0))),
        )) assertThrows(IllegalArgumentException::class.java) { Stabilizer.read(bad) }
    }

    @Test fun aSteadiedClipMeasuredFromFramesComesOutSteady() {
        // Frames of a shaking camera: a slow pan plus a jitter, measured frame to frame, then steadied.
        val t = Texture(11)
        // Analysis frames are 640 wide; a smaller grid measures turns less finely.
        val w = 480
        val h = 270
        val motion = GlobalMotion(w, h)
        val truth = (0..40).map { i -> Triple(1.5 * i + 4 * sin(i * 1.9), 3 * cos(i * 2.3), .6 * sin(i * 1.4)) }
        val frames = truth.map { (x, y, a) -> frame(t, w, h, FrameMove(x, y, a)) }
        val moves = (1 until frames.size).map { motion.estimate(frames[it - 1], frames[it]) }
        assertTrue(moves.all { it != null })
        // Each move between two frames is measured finely. (Adding them up drifts slowly, by about a
        // fifth of a degree over these 40 frames; the smoothing follows a slow drift, so only the
        // frame-to-frame accuracy shows in the result.)
        for (i in 1 until truth.size) {
            val (x0, y0, a0) = truth[i - 1]
            val (x1, y1, a1) = truth[i]
            val r = (a1 - a0) * PI / 180
            val m = moves[i - 1]!!
            assertEquals("turn into frame $i", a1 - a0, m.turn, .05)
            // The earlier frame's camera offset, turned by the step, plus the new offset.
            assertEquals("dx into frame $i", x1 - (cos(r) * x0 - sin(r) * y0), m.dx, .2)
            assertEquals("dy into frame $i", y1 - (sin(r) * x0 + cos(r) * y0), m.dy, .2)
        }
        val path = Stabilizer.path((0..40).map { it * 33L }, moves, w)
        val plan = Stabilizer.plan(path, Stabilizer.Level.SMOOTH, w.toDouble() / h)
        fun jitter(xs: List<Double>) = (1 until xs.size - 1).map { abs(xs[it] - (xs[it - 1] + xs[it + 1]) / 2) }.average()
        val fixedY = path.indices.map { i -> val f = plan.fixes[i]; val r = f.turn * PI / 180; sin(r) * path[i].x + cos(r) * path[i].y + f.vy }
        val fixedA = path.indices.map { path[it].a + plan.fixes[it].turn }
        assertTrue(jitter(fixedY) < jitter(path.map { it.y }) / 5)
        assertTrue(jitter(fixedA) < jitter(path.map { it.a }) / 5)
    }
}
