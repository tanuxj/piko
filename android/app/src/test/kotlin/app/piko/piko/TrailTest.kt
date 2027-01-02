package app.piko.piko

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.pow

class TrailTest {
    @Test
    fun amountZeroKeepsNothingAndOneKeepsMost() {
        assertEquals(0.0, Trail.keep(0f, 33_333), 0.0)
        assertEquals(0.95, Trail.keep(1f, 33_333), 1e-3)
        assertEquals(0.475, Trail.keep(.5f, 33_333), 1e-3)
        assertEquals(0.0, Trail.keep(1f, 0), 0.0)
    }

    @Test
    fun theFadeLastsTheSameTimeAtAnyFrameRate() {
        // One second of trail at 30 fps and at 60 fps leaves the same share.
        val at30 = Trail.keep(.8f, 33_333).pow(30)
        val at60 = Trail.keep(.8f, 16_667).pow(60)
        assertEquals(at30, at60, 1e-3)
        // A dropped frame fades as much as the two frames it stands for.
        assertEquals(Trail.keep(.8f, 33_333).pow(2), Trail.keep(.8f, 66_667), 1e-3)
    }

    @Test
    fun aSeekOrAGapStartsCleanAndARepeatDoesNotBuildUp() {
        assertEquals(Trail.Step.START, Trail.step(null, 0))
        assertEquals(Trail.Step.CONTINUE, Trail.step(1_000_000, 1_033_333))
        assertEquals(Trail.Step.CONTINUE, Trail.step(1_000_000, 1_000_000 + Trail.MAX_STEP_US))
        assertEquals(Trail.Step.START, Trail.step(1_000_000, 1_000_001 + Trail.MAX_STEP_US))
        assertEquals(Trail.Step.START, Trail.step(1_000_000, 999_000))
        assertEquals(Trail.Step.REPEAT, Trail.step(1_000_000, 1_000_000))
    }

    @Test
    fun theTrailShaderIsAnEffectAndIsNeutralAtZero() {
        val body = ShaderLib.DEFS.getValue("trail")
        assertTrue(body.contains("uniform sampler2D uPrev"))
        // uKeep is 0 when amount is 0, so both paths return the source pixel.
        assertTrue(body.contains("vec3 d = (p - c.rgb) * uKeep;") && body.contains("max(c.rgb, p * uKeep - 1.0 / 255.0)"))
        // And the trail always closes in on the picture by at least one 8-bit level a frame.
        assertTrue(body.contains("max(abs(d) - 1.0 / 255.0, 0.0)"))
        assertTrue(ShaderLib.fragment("trail").contains("vec4 fx(vec2 uv, vec4 c)"))
    }
}
