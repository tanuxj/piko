package app.piko.piko

import androidx.media3.common.C
import androidx.media3.common.audio.GainProcessor
import androidx.media3.common.util.UnstableApi

/** Multiply existing clip volume/fades by composition-time music automation. */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
class DuckedGainProvider(
    private val original: GainProcessor.GainProvider,
    private val plan: DuckingPlan,
    private val startMs: Long,
) : GainProcessor.GainProvider {
    override fun getGainFactorAtSamplePosition(samplePosition: Long, sampleRate: Int): Float =
        original.getGainFactorAtSamplePosition(samplePosition, sampleRate) *
            plan.gainAtUs(startMs * 1000.0 + samplePosition.toDouble() * 1_000_000 / sampleRate)

    override fun isUnityUntil(samplePosition: Long, sampleRate: Int): Long =
        // Conservative one-frame unity spans remain correct at fractional ramp boundaries.
        if (getGainFactorAtSamplePosition(samplePosition, sampleRate) == 1f) samplePosition + 1 else C.TIME_UNSET
}
