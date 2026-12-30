package app.piko.piko

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class CompositingTest {
    @Test fun maskParsesAndKeepsDefaults() {
        assertNull(ClipMask.fromMap(null))
        val m = ClipMask.fromMap(mapOf("shape" to "ellipse", "x" to .3, "w" to 1.2, "invert" to true))!!
        assertEquals("ellipse", m.shape); assertEquals(.3f, m.x, 1e-6f); assertEquals(1.2f, m.w, 1e-6f)
        assertEquals(.6f, m.h, 1e-6f); assertTrue(m.invert); assertEquals(1f, m.strength, 1e-6f)
    }

    @Test fun badMasksAreRejected() {
        for (bad in listOf(mapOf("shape" to "star"), mapOf("x" to 2), mapOf("w" to 0), mapOf("feather" to -1),
            mapOf("rot" to 400), mapOf("strength" to 3), mapOf("x" to "left"))) {
            assertThrows(IllegalArgumentException::class.java) { ClipMask.fromMap(bad) }
        }
        assertThrows(IllegalArgumentException::class.java) { ClipMask.fromMap("rect") }
    }

    @Test fun chromaKeyReadsAnArgbColour() {
        val k = ChromaKey.fromMap(mapOf("color" to 0xFF00FF00L, "sim" to .5, "spill" to 1))!!
        assertEquals(0f, k.r, 1e-6f); assertEquals(1f, k.g, 1e-6f); assertEquals(0f, k.b, 1e-6f)
        assertEquals(.5f, k.similarity, 1e-6f); assertEquals(.25f, k.smoothness, 1e-6f)
        for (bad in listOf(mapOf("sim" to .5), mapOf("color" to 1, "sim" to 2), mapOf("color" to "green"))) {
            assertThrows(IllegalArgumentException::class.java) { ChromaKey.fromMap(bad) }
        }
    }

    @Test fun shapesAreAnimatable() {
        for (p in listOf("mask.x", "mask.y", "mask.w", "mask.h", "mask.rot", "mask.feather")) assertTrue(p, AnimProps.isAllowed(p))
        assertFalse(AnimProps.isAllowed("mask.bogus"))
        val tracks = PropTracks.fromMap(mapOf("mask.x" to listOf(mapOf("ms" to 0, "v" to 0.2), mapOf("ms" to 1000, "v" to 0.8))))
        assertEquals(.5f, tracks.at("mask.x", 500.0, .5f), .02f)
    }

    @Test fun effectsAreOnlyAddedWhenAsked() {
        val clock = ClipClock(0, 0, ClipSpeed.NORMAL)
        assertTrue(Compositing.effects(null, null, PropTracks.NONE, clock).isEmpty())
        assertEquals(1, Compositing.effects(ClipMask(), null, PropTracks.NONE, clock).size)
        assertEquals(2, Compositing.effects(ClipMask(), ChromaKey(-0xFF00FF), PropTracks.NONE, clock).size)
    }

    @Test fun shadersAvoidReservedWordsAndReadEveryUniform() {
        for (body in listOf(ShaderLib.MASK, ShaderLib.CHROMA_KEY)) {
            val src = ShaderLib.paramFragment(body)
            assertTrue(src.contains("vec4 fx(vec2 uv, vec4 c)"))
            assertTrue(src.contains("uA.x + uB.x + uTime + uRes.x + uRes.y"))
            for (reserved in listOf(" half ", " half=", " fixed ", " long ", " short ", " double ")) assertFalse(reserved, src.contains(reserved))
        }
    }
}

class QualifierTest {
    @Test fun parsesAndIsNeutralByDefault() {
        assertNull(ClipQualifier.fromMap(null))
        val q = ClipQualifier.fromMap(mapOf("hue" to 200, "width" to 40, "shift" to 60, "sat" to 1.5))!!
        assertEquals(200f, q.hue, 1e-6f); assertEquals(60f, q.hueShift, 1e-6f); assertEquals(1.5f, q.satGain, 1e-6f)
        assertTrue(ClipQualifier().isNeutral)
        assertFalse(q.isNeutral)
    }

    @Test fun neutralSelectionAddsNoPass() {
        assertTrue(Compositing.qualifier(null).isEmpty())
        assertTrue(Compositing.qualifier(ClipQualifier(hue = 10f)).isEmpty())
        assertEquals(1, Compositing.qualifier(ClipQualifier(hueShift = 30f)).size)
    }

    @Test fun badValuesAreRejected() {
        for (bad in listOf(mapOf("hue" to 400), mapOf("width" to 1), mapOf("sat" to 5), mapOf("lum" to 2),
            mapOf("shift" to 300), mapOf("soft" to -1), mapOf("floor" to 2), mapOf("hue" to "red"))) {
            assertThrows(IllegalArgumentException::class.java) { ClipQualifier.fromMap(bad) }
        }
    }

    @Test fun shaderReadsEveryUniformAndAvoidsReservedWords() {
        val src = ShaderLib.paramFragment(ShaderLib.QUALIFIER)
        assertTrue(src.contains("uA.x + uB.x + uTime + uRes.x + uRes.y"))
        for (reserved in listOf(" half ", " fixed ", " long ", " short ", " double ")) assertFalse(reserved, src.contains(reserved))
    }
}
