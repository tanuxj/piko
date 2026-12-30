package app.piko.piko

import org.junit.Assert.*
import org.junit.Test

class TransitionFxTest {
    private fun st(kind: String, incoming: Boolean, top: Boolean, p: Float, dir: String = "left") =
        TransitionFx.state(kind, dir, incoming, top, p)

    private val slides = setOf("swipe", "push", "whipPan")

    @Test fun everyKindStartsOnTheOutgoingClipAndEndsOnTheIncomingOne() {
        // Mask wipes are cut by the shader, not by opacity; TransitionShadersTest covers them.
        for (kind in TransitionFx.KINDS - TransitionShaders.MASKED) for (topIsIncoming in listOf(true, false)) {
            val top0 = st(kind, topIsIncoming, true, 0f)
            val top1 = st(kind, topIsIncoming, true, 1f)
            if (kind in slides) {
                // Slides hide the incoming clip by position, not opacity.
                val off0 = Math.abs(top0.dx) + Math.abs(top0.dy)
                val off1 = Math.abs(top1.dx) + Math.abs(top1.dy)
                assertEquals("$kind start", if (topIsIncoming) 2f else 0f, off0, 1e-4f)
                assertEquals("$kind end", if (topIsIncoming) 0f else 2f, off1, 1e-4f)
            } else {
                assertEquals("$kind start", if (topIsIncoming) 0f else 1f, top0.alpha, 1e-4f)
                assertEquals("$kind end", if (topIsIncoming) 1f else 0f, top1.alpha, 1e-4f)
            }
        }
    }

    @Test fun incomingEndsAtRestForEveryKind() {
        for (kind in TransitionFx.KINDS) {
            val s = st(kind, true, true, 1f)
            assertEquals(kind, 1f, s.scale, 1e-3f)
            assertEquals(kind, 0f, s.dx, 1e-4f); assertEquals(kind, 0f, s.dy, 1e-4f)
        }
    }

    @Test fun pushMovesBothLanesTogetherInTheChosenDirection() {
        val mid = 0.5f
        val out = st("push", false, true, mid, "left"); val inc = st("push", true, false, mid, "left")
        assertEquals(-1f, out.dx, 1e-4f)
        assertEquals(1f, inc.dx, 1e-4f)
        assertEquals(2f, inc.dx - out.dx, 1e-4f) // seamless: one frame apart
        val up = st("push", false, true, mid, "up"); assertEquals(1f, up.dy, 1e-4f)
        val down = st("push", false, true, mid, "down"); assertEquals(-1f, down.dy, 1e-4f)
        assertEquals(1f, st("push", false, true, mid, "right").dx, 1e-4f)
    }

    @Test fun swipeMovesOnlyTheTopLane() {
        assertEquals(0f, st("swipe", false, false, .5f).dx, 1e-6f)
        assertEquals(0f, st("swipe", true, false, .5f).dx, 1e-6f)
        assertNotEquals(0f, st("swipe", false, true, .5f).dx)
        assertEquals(1f, st("swipe", false, true, .5f).alpha, 1e-6f)
    }

    @Test fun whipIsSlowerAtTheStartThanPush() {
        assertTrue(Math.abs(st("whipPan", false, true, .25f).dx) < Math.abs(st("push", false, true, .25f).dx))
    }

    @Test fun dipBlackGoesThroughBlackAtTheMiddle() {
        assertEquals(0f, st("dipBlack", false, true, .5f).alpha, 1e-6f)
        assertEquals(0f, st("dipBlack", true, false, .5f).alpha, 1e-6f)
        assertEquals(.5f, st("dipBlack", false, true, .25f).alpha, 1e-6f)
        assertEquals(.5f, st("dipBlack", true, false, .75f).alpha, 1e-6f)
    }

    @Test fun glitchAndMatchCutAreHardCuts() {
        for (kind in listOf("glitch", "matchCut")) {
            val before = st(kind, true, true, .49f).alpha
            val after = st(kind, true, true, .51f).alpha
            assertEquals(kind, 0f, before, 0f); assertEquals(kind, 1f, after, 0f)
            // No half-transparent frames.
            for (i in 0..20) assertTrue(st(kind, false, true, i / 20f).alpha.let { it == 0f || it == 1f })
        }
        assertTrue(Math.abs(st("glitch", true, true, .6f).dx) <= .1f)
        // deterministic
        assertEquals(st("glitch", true, true, .6f), st("glitch", true, true, .6f))
        assertEquals(TransitionFx.jitter(3, 7), TransitionFx.jitter(3, 7), 0f)
        for (step in 0..40) assertTrue(TransitionFx.jitter(step, 3) in -1f..1f)
    }

    @Test fun zoomOnlyEverMagnifies() {
        for (i in 0..10) {
            assertTrue(st("zoom", false, true, i / 10f).scale >= 1f)
            assertTrue(st("zoom", true, false, i / 10f).scale >= 1f)
        }
    }

