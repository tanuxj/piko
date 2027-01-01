package app.piko.piko

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class GradeMixTest {
    @Test fun theTableTextureHoldsEachCubeCellWhereTheShaderLooks() {
        val n = 5
        // A made-up cube where every cell names itself.
        val cube = Array(n) { r -> Array(n) { g -> IntArray(n) { b -> (0xFF shl 24) or (r * 50 shl 16) or (g * 50 shl 8) or (b * 50) } } }
        val bytes = GradeMix.texture(cube)
        assertEquals(n * n * n * 4, bytes.size)
        for (r in 0 until n) for (g in 0 until n) for (b in 0 until n) {
            // Pixel (x = r + b·n, y = g) in a texture n² wide.
            val at = (g * n * n + b * n + r) * 4
            assertEquals(r * 50, bytes[at].toInt() and 0xFF)
            assertEquals(g * 50, bytes[at + 1].toInt() and 0xFF)
            assertEquals(b * 50, bytes[at + 2].toInt() and 0xFF)
            assertEquals(255, bytes[at + 3].toInt() and 0xFF)
        }
    }

    @Test fun theAmountFollowsKeysAndStaysInRange() {
        val anim = PropTracks.fromMap(mapOf(GradeMix.PROP to listOf(
            mapOf("ms" to 0, "v" to 0.0), mapOf("ms" to 1000, "v" to 1.0))))
        assertEquals(0f, GradeMix.amount(anim, 0.0), 0f)
        assertEquals(.5f, GradeMix.amount(anim, 500.0), 1e-6f)
        assertEquals(1f, GradeMix.amount(anim, 2000.0), 0f)
        assertEquals("unkeyed means the whole grade", 1f, GradeMix.amount(PropTracks.NONE, 300.0), 0f)
        val bouncy = PropTracks.fromMap(mapOf(GradeMix.PROP to listOf(
            mapOf("ms" to 0, "v" to 0.0, "i" to "overshoot"), mapOf("ms" to 1000, "v" to 1.0))))
        for (ms in 0..1000 step 25) assertTrue(GradeMix.amount(bouncy, ms.toDouble()) in 0f..1f)
    }

    @Test fun amountsOutsideZeroToOneAreRefused() {
        assertThrows(IllegalArgumentException::class.java) {
            PropTracks.fromMap(mapOf(GradeMix.PROP to listOf(mapOf("ms" to 0, "v" to 1.5))))
        }
    }

    @Test fun onlyAKeyedGradeUsesTheBlendPass() {
        val grade = ClipGrade(shadows = .3f)
        val keyed = PropTracks.fromMap(mapOf(GradeMix.PROP to listOf(mapOf("ms" to 0, "v" to .5))))
        val clock = ClipClock(0, 0, ClipSpeed.NORMAL)
        assertTrue(PikoFx.grade(grade, keyed, clock).single() is GradeMixFx)
        assertTrue("no grade, nothing to blend", PikoFx.grade(ClipGrade(), keyed, clock).isEmpty())
    }
}
