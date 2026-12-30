package app.piko.piko

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class OverlayPlanTest {
    private fun layer(id: String, track: Int, startMs: Long, lengthMs: Long) = mapOf(
        "id" to id, "track" to track, "path" to "/x/$id.mp4", "sourceInMs" to 0, "sourceOutMs" to lengthMs,
        "sourceDurationMs" to lengthMs, "startMs" to startMs, "sourceWidth" to 640, "sourceHeight" to 360,
        "x" to 0.1, "y" to 0.1, "width" to 0.3, "opacity" to 1.0, "volume" to 0.0)

    private fun read(vararg layers: Map<String, Any?>) =
        OverlayPlan.readAll(layers.toList(), 1920, 1080, 20_000_000L)

    @Test fun noLayersMeansNoRows() {
        assertTrue(OverlayPlan.readAll(null, 1920, 1080, 1000).isEmpty())
        assertTrue(OverlayPlan.rows(emptyList()).isEmpty())
    }

    @Test fun higherTracksComeFirstSoTheyAreDrawnOnTop() {
        val rows = OverlayPlan.rows(read(layer("low", 0, 0, 3000), layer("high", 2, 0, 3000), layer("mid", 1, 0, 3000)))
        assertEquals(listOf("high", "mid", "low"), rows.map { it.single().id })
    }

    @Test fun clipsOnOneTrackShareASequenceInTimeOrder() {
        val rows = OverlayPlan.rows(read(layer("b", 0, 5000, 2000), layer("a", 0, 0, 2000)))
        assertEquals(1, rows.size)
        assertEquals(listOf("a", "b"), rows[0].map { it.id })
    }

    @Test fun anOverlapOnOneTrackMovesToAnExtraSequenceInsteadOfFailing() {
        val rows = OverlayPlan.rows(read(layer("a", 0, 0, 4000), layer("b", 0, 2000, 4000), layer("c", 0, 4000, 1000)))
        assertEquals(2, rows.size)
        assertEquals(listOf("a", "c"), rows[0].map { it.id })
        assertEquals(listOf("b"), rows[1].map { it.id })
        rows.forEach { row -> row.zipWithNext().forEach { (x, y) -> assertTrue(x.endUs <= y.startUs) } }
    }

    @Test fun tracksOutsideTheLimitAndDuplicateIdsAreRejected() {
        assertThrows(IllegalArgumentException::class.java) { read(layer("a", OverlayPlan.MAX_TRACKS, 0, 1000)) }
        assertThrows(IllegalArgumentException::class.java) { read(layer("a", 0, 0, 1000), layer("a", 1, 0, 1000)) }
    }

    @Test fun aLayerStartingAfterTheEndHasNothingToShow() {
        val late = read(layer("late", 0, 30_000, 1000)).single()
        assertEquals(0L, late.visibleUs)
    }

    @Test fun idAndTrackDefaultForOlderPayloads() {
        val old = layer("x", 0, 0, 1000) - "id" - "track"
        val spec = read(old).single()
        assertEquals("overlay", spec.id)
        assertEquals(0, spec.track)
    }
}
