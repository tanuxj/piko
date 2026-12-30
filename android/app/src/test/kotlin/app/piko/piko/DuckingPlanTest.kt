package app.piko.piko

import androidx.media3.common.C
import androidx.media3.common.audio.GainProcessor
import org.junit.Assert.*
import org.junit.Test

class DuckingPlanTest {
    private fun voice(start: Long = 1000, length: Long = 1000, volume: Double = .4,
        sourceIn: Long = 0, envelope: AudioGainEnvelope? = null): AudioClipSpec = AudioClipSpec(
        "voice", "/owned/voice.wav", sourceIn, sourceIn + length, 20000, start, volume.toFloat(),
        0, 0, envelope, minOf(length, (10000 - start).coerceAtLeast(0)))
    private fun plan(vararg voices: AudioClipSpec, strength: DuckingStrength = DuckingStrength.MEDIUM,
        duration: Long = 10000) = DuckingPlan.create(DuckingSettings(true, strength), voices.toList(), duration)
    private fun assertGain(p: DuckingPlan, timeMs: Double, expected: Float) =
        assertEquals(expected, p.gainAtUs(timeMs * 1000), .00001f)

    @Test fun disabledEmptyMutedAndOutsideTakesStayUnity() {
        assertFalse(DuckingPlan.create(DuckingSettings(), listOf(voice()), 10000).hasEffect)
        assertFalse(plan().hasEffect)
        val p = plan(voice(volume = 0.0), voice(11000))
        assertFalse(p.hasEffect)
        for (time in 0..10000 step 31) assertGain(p, time.toDouble(), 1f)
    }

    @Test fun eachPresetUsesItsDbReductionWithSmoothAttackHoldAndRecovery() {
        for (strength in DuckingStrength.entries) {
            val p = plan(voice(), strength = strength)
            val g = strength.gain
            assertGain(p, 0.0, 1f)
            assertGain(p, 800.0, 1f)
            assertGain(p, 900.0, (1 + g) / 2)
            assertGain(p, 1000.0, g)
            assertGain(p, 2000.0, g)
            assertGain(p, 2300.0, (1 + g) / 2)
            assertGain(p, 2600.0, 1f)
            assertGain(p, 3000.0, 1f)
        }
        assertEquals(.5011872f, DuckingStrength.LIGHT.gain, .000001f)
        assertEquals(.2511886f, DuckingStrength.MEDIUM.gain, .000001f)
        assertEquals(.1258925f, DuckingStrength.STRONG.gain, .000001f)
    }

    @Test fun overlappingTouchingAndNearbyTakesHoldOnceWithoutStacking() {
        val p = plan(voice(2800), voice(1000, 1500), voice(2000), voice(3800))
        for (time in 1000..4800 step 17) assertGain(p, time.toDouble(), DuckingStrength.MEDIUM.gain)
        assertGain(p, 5400.0, 1f)
        // At exactly the combined attack/release distance, keep music low in the gap.
        assertGain(plan(voice(), voice(2800)), 2400.0, DuckingStrength.MEDIUM.gain)
    }

    @Test fun separatedTakesRecoverAndTheCurveIsContinuousAtEveryBoundary() {
        val p = plan(voice(), voice(3000))
        assertGain(p, 2700.0, 1f)
        assertGain(p, 2800.0, 1f)
        assertGain(p, 2900.0, (1 + DuckingStrength.MEDIUM.gain) / 2)
        for (t in listOf(800.0, 1000.0, 2000.0, 2600.0, 2800.0, 3000.0, 4000.0, 4600.0)) {
            assertEquals(p.gainAtUs(t * 1000 - 1), p.gainAtUs(t * 1000 + 1), .00002f)
        }
    }

    @Test fun initialShortAttackAndVideoCutoffCannotEscapeTheTimeline() {
        val g = DuckingStrength.MEDIUM.gain
        val p = plan(voice(100, 100))
        assertGain(p, 0.0, 1f)
        assertGain(p, 50.0, (1 + g) / 2)
        assertGain(p, 100.0, g)
        assertGain(plan(voice(0, 500)), 0.0, g)
        val cutoff = plan(voice(9500, 4000))
        assertGain(cutoff, 9999.0, g)
        assertGain(cutoff, 10300.0, (1 + g) / 2)
    }

    @Test fun movedSplitVoiceOnlyTriggersWithinItsInheritedAudibleEnvelope() {
        val envelope = AudioGainEnvelope(1000, 2000, 200, 200)
        val p = plan(voice(1000, 3000, envelope = envelope))
        assertGain(p, 1500.0, 1f)
        assertGain(p, 2000.0, DuckingStrength.MEDIUM.gain)
        assertGain(p, 3000.0, DuckingStrength.MEDIUM.gain)
        assertGain(p, 3600.0, 1f)
        assertFalse(plan(voice(1000, 500, envelope = envelope)).hasEffect)
        assertGain(plan(voice(1000, 3000, sourceIn = 1500, envelope = envelope)), 1500.0, DuckingStrength.MEDIUM.gain)
    }

    @Test fun gainProviderMultipliesExistingFadesAtCompositionTimeAfterForwardAndBackwardSeeks() {
        val base = object : GainProcessor.GainProvider {
            override fun getGainFactorAtSamplePosition(position: Long, rate: Int): Float = .5f * (position.toDouble() / rate).coerceIn(0.0, 1.0).toFloat()
            override fun isUnityUntil(position: Long, rate: Int): Long = C.TIME_UNSET
        }
        val p = plan(voice(2000, 1000))
        // This music item's local zero is composition 1500 ms, even when its source-in is nonzero.
        val provider = DuckedGainProvider(base, p, 1500)
        for (rate in listOf(44100, 48000)) {
            for (local in listOf(2.0, .5, 1.0, 0.0, .4, 3.0)) {
                val sample = (local * rate).toLong()
                assertEquals(base.getGainFactorAtSamplePosition(sample, rate) * p.gainAtUs(1_500_000 + local * 1_000_000),
                    provider.getGainFactorAtSamplePosition(sample, rate), .000001f)
                assertEquals(C.TIME_UNSET, provider.isUnityUntil(sample, rate))
            }
        }
    }

    @Test fun unitySpanContractNeverSkipsAnAttack() {
        val unity = object : GainProcessor.GainProvider {
            override fun getGainFactorAtSamplePosition(position: Long, rate: Int) = 1f
            override fun isUnityUntil(position: Long, rate: Int) = C.TIME_END_OF_SOURCE
        }
        val provider = DuckedGainProvider(unity, plan(voice()), 0)
        assertEquals(1L, provider.isUnityUntil(0, 48000))
        assertEquals(C.TIME_UNSET, provider.isUnityUntil(48000, 48000))
        assertEquals(144001L, provider.isUnityUntil(144000, 48000))
    }

    @Test fun settingsValidateBothFieldsEvenWhenDisabled() {
        assertEquals(DuckingSettings(), DuckingSettings.fromMap(null))
        for (strength in DuckingStrength.entries) {
            assertEquals(DuckingSettings(true, strength), DuckingSettings.fromMap(mapOf("enabled" to true, "strength" to strength.key)))
        }
        for (value in listOf(emptyMap<String, Any>(), mapOf("enabled" to false, "strength" to "other"),
            mapOf("enabled" to 1, "strength" to "light"), listOf("medium"))) {
            assertThrows(IllegalArgumentException::class.java) { DuckingSettings.fromMap(value) }
        }
    }
}
