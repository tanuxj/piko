package app.piko.piko

import org.junit.Assert.*
import org.junit.Test

class AdjustmentsTest {
    private fun layer(start: Long = 1000, end: Long = 5000, fade: Int = 500, exposure: Float = 0.5f) =
        AdjustmentLayer(start, end, fade, exposure, 0f, 0f, 0f, 0f)

    @Test fun gateIsZeroOutsideAndOneInTheMiddle() {
        val l = layer()
        assertEquals(0f, l.gate(999), 0f)
        assertEquals(0f, l.gate(5000), 0f)
        assertEquals(1f, l.gate(3000), 1e-6f)
        assertEquals(0f, l.gate(1000), 1e-6f)
    }

    @Test fun gateRampsSmoothlyAtBothEnds() {
        val l = layer()
        assertEquals(.5f, l.gate(1250), 1e-6f)          // halfway up the smoothstep
        assertEquals(.5f, l.gate(4750), 1e-6f)
        var prev = -1f
        for (ms in 1000L..1500L step 25) { val g = l.gate(ms); assertTrue(g >= prev); prev = g }
    }

    @Test fun shortLayersNeverRampLongerThanHalfEach() {
        val l = layer(start = 0, end = 400, fade = 5000)
        assertEquals(1f, l.gate(200), 1e-6f)
        assertTrue(l.gate(100) in 0.01f..0.99f)
    }

    @Test fun zeroFadeIsAHardEdge() {
        val l = layer(fade = 0)
        assertEquals(1f, l.gate(1000), 0f)
        assertEquals(0f, l.gate(5000), 0f)
    }

    @Test fun parsingValidates() {
        val ok = AdjustmentLayer.listFromMap(listOf(mapOf("startMs" to 0, "endMs" to 2000, "fadeMs" to 300, "exposure" to .4, "vignette" to .5)))
        assertEquals(1, ok.size)
        assertFalse(ok[0].isNeutral)
        assertTrue(AdjustmentLayer.listFromMap(null).isEmpty())
        assertThrows(IllegalArgumentException::class.java) { AdjustmentLayer.listFromMap(listOf(mapOf("startMs" to 500, "endMs" to 100))) }
        assertThrows(IllegalArgumentException::class.java) { AdjustmentLayer.listFromMap(listOf(mapOf("startMs" to 0, "endMs" to 100, "exposure" to 9))) }
        assertThrows(IllegalArgumentException::class.java) { AdjustmentLayer.listFromMap(listOf(mapOf("startMs" to 0, "endMs" to 100, "fadeMs" to 99999))) }
        assertThrows(IllegalArgumentException::class.java) { AdjustmentLayer.listFromMap("nope") }
        assertThrows(IllegalArgumentException::class.java) { AdjustmentLayer.listFromMap(List(21) { mapOf("startMs" to 0, "endMs" to 100) }) }
    }

    @Test fun neutralLayersProduceNoGpuWork() {
        val neutral = AdjustmentLayer(0, 1000, 0, 0f, 0f, 0f, 0f, 0f)
        assertTrue(Adjustments.effects(listOf(neutral)).isEmpty())
    }

    @Test fun keyframesAnimateTheLookFromTheLayerStart() {
        val keys = mapOf(
            "vignette" to listOf(mapOf("ms" to 0, "v" to 0), mapOf("ms" to 2000, "v" to .8)),
            "color.exposure" to listOf(mapOf("ms" to 1000, "v" to -1), mapOf("ms" to 3000, "v" to 1)))
        val l = AdjustmentLayer.listFromMap(listOf(mapOf("startMs" to 1000, "endMs" to 5000, "fadeMs" to 0, "keys" to keys))).single()
        assertFalse("keys alone make a layer visible", l.isNeutral)
        // Timeline 2000 ms = 1000 ms into the layer: vignette halfway (linear), exposure at its first key.
        val v = l.valuesAt(2000)
        assertEquals(.4f, v[4], 1e-6f)
        assertEquals(-1f, v[0], 1e-6f)
        assertEquals(1f, l.valuesAt(4500)[0], 1e-6f)
        // Not keyed: the static value.
        assertEquals(0f, v[1], 0f)
    }

    @Test fun onlyLookPropertiesMayBeKeyed() {
        val bad = mapOf("x" to listOf(mapOf("ms" to 0, "v" to .5)))
        assertThrows(IllegalArgumentException::class.java) {
            AdjustmentLayer.listFromMap(listOf(mapOf("startMs" to 0, "endMs" to 2000, "keys" to bad)))
        }
        val tooBright = mapOf("vignette" to listOf(mapOf("ms" to 0, "v" to 1.5)))
        assertThrows(IllegalArgumentException::class.java) {
            AdjustmentLayer.listFromMap(listOf(mapOf("startMs" to 0, "endMs" to 2000, "keys" to tooBright)))
        }
    }
}