    @Test fun flashesPeakInTheMiddleAndOnlyForTheirKinds() {
        assertEquals(0f, TransitionFx.flash("filmBurn", TransitionFx.FLASH_BURN, 0f), 1e-6f)
        assertEquals(.9f, TransitionFx.flash("filmBurn", TransitionFx.FLASH_BURN, .5f), 1e-6f)
        assertEquals(0f, TransitionFx.flash("filmBurn", TransitionFx.FLASH_CYAN, .5f), 0f)
        assertEquals(0f, TransitionFx.flash("dissolve", TransitionFx.FLASH_BURN, .5f), 0f)
        val g = (0 until 16).map { TransitionFx.flash("glitch", TransitionFx.FLASH_MAGENTA, it / 16f) }
        assertTrue(g.any { it > 0f } && g.all { it <= .35f })
    }

    @Test fun badInputIsRejected() {
        assertThrows(IllegalArgumentException::class.java) { TransitionFx.state("wipeX", "left", true, true, .5f) }
        assertThrows(IllegalArgumentException::class.java) { TransitionFx.state("push", "diagonal", true, true, .5f) }
    }

    @Test fun timelineAppliesEachJoinsOwnKind() {
        val t = TransitionTimeline(listOf(4000, 4000, 4000), listOf(0, 1000, 1000), null,
            listOf("dissolve", "push", "dipBlack"), listOf("left", "up", "left"))
        // First join: clip 1 is lane 1 (bottom) entering while clip 0 (lane 0, top) leaves.
        val joinStart = t.startsUs[1]
        val mid = joinStart + 500_000
        val top = t.laneState(0, mid)
        assertEquals(0f, top.dx, 1e-4f); assertEquals(1f, top.dy, 1e-4f) // outgoing clip pushed up
        val bottom = t.laneState(1, mid)
        assertEquals(-1f, bottom.dy, 1e-4f) // incoming clip arrives from below
        // Steady state is untouched.
        assertEquals(LaneState(), t.laneState(0, 1_000_000))
        // Second join: dip to black, clip 2 (lane 0) enters.
        val mid2 = t.startsUs[2] + 500_000
        assertEquals(0f, t.laneState(0, mid2).alpha, 1e-4f)
        assertEquals(0f, t.laneState(1, mid2).alpha, 1e-4f)
        assertEquals(0f, t.laneState(0, -1).alpha, 0f)
    }

    @Test fun flashAlphaTracksTheActiveJoin() {
        val t = TransitionTimeline(listOf(4000, 4000), listOf(0, 1000), null, listOf("dissolve", "filmBurn"), listOf("left", "left"))
        assertTrue(t.hasFlashes)
        assertEquals(0f, t.flashAlpha(TransitionFx.FLASH_BURN, 100_000), 0f)
        assertEquals(.9f, t.flashAlpha(TransitionFx.FLASH_BURN, t.startsUs[1] + 500_000), 1e-4f)
        assertEquals(0f, t.flashAlpha(TransitionFx.FLASH_BURN, t.startsUs[1] + 1_200_000), 0f)
        assertFalse(TransitionTimeline(listOf(4000, 4000), listOf(0, 1000)).hasFlashes)
    }

    @Test fun clipPayloadsSelectKindsAndRejectUnknownOnes() {
        fun clip(extra: Map<String, Any?>) = mapOf("sourceInMs" to 0, "sourceOutMs" to 4000, "speed" to 1.0, "transitionInMs" to 500) + extra
        val ok = TransitionTimeline.fromClips(listOf(clip(mapOf("transitionInMs" to 0)), clip(mapOf("transitionKind" to "swipe", "transitionDir" to "right"))))
        assertEquals(listOf("dissolve", "swipe"), ok.kinds)
        assertEquals("right", ok.directions[1])
        assertThrows(IllegalArgumentException::class.java) {
            TransitionTimeline.fromClips(listOf(clip(mapOf("transitionInMs" to 0)), clip(mapOf("transitionKind" to "bogus"))))
        }
    }

    @Test fun anchorsReproduceAnyOffsetWithinMedia3Limits() {
        for (scale in listOf(1f, 1.4f, 1.6f)) for (i in -20..20) {
            val d = i / 10f
            val (bg, oa) = TransitionFx.anchors(d, scale)
            assertTrue("bg $bg", bg in -1f..1f); assertTrue("oa $oa", oa in -1f..1f)
            assertEquals("d=$d scale=$scale", d, bg - oa * scale, 1e-4f)
        }
        // Beyond a frame away is clamped, not rejected.
        val (bg, oa) = TransitionFx.anchors(5f)
        assertEquals(2f, bg - oa, 1e-4f)
        assertThrows(IllegalArgumentException::class.java) { TransitionFx.anchors(Float.NaN) }
        assertThrows(IllegalArgumentException::class.java) { TransitionFx.anchors(1f, .5f) }
    }

    @Test fun everyLaneStateIsWithinWhatTheCompositorCanDraw() {
        for (kind in TransitionFx.KINDS) for (dir in TransitionFx.DIRECTIONS) for (top in listOf(true, false)) for (inc in listOf(true, false)) for (i in 0..40) {
            val s = TransitionFx.state(kind, dir, inc, top, i / 40f)
            assertTrue(s.alpha in 0f..1f); assertTrue(s.scale > 0f)
            TransitionFx.anchors(s.dx, s.scale.coerceAtLeast(1f)); TransitionFx.anchors(s.dy, s.scale.coerceAtLeast(1f))
        }
    }

