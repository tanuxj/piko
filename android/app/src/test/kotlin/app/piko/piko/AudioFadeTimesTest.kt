package app.piko.piko

import org.junit.Assert.*
import org.junit.Test

class AudioFadeTimesTest {
    @Test fun bridgeAcceptsLegacyButRejectsMalformedRequests() {
        assertEquals(0L, AudioFadeTimes.requestedMs(emptyMap(), "fadeInMs"))
        assertEquals(1500L, AudioFadeTimes.requestedMs(mapOf("fadeInMs" to 1500), "fadeInMs"))
        for (value in listOf(null, "1000", 1.5, Double.NaN, Double.POSITIVE_INFINITY, -1, 10001)) {
            assertThrows(IllegalArgumentException::class.java) {
                AudioFadeTimes.requestedMs(mapOf("fadeInMs" to value), "fadeInMs")
            }
        }
    }
    @Test fun keepsFadesWhenTheyFit() {
        assertEquals(AudioFadeTimes(1000, 2000), AudioFadeTimes.fit(6000, 1000, 2000))
        assertEquals(AudioFadeTimes(0, 0), AudioFadeTimes.fit(0, 0, 0))
    }
    @Test fun scalesBothFadesProportionallyAndKeepsTheRoundingRemainder() {
        assertEquals(AudioFadeTimes(1500, 500), AudioFadeTimes.fit(2000, 3000, 1000))
        assertEquals(AudioFadeTimes(500, 501), AudioFadeTimes.fit(1001, 1000, 1000))
        assertEquals(AudioFadeTimes(0, 1), AudioFadeTimes.fit(1, 1000, 1000))
    }
    @Test fun handlesOneSidedAndCompletelyTrimmedAudio() {
        assertEquals(AudioFadeTimes(0, 1000), AudioFadeTimes.fit(1000, 0, 3000))
        assertEquals(AudioFadeTimes(1000, 0), AudioFadeTimes.fit(1000, 3000, 0))
        assertEquals(AudioFadeTimes(0, 0), AudioFadeTimes.fit(0, 1000, 2000))
    }
    @Test fun rejectsNegativeOrUnboundedRequests() {
        assertThrows(IllegalArgumentException::class.java) { AudioFadeTimes.fit(-1, 0, 0) }
        assertThrows(IllegalArgumentException::class.java) { AudioFadeTimes.fit(1000, -1, 0) }
        assertThrows(IllegalArgumentException::class.java) { AudioFadeTimes.fit(1000, 0, 10001) }
    }
}
