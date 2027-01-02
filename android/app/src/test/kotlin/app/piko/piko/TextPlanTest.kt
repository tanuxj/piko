package app.piko.piko

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class TextPlanTest {
    private fun title(durationMs: Long, text: String = "Hello", extra: Map<String, Any?> = emptyMap()): Map<String, Any?> =
        mapOf("text" to text, "sourceInMs" to 0, "sourceOutMs" to durationMs, "size" to 54.0, "x" to 0.0, "y" to 0.7,
            "color" to "white", "bold" to true, "background" to true, "look" to emptyMap<String, Any?>()) + extra

    private fun item(id: String, start: Long, durationMs: Long, text: String = "Hello", extra: Map<String, Any?> = emptyMap()): Map<String, Any?> =
        mapOf("id" to id, "start" to start, "title" to title(durationMs, text, extra))

    private val tenSeconds = 10_000_000L

    @Test fun nothingMeansNoRows() {
        assertTrue(TextPlan.read(null, tenSeconds).isEmpty())
        assertTrue(TextPlan.read(emptyList<Any>(), tenSeconds).isEmpty())
    }

    @Test fun itemsTakeTheirWindowFromTheirStart() {
        val rows = TextPlan.read(listOf(item("a", 0, 1000, "One"), item("b", 2500, 1500, "Two")), tenSeconds)
        assertEquals(1, rows.size)
        assertEquals(listOf("One", "Two"), rows[0].map { it.text })
        assertEquals(TitleWindow(2_500_000L, 4_000_000L), rows[0][1].window)
    }

    @Test fun overlappingItemsGetTheirOwnRows() {
        val rows = TextPlan.read(listOf(item("a", 0, 4000), item("b", 1000, 2000), item("c", 2000, 3000), item("d", 4000, 2000)), tenSeconds)
        assertEquals(3, rows.size)
        for (row in rows) TitleTiming(row.map { it.window })
        assertEquals(4, rows.sumOf { it.size })
        // Dealt like the timeline's lanes: a, then d once a has ended; b; c.
        assertEquals(listOf(0L, 4_000_000L), rows[0].map { it.window.startUs })
    }

    @Test fun sameStartIsDealtById() {
        val rows = TextPlan.read(listOf(item("z", 0, 1000, "Z"), item("a", 0, 1000, "A")), tenSeconds)
        assertEquals(listOf("A", "Z"), rows.map { it.single().text })
    }

    @Test fun pastTheEndIsNotDrawnAndRunningPastIsCut() {
        val rows = TextPlan.read(listOf(item("a", 9000, 3000), item("b", 12_000, 1000)), tenSeconds)
        assertEquals(10_000_000L, rows.single().single().window.endUs)
    }

    @Test fun keysAreTimedFromTheItemsStart() {
        val keys = mapOf("x" to listOf(mapOf("ms" to 0, "v" to -0.5), mapOf("ms" to 1000, "v" to 0.5)))
        val spec = TextPlan.read(listOf(item("a", 3000, 2000, extra = mapOf("keys" to keys))), tenSeconds).single().single()
        assertFalse(spec.keys.isEmpty)
        assertEquals(0.0, spec.keyMs!!(3_000_000L), 1e-9)
        assertEquals(500.0, spec.keyMs!!(3_500_000L), 1e-9)
    }

    @Test fun styleAndLettersCarryThrough() {
        val runs = listOf(mapOf("s" to 0, "e" to 2, "c" to 0xFFFF0000L))
        val spec = TextPlan.read(listOf(item("a", 0, 1000, "Hi there", mapOf("size" to 80.0, "x" to 0.25, "runs" to runs,
            "look" to mapOf("animIn" to "fade")))), tenSeconds).single().single()
        assertEquals(80f, spec.size, 0f)
        assertEquals(0.25f, spec.x, 0f)
        assertEquals("fade", spec.look.animIn)
        assertEquals(1, spec.runs.size)
    }

    @Test fun badItemsAreRefused() {
        assertThrows(IllegalArgumentException::class.java) { TextPlan.read(listOf(item("a", 0, 1000), item("a", 2000, 1000)), tenSeconds) }
        assertThrows(IllegalArgumentException::class.java) { TextPlan.read(listOf(item("a", -1, 1000)), tenSeconds) }
        assertThrows(IllegalArgumentException::class.java) { TextPlan.read(listOf(item("a", 0, 100)), tenSeconds) }
        assertThrows(IllegalArgumentException::class.java) {
            TextPlan.read(listOf(mapOf("id" to "a", "start" to 0, "title" to title(1000) + ("sourceInMs" to 200))), tenSeconds)
        }
        assertThrows(IllegalArgumentException::class.java) { TextPlan.read((0..50).map { item("t$it", it * 100L, 1000) }, tenSeconds) }
    }
}
