package app.piko.piko

import org.junit.Assert.*
import org.junit.Test

class ExportFrameLimiterTest {
    @Test fun aGlobalLimitSurvivesCutsGapsAndOverlapsWithoutResetting() {
        val limiter = ExportFrameLimiter(24)
        val kept = (0 until 150).map { it*1_000_000L/30 }.filter {
            if (limiter.shouldKeep(it)) { limiter.accepted(it); true } else false
        }
        assertEquals(120, kept.size)
        for (second in 0..4) assertEquals(24, kept.count { it in second*1_000_000L until (second+1)*1_000_000L })
        assertTrue(kept.last() > 4_900_000)
    }
    @Test fun backpressureDoesNotLoseTheUnacceptedFrameOrInventFrames() {
        val limiter = ExportFrameLimiter(60)
        assertTrue(limiter.shouldKeep(0));assertTrue(limiter.shouldKeep(0))
        limiter.accepted(0);assertFalse(limiter.shouldKeep(0))
        var accepted=1
        for (i in 1 until 150) {
            val time=i*1_000_000L/30
            assertTrue(limiter.shouldKeep(time));limiter.accepted(time);accepted++
        }
        assertEquals(150,accepted)
        assertThrows(IllegalArgumentException::class.java) { ExportFrameLimiter(0) }
    }
}
