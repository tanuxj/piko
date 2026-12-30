package app.piko.piko

import org.junit.Assert.*
import org.junit.Test

class ClipGradeTest {
    private val grid = listOf(0f, .1f, .25f, .5f, .75f, .9f, 1f)

    @Test fun neutralGradeIsIdentity() {
        val g = ClipGrade()
        assertTrue(g.isEmpty)
        for (r in grid) for (gg in grid) for (b in grid) assertArrayEquals(floatArrayOf(r, gg, b), g.apply(r, gg, b), 1e-5f)
    }

    @Test fun gainScalesAndLiftRaisesBlacks() {
        val gain = ClipGrade(gain = listOf(.5f, 0f, 0f, 0f)).apply(.4f, .4f, .4f)
        assertEquals(.6f, gain[0], 1e-5f); assertEquals(.4f, gain[1], 1e-5f)
        val lift = ClipGrade(lift = listOf(0f, 0f, 1f, 0f)).apply(0f, 0f, 0f)
        assertEquals(.5f, lift[2], 1e-5f); assertEquals(0f, lift[0], 1e-6f)
        assertEquals(1f, ClipGrade(lift = listOf(0f, 0f, 1f, 0f)).apply(1f, 1f, 1f)[2], 1e-5f)
    }

    @Test fun gammaMovesMidtonesNotEndpoints() {
        val g = ClipGrade(gamma = listOf(0f, 0f, 0f, .5f))
        assertTrue(g.apply(.5f, .5f, .5f)[0] > .5f)
        assertEquals(0f, g.apply(0f, 0f, 0f)[0], 1e-6f); assertEquals(1f, g.apply(1f, 1f, 1f)[0], 1e-5f)
    }

    @Test fun shadowsLiftDarksMoreThanLights() {
        val g = ClipGrade(shadows = 1f)
        assertTrue(g.apply(.1f, .1f, .1f)[0] - .1f > g.apply(.9f, .9f, .9f)[0] - .9f)
    }

    @Test fun vibranceProtectsSaturatedColours() {
        val g = ClipGrade(vibrance = 1f)
        val dull = g.apply(.5f, .45f, .4f); val strong = g.apply(1f, 0f, 0f)
        assertTrue(dull[0] - dull[2] > .1f + 1e-3f)
        assertArrayEquals(floatArrayOf(1f, 0f, 0f), strong.map { it.coerceIn(0f, 1f) }.toFloatArray(), 0.2f)
    }

    @Test fun curveIsMonotoneAndHitsItsPoints() {
        val pts = listOf(0f to 0f, .25f to .1f, .75f to .9f, 1f to 1f)
        val t = CurveTable.bake(pts)
        assertEquals(.1f, CurveTable.lookup(t, .25f), 1e-2f)
        for (i in 1..255) assertTrue(t[i] >= t[i - 1] - 1e-6f)
        val g = ClipGrade(master = pts)
        assertTrue(g.apply(.25f, .25f, .25f)[0] < .25f)
    }

    @Test fun singleChannelCurveOnlyChangesThatChannel() {
        val g = ClipGrade(red = listOf(0f to .2f, 1f to 1f)).apply(0f, 0f, 0f)
        assertEquals(.2f, g[0], 1e-3f); assertEquals(0f, g[1], 1e-6f)
    }

    @Test fun cubeParsesAndSamples() {
        val sb = StringBuilder("TITLE \"t\"\n# c\nLUT_3D_SIZE 2\n")
        for (b in 0..1) for (g in 0..1) for (r in 0..1) sb.append("${1 - r} ${1 - g} ${1 - b}\n") // invert
        val lut = CubeLut.parse(sb.toString())
        assertArrayEquals(floatArrayOf(1f, 1f, 1f), lut.sample(0f, 0f, 0f), 1e-5f)
        assertArrayEquals(floatArrayOf(.5f, .5f, .5f), lut.sample(.5f, .5f, .5f), 1e-5f)
        assertArrayEquals(floatArrayOf(.75f, .25f, .5f), lut.sample(.25f, .75f, .5f), 1e-5f)
    }

    @Test fun badCubeFilesAreRejected() {
        assertThrows(IllegalArgumentException::class.java) { CubeLut.parse("LUT_3D_SIZE 2\n0 0 0\n") }
        assertThrows(IllegalArgumentException::class.java) { CubeLut.parse("LUT_1D_SIZE 4\n") }
        assertThrows(IllegalArgumentException::class.java) { CubeLut.parse("nonsense") }
    }

    @Test fun invalidGradesAreRejected() {
        assertThrows(IllegalArgumentException::class.java) { ClipGrade(tint = 2f) }
        assertThrows(IllegalArgumentException::class.java) { ClipGrade(gain = listOf(0f, 0f)) }
        assertThrows(IllegalArgumentException::class.java) { ClipGrade(red = listOf(0f to 0f, 0f to 1f)).apply(.5f, .5f, .5f) }
    }

    @Test fun cubeBakeMatchesPerPixelGrade() {
        val g = ClipGrade(gain = listOf(0f, 0f, .3f, 0f), tint = .4f)
        val cube = g.cube(9)
        for ((i, j, k) in listOf(Triple(0, 0, 0), Triple(8, 8, 8), Triple(4, 2, 6))) {
            val o = g.apply(i / 8f, j / 8f, k / 8f); val v = cube[i][j][k]
            assertEquals(o[0] * 255f, ((v shr 16) and 255).toFloat(), 1f)
            assertEquals(o[2] * 255f, (v and 255).toFloat(), 1f)
        }
    }
}
