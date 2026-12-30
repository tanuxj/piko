package app.piko.piko

import org.junit.Assert.*
import org.junit.Test

class TitleTimingTest {
    @Test fun boundariesAndGapsAreHalfOpen() {
        val timing = TitleTiming(listOf(TitleWindow(1000, 3000), TitleWindow(3000, 5000), TitleWindow(7000, 9000)))
        assertEquals(-1, timing.activeAt(999))
        assertEquals(0, timing.activeAt(1000))
        assertEquals(1, timing.activeAt(3000))
        assertEquals(-1, timing.activeAt(5000))
        assertEquals(2, timing.activeAt(8000))
        assertEquals(-1, timing.activeAt(9000))
    }
    @Test fun trimAndReorderMapSourceTimesToComposition() {
        assertEquals(TitleWindow(5_000_000, 6_000_000), TitleTiming.intersect(4000, 2000, 6000, 3000, 4000))
        assertNull(TitleTiming.intersect(0, 5000, 6000, 1000, 2000))
    }
    @Test fun splitProducesTouchingWindowsWithoutDuplicateFrames() {
        val first = TitleTiming.intersect(0, 1000, 4000, 2000, 7000)!!
        val second = TitleTiming.intersect(3000, 4000, 9000, 2000, 7000)!!
        assertEquals(first.endUs, second.startUs)
        val timing = TitleTiming(listOf(first, second))
        assertEquals(1, timing.activeAt(first.endUs))
    }
}
