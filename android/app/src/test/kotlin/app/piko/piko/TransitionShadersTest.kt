package app.piko.piko

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

class TransitionShadersTest {
    private fun timeline(kind: String, overlap: Long = 1000L) = TransitionTimeline(
        listOf(3000L, 3000L, 3000L), listOf(0L, overlap, overlap),
        kinds = listOf("dissolve", kind, "dissolve"), directions = listOf("left", "up", "left"))

    @Test fun everyShaderKindIsAKnownTransition() {
        for (kind in TransitionShaders.CODES.keys) assertTrue(kind in TransitionFx.KINDS)
        assertEquals(TransitionShaders.CODES.size, TransitionShaders.CODES.values.toSet().size)
    }

    @Test fun maskedKindsKeepBothLanesOpaque() {
        for (kind in TransitionShaders.MASKED) for (incoming in listOf(true, false)) for (top in listOf(true, false)) {
            val s = TransitionFx.state(kind, "left", incoming, top, .4f)
            assertEquals(1f, s.alpha, 0f); assertEquals(1f, s.scale, 0f); assertEquals(0f, s.dx, 0f)
        }
    }

    @Test fun effectKindsFadeTheTopLaneLikeADissolve() {
        for (kind in listOf("blur", "rgbSplit", "ripple", "swirl", "lightLeak")) {
            assertEquals(.3f, TransitionFx.state(kind, "left", true, true, .3f).alpha, 1e-5f)
            assertEquals(.7f, TransitionFx.state(kind, "left", false, true, .3f).alpha, 1e-5f)
            assertEquals(1f, TransitionFx.state(kind, "left", true, false, .3f).alpha, 1e-5f)
        }
    }

    @Test fun paramsCarryTheCodeProgressRolesAndDirection() {
        val p = TransitionShaders.params("iris", "up", incoming = true, top = false, p = .25f, intensity = .5f)
        assertEquals(8, p.size)
        assertEquals(TransitionShaders.CODES.getValue("iris").toFloat(), p[0], 0f)
        assertEquals(.25f, p[1], 0f); assertEquals(1f, p[2], 0f); assertEquals(0f, p[3], 0f)
        assertEquals(0f, p[4], 0f); assertEquals(1f, p[5], 0f); assertEquals(.5f, p[6], 0f)
    }

    @Test fun paramsRejectBadInput() {
        for (call in listOf<() -> Unit>(
            { TransitionShaders.params("dissolve", "left", true, true, .5f, 1f) },
            { TransitionShaders.params("wipe", "sideways", true, true, .5f, 1f) },
            { TransitionShaders.params("wipe", "left", true, true, .5f, 2f) },
        )) try { call(); fail("expected a rejection") } catch (_: IllegalArgumentException) {}
    }

    @Test fun peakIsZeroAtTheEndsAndOneInTheMiddle() {
        assertEquals(0f, TransitionShaders.peak(0f), 0f)
        assertEquals(1f, TransitionShaders.peak(.5f), 1e-6f)
        assertEquals(0f, TransitionShaders.peak(1f), 0f)
    }

    @Test fun onlyClipsAroundAShaderJoinUseThePass() {
        val t = timeline("wipe")
        assertFalse(t.usesShader(0).not() && false)
        assertTrue(t.usesShader(0))   // clip 0 leaves into clip 1 (wipe)
        assertTrue(t.usesShader(1))   // clip 1 arrives by wipe
        assertFalse(t.usesShader(2))  // the join into clip 2 is a plain dissolve
        assertFalse(timeline("dissolve").usesShader(1))
    }

    @Test fun shaderParamsFollowTheJoinWindow() {
        val t = timeline("blur")
        val joinStart = t.startsUs[1]
        assertNull(t.shaderParams(1, joinStart - 10_000))
        val incoming = t.shaderParams(1, joinStart + 500_000)!!
        assertEquals(1f, incoming[2], 0f)          // clip 1 is arriving
        assertEquals(.5f, incoming[1], .01f)       // halfway through
        assertEquals(0f, incoming[3], 0f)          // clip 1 is the lower lane
        val outgoing = t.shaderParams(0, joinStart + 500_000)!!
        assertEquals(0f, outgoing[2], 0f)          // clip 0 is leaving
        assertEquals(1f, outgoing[3], 0f)          // clip 0 is the top lane
        assertNull(t.shaderParams(2, joinStart + 500_000))
        assertNull(t.shaderParams(1, t.startsUs[1] + 1_500_000)) // after the join
    }

    @Test fun theBodyReadsEveryUniformThatCarriesAParameter() {
        assertTrue(TransitionShaders.BODY.contains("vec4 fx(vec2 uv, vec4 c)"))
        for (u in listOf("uA", "uB", "uRes", "uTexSampler")) assertTrue(u, TransitionShaders.BODY.contains(u))
        assertNotNull(ShaderLib.paramFragment(TransitionShaders.BODY))
    }
}
