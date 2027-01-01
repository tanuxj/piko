package app.piko.piko

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

class ExportOptionsAudioTest {
    @Test fun videoIsTheDefault() {
        assertFalse(ExportOptions.fromMap(null).audioOnly)
        assertFalse(ExportOptions.fromMap(mapOf("resolution" to 1080)).audioOnly)
    }

    @Test fun readsAudioOnly() {
        val options = ExportOptions.fromMap(mapOf("resolution" to 720, "audioOnly" to true))
        assertTrue(options.audioOnly)
        assertEquals(720, options.resolution)
    }

    @Test fun rejectsANonBooleanFlag() {
        try {
            ExportOptions.fromMap(mapOf("audioOnly" to "yes"))
            fail("expected a rejection")
        } catch (_: IllegalArgumentException) {}
    }
}

class ExportOptionsRangeTest {
    @Test fun readsARangeAndFormat() {
        val o = ExportOptions.fromMap(mapOf("rangeStartMs" to 1000, "rangeEndMs" to 4500, "audioOnly" to true, "audioFormat" to "wav"))
        assertEquals(1000L, o.rangeStartMs); assertEquals(4500L, o.rangeEndMs); assertEquals("wav", o.audioFormat)
    }

    @Test fun rejectsBadRanges() {
        for (map in listOf(
            mapOf("rangeStartMs" to 1000),
            mapOf("rangeStartMs" to 2000, "rangeEndMs" to 2200),
            mapOf("rangeStartMs" to -5, "rangeEndMs" to 2000),
            mapOf("rangeStartMs" to 0, "rangeEndMs" to 1000.5),
            mapOf("audioFormat" to "mp3"),
        )) {
            try { ExportOptions.fromMap(map); fail("expected a rejection for $map") } catch (_: IllegalArgumentException) {}
        }
    }
}

class ExportOptionsStemTest {
    @Test fun readsAStem() {
        val o = ExportOptions.fromMap(mapOf("audioOnly" to true, "audioFormat" to "wav", "stem" to "music"))
        assertEquals("music", o.stem)
        assertTrue(o.hears("music"))
        assertFalse(o.hears("voice"))
        assertFalse(o.hears("clips"))
        assertFalse(o.hears("layers"))
    }

    @Test fun withoutAStemEverythingIsHeard() {
        val o = ExportOptions.fromMap(mapOf("audioOnly" to true))
        for (group in ExportOptions.STEMS) assertTrue(o.hears(group))
        assertEquals(null, o.stem)
    }

    @Test fun rejectsBadStems() {
        for (map in listOf(
            mapOf("stem" to "music"), // a stem is sound only
            mapOf("audioOnly" to true, "stem" to "drums"),
            mapOf("audioOnly" to true, "stem" to 3),
        )) {
            try {
                ExportOptions.fromMap(map)
                fail("expected a rejection for $map")
            } catch (_: IllegalArgumentException) {}
        }
    }
}