    @Test fun smoothDissolveIsSlowerThanLinearAtTheEdges() {
        assertTrue(st("smoothDissolve", true, true, .2f).alpha < st("dissolve", true, true, .2f).alpha)
        assertEquals(.5f, st("smoothDissolve", true, true, .5f).alpha, 1e-5f)
    }

    @Test fun colourDipsAreFullyHiddenAtTheMiddleAndFlashFullColour() {
        for (kind in listOf("fadeWhite", "dipColor")) {
            assertEquals(0f, st(kind, false, true, .5f).alpha, 1e-6f)
            assertEquals(0f, st(kind, true, true, .5f).alpha, 1e-6f)
            assertEquals(1f, TransitionFx.flash(kind, TransitionFx.FLASH_COLOR, .5f), 1e-6f)
            assertEquals(0f, TransitionFx.flash(kind, TransitionFx.FLASH_COLOR, 0f), 1e-6f)
            assertEquals(0f, TransitionFx.flash(kind, TransitionFx.FLASH_COLOR, 1f), 1e-6f)
        }
    }

    @Test fun exposureFlashCutsUnderTheFlashPeak() {
        assertEquals(1f, st("flash", false, true, .49f).alpha, 1e-6f)
        assertEquals(0f, st("flash", false, true, .51f).alpha, 1e-6f)
        assertTrue(TransitionFx.flash("flash", TransitionFx.FLASH_COLOR, .5f) > .9f)
        assertEquals(0f, TransitionFx.flash("flash", TransitionFx.FLASH_COLOR, 0f), 1e-6f)
        assertTrue(TransitionFx.flash("flash", TransitionFx.FLASH_COLOR, .5f, .3f) < .35f)
    }

    @Test fun spinRotatesAndEndsUpright() {
        assertEquals(0f, st("spin", true, true, 1f).rotation, 1e-4f)
        assertEquals(0f, st("spin", false, true, 0f).rotation, 1e-4f)
        assertEquals(90f, st("spin", false, true, 1f).rotation, 1e-3f)
        assertEquals(-90f, st("spin", true, true, 0f).rotation, 1e-3f)
        assertEquals(0f, TransitionFx.state("spin", "left", false, true, 1f, 0f).rotation, 1e-6f)
    }

    @Test fun zoomOutShrinksAndShakeIsCalmAtTheEnds() {
        assertTrue(st("zoomOut", false, true, .9f).scale < 1f)
        assertEquals(1f, st("zoomOut", true, true, 1f).scale, 1e-5f)
        val s0 = st("shake", true, true, 0f); val s1 = st("shake", true, true, 1f)
        assertEquals(0f, s0.dx, 1e-5f); assertEquals(0f, s1.dx, 1e-5f)
        assertTrue(Math.abs(st("shake", true, true, .3f).dx) > 0f)
    }

    @Test fun intensityScalesTheMotionAndZeroIsNeutral() {
        val full = TransitionFx.state("zoom", "left", false, true, .5f, 1f).scale
        val half = TransitionFx.state("zoom", "left", false, true, .5f, .5f).scale
        assertTrue(full > half && half > 1f)
        assertEquals(1f, TransitionFx.state("zoom", "left", false, true, .5f, 0f).scale, 1e-6f)
        assertThrows(IllegalArgumentException::class.java) { TransitionFx.state("zoom", "left", false, true, .5f, 2f) }
    }

    @Test fun easingsKeepEndpointsAndReshapeTheMiddle() {
        for (e in TransitionFx.EASINGS) {
            assertEquals(e, 0f, TransitionFx.ease(e, 0f), 1e-6f); assertEquals(e, 1f, TransitionFx.ease(e, 1f), 1e-6f)
        }
        assertTrue(TransitionFx.ease("easeIn", .5f) < .5f)
        assertTrue(TransitionFx.ease("easeOut", .5f) > .5f)
        assertThrows(IllegalArgumentException::class.java) { TransitionFx.ease("bogus", .5f) }
    }

    @Test fun timelineCarriesEasingAndColour() {
        val t = TransitionTimeline(listOf(2000L, 2000L), listOf(0L, 1000L), null, listOf("dissolve", "dipColor"),
            listOf("left", "left"), listOf(1f, 1f), listOf("auto", "easeIn"), listOf(0, 0xFF112233.toInt()))
        assertTrue(t.hasFlashes)
        val mid = t.startsUs[1] + 500_000
        assertEquals(0xFF112233.toInt(), t.flashColor(mid))
        // easeIn: progress .5 becomes .125, so the dip is only a quarter of the way in.
        assertEquals(.25f, t.flashAlpha(TransitionFx.FLASH_COLOR, mid), 0.01f)
        // easeIn makes the early part of the join slower than linear.
        assertThrows(IllegalArgumentException::class.java) {
            TransitionTimeline(listOf(1000L), listOf(0L), null, null, null, null, listOf("nope"), null)
        }
    }
}
