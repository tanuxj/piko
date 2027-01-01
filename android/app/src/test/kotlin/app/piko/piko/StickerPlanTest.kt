package app.piko.piko

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class StickerPlanTest {
    private fun sticker(id: String, start: Long, end: Long, glyph: String = "🔥", extra: Map<String, Any?> = emptyMap()): Map<String, Any?> =
        mapOf("id" to id, "glyph" to glyph, "startMs" to start, "endMs" to end, "x" to 0.0, "y" to 0.0, "size" to 120.0, "anim" to "pop") + extra

    private val tenSeconds = 10_000_000L

    @Test fun nothingMeansNoRows() {
        assertTrue(StickerPlan.read(null, tenSeconds).isEmpty())
        assertTrue(StickerPlan.read(emptyList<Any>(), tenSeconds).isEmpty())
    }

    @Test fun separateStickersShareARow() {
        val rows = StickerPlan.read(listOf(sticker("a", 0, 1000), sticker("b", 2000, 3000)), tenSeconds)
        assertEquals(1, rows.size)
        assertEquals(listOf("🔥", "🔥"), rows[0].map { it.text })
        assertEquals(0L, rows[0][0].window.startUs)
        assertEquals(2_000_000L, rows[0][1].window.startUs)
    }

    @Test fun overlappingStickersGetTheirOwnRows() {
        val rows = StickerPlan.read(listOf(sticker("a", 0, 4000), sticker("b", 1000, 3000), sticker("c", 2000, 5000), sticker("d", 4000, 6000)), tenSeconds)
        assertEquals(3, rows.size)
        // Every row must be accepted by the text layer's timing rule: sorted, no overlaps.
        for (row in rows) TitleTiming(row.map { it.window })
        assertEquals(4, rows.sumOf { it.size })
    }

    @Test fun aStickerPastTheEndOfTheVideoIsNotDrawn() {
        val rows = StickerPlan.read(listOf(sticker("a", 0, 1000), sticker("b", 12_000, 13_000)), tenSeconds)
        assertEquals(1, rows.sumOf { it.size })
    }

    @Test fun aStickerRunningPastTheEndIsCut() {
        val spec = StickerPlan.read(listOf(sticker("a", 9000, 12_000)), tenSeconds).single().single()
        assertEquals(10_000_000L, spec.window.endUs)
    }

    @Test fun rotationSizeAndColourCarryThrough() {
        val spec = StickerPlan.read(listOf(sticker("a", 0, 1000, "★", mapOf("rotation" to 30, "size" to 200.0, "color" to 0xFFFF0000L))), tenSeconds).single().single()
        assertEquals(30f, spec.rotation, 0f)
        assertTrue(spec.centered)
        assertEquals(200f, spec.size, 0f)
        assertEquals(0xFFFF0000L, spec.look.colorArgb)
    }

    @Test fun aLabelIsBoldAndOutlined() {
        val spec = StickerPlan.read(listOf(sticker("a", 0, 1000, "WOW!", mapOf("label" to true))), tenSeconds).single().single()
        assertTrue(spec.bold)
        assertTrue(spec.look.strokeWidth > 0f)
        val emoji = StickerPlan.read(listOf(sticker("b", 0, 1000)), tenSeconds).single().single()
        assertFalse(emoji.bold)
    }

    @Test fun animationsMapToTitleAnimations() {
        fun inOf(anim: String) = StickerPlan.read(listOf(sticker("a", 0, 1000, extra = mapOf("anim" to anim))), tenSeconds).single().single().look
        assertEquals("scale", inOf("pop").animIn)
        assertEquals("bounce", inOf("bounce").animIn)
        assertEquals("none", inOf("none").animIn)
        assertEquals("none", inOf("none").animOut)
        assertEquals("fade", inOf("fade").animOut)
    }

    @Test fun badInputIsRejected() {
        assertThrows(IllegalArgumentException::class.java) { StickerPlan.read("no", tenSeconds) }
        assertThrows(IllegalArgumentException::class.java) { StickerPlan.read(listOf(sticker("a", 0, 100)), tenSeconds) }
        assertThrows(IllegalArgumentException::class.java) { StickerPlan.read(listOf(sticker("a", 0, 1000, " ")), tenSeconds) }
        assertThrows(IllegalArgumentException::class.java) { StickerPlan.read(listOf(sticker("a", 0, 1000), sticker("a", 2000, 3000)), tenSeconds) }
        assertThrows(IllegalArgumentException::class.java) { StickerPlan.read(listOf(sticker("a", 0, 1000, extra = mapOf("anim" to "explode"))), tenSeconds) }
        assertThrows(IllegalArgumentException::class.java) { StickerPlan.read(List(31) { sticker("s$it", 0, 1000) }, tenSeconds) }
    }

    @Test fun stickerKeysCountFromTheStickersStart() {
        val keys = mapOf("x" to listOf(mapOf("ms" to 0, "v" to -.5), mapOf("ms" to 1000, "v" to .5)))
        val spec = StickerPlan.read(listOf(sticker("a", 2000, 5000, extra = mapOf("keys" to keys))), tenSeconds).single().single()
        assertFalse(spec.keys.isEmpty)
        val clock = spec.keyMs!!
        assertEquals(0.0, clock(2_000_000), 1e-9)
        assertEquals(500.0, clock(2_500_000), 1e-9)
        assertEquals(0f, spec.keys.at("x", clock(2_500_000), 0f), 1e-6f)
    }

    @Test fun aStickerWithoutKeysHasNoClock() {
        val spec = StickerPlan.read(listOf(sticker("a", 0, 1000)), tenSeconds).single().single()
        assertTrue(spec.keys.isEmpty)
        assertEquals(null, spec.keyMs)
    }

    @Test fun stickerKeysForOtherPropertiesAreRefused() {
        val keys = mapOf("fx0.a" to listOf(mapOf("ms" to 0, "v" to .5)))
        assertThrows(IllegalArgumentException::class.java) {
            StickerPlan.read(listOf(sticker("a", 0, 1000, extra = mapOf("keys" to keys))), tenSeconds)
        }
    }
}
