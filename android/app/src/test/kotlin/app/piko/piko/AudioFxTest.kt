package app.piko.piko

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.sin
import kotlin.math.sqrt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Assert.assertThrows
import org.junit.Test

class AudioFxTest {
    private val rate = 44100

    private fun tone(freq: Double, seconds: Double, amp: Double, channels: Int = 1): ShortArray {
        val n = (rate * seconds).toInt()
        val out = ShortArray(n * channels)
        for (i in 0 until n) {
            val v = (sin(2 * PI * freq * i / rate) * amp * 32767).toInt().toShort()
            for (c in 0 until channels) out[i * channels + c] = v
        }
        return out
    }

    /** Runs PCM through a processor; returns interleaved output samples and the output channel count. */
    private fun run(p: AudioProcessor, input: ShortArray, channels: Int = 1): Pair<ShortArray, Int> {
        val out = p.configure(AudioProcessor.AudioFormat(rate, channels, C.ENCODING_PCM_16BIT))
        p.flush(AudioProcessor.StreamMetadata.DEFAULT)
        val chunk = 4096 * channels
        val result = ArrayList<Short>()
        var i = 0
        while (i < input.size) {
            val end = minOf(input.size, i + chunk)
            val buf = ByteBuffer.allocateDirect((end - i) * 2).order(ByteOrder.nativeOrder())
            for (k in i until end) buf.putShort(input[k])
            buf.flip()
            p.queueInput(buf)
            val o = p.getOutput().order(ByteOrder.nativeOrder())
            while (o.hasRemaining()) result.add(o.getShort())
            i = end
        }
        return result.toShortArray() to out.channelCount
    }

    private fun rms(s: ShortArray, from: Int = 0, step: Int = 1, channel: Int = 0, channels: Int = 1): Double {
        var sum = 0.0; var n = 0
        var i = from * channels + channel
        while (i < s.size) { val v = s[i] / 32768.0; sum += v * v; n++; i += channels * step }
        return sqrt(sum / max(1, n))
    }
    private fun db(x: Double) = 20 * log10(max(x, 1e-9))

    private fun chain(json: Any?) = AudioChain.fromMap(json)
    private fun fx(c: AudioChain, anim: PropTracks = PropTracks(emptyMap())) = PikoAudioFx(c, anim, 0, 1f)

    @Test fun emptyChainAddsNoProcessor() {
        assertTrue(AudioChain.NONE.isEmpty)
        assertTrue(AudioChain.processors(AudioChain.NONE, PropTracks(emptyMap()), 0, 1f).isEmpty())
        assertTrue(AudioChain.fromMap(mapOf("eq" to mapOf("low" to 0, "high" to 0))).isEmpty)
    }

    @Test fun eqBoostsOnlyItsBand() {
        val c = chain(mapOf("eq" to mapOf("highMid" to 12)))
        val atBand = rms(run(fx(c), tone(2500.0, 1.0, .1)).first, rate / 2)
        val away = rms(run(fx(c), tone(150.0, 1.0, .1)).first, rate / 2)
        assertTrue("boosted band ${db(atBand / (.1 / sqrt(2.0)))} dB", db(atBand / (.1 / sqrt(2.0))) in 10.0..13.5)
        assertTrue("far band stays ~flat", abs(db(away / (.1 / sqrt(2.0)))) < 1.5)
    }

    @Test fun highPassRemovesRumble() {
        val c = chain(mapOf("hp" to 400))
        val low = rms(run(fx(c), tone(60.0, 1.0, .3)).first, rate / 2)
        val mid = rms(run(fx(c), tone(3000.0, 1.0, .3)).first, rate / 2)
        assertTrue(db(low / mid) < -25)
    }

    @Test fun compressorReducesLoudPeaksByTheRatio() {
        val c = chain(mapOf("comp" to mapOf("thr" to -20, "ratio" to 4, "att" to 1, "rel" to 50)))
        val loud = rms(run(fx(c), tone(1000.0, 1.0, .8)).first, rate / 2)
        val src = .8 / sqrt(2.0)
        // 0.8 peak = -1.9 dBFS is ~18 dB over; 4:1 leaves ~4.5 dB over -> about 13.6 dB reduction.
        val reduction = db(src / loud)
        assertTrue("reduction $reduction", reduction in 11.0..16.0)
        val quiet = rms(run(fx(c), tone(1000.0, 1.0, .05)).first, rate / 2)
        assertEquals(db(.05 / sqrt(2.0)), db(quiet), .5)
    }

    @Test fun limiterNeverExceedsTheCeiling() {
        val c = chain(mapOf("limiter" to mapOf("ceil" to -6)))
        val out = run(fx(c), tone(300.0, 1.0, 1.0)).first
        val ceiling = 32768 * Math.pow(10.0, -6.0 / 20)
        assertTrue(out.maxOf { abs(it.toInt()) } <= ceiling + 2)
        assertTrue(rms(out, rate / 2) > .3)
    }

    @Test fun gateSilencesBelowThresholdButPassesLoudSignal() {
        val c = chain(mapOf("gate" to mapOf("thr" to -40)))
        val hiss = rms(run(fx(c), tone(1000.0, 1.0, .004)).first, rate / 2)
        val voice = rms(run(fx(c), tone(1000.0, 1.0, .3)).first, rate / 2)
        assertTrue("hiss ${db(hiss)}", db(hiss) < -80)
        assertEquals(db(.3 / sqrt(2.0)), db(voice), .5)
    }

    @Test fun panIsEqualPowerAndMonoBecomesStereo() {
        val left = run(fx(chain(mapOf("pan" to -1))), tone(500.0, .5, .3), 1)
        assertEquals(2, left.second)
        assertTrue(rms(left.first, channel = 1, channels = 2) < 1e-4)
        assertTrue(rms(left.first, channel = 0, channels = 2) > .3 * .9 / sqrt(2.0) * 1.3)
        val centre = run(fx(chain(mapOf("pan" to 0, "comp" to mapOf("thr" to 0, "ratio" to 1)))), tone(500.0, .5, .3, 2), 2)
        assertEquals(rms(centre.first, channel = 0, channels = 2), rms(centre.first, channel = 1, channels = 2), 1e-3)
        val half = run(fx(chain(mapOf("pan" to .5))), tone(500.0, .5, .3, 2), 2).first
        val l = rms(half, channel = 0, channels = 2); val r = rms(half, channel = 1, channels = 2)
        assertTrue(r > l)
        assertEquals(1.0, (l * l + r * r) / (2 * rms(tone(500.0, .5, .3, 2), channel = 0, channels = 2).let { it * it }), .05)
    }

    @Test fun echoRepeatsAfterTheDelay() {
        val burst = ShortArray(rate) { if (it < 2000) (sin(2 * PI * 800 * it / rate) * 20000).toInt().toShort() else 0 }
        val dry = run(fx(chain(mapOf("pan" to 0, "gate" to mapOf("thr" to -80)))), burst).first
        val wet = run(fx(chain(mapOf("echo" to mapOf("ms" to 250, "fb" to 0, "mix" to .6)))), burst).first
        val at = (rate * .25).toInt()
        assertTrue(rms(dry.copyOfRange(at, at + 2000)) < 1e-3)
        assertTrue(rms(wet.copyOfRange(at, at + 2000)) > .05)
    }

    @Test fun reverbAddsATailAfterTheSourceStops() {
        val burst = ShortArray(rate) { if (it < 4000) (sin(2 * PI * 600 * it / rate) * 15000).toInt().toShort() else 0 }
        val wet = run(fx(chain(mapOf("reverb" to mapOf("size" to .8, "mix" to .6)))), burst).first
        assertTrue(rms(wet.copyOfRange(8000, 20000)) > .003)
        val dry = run(fx(chain(mapOf("gate" to mapOf("thr" to -80)))), burst).first
        assertTrue(rms(dry.copyOfRange(8000, 20000)) < 1e-4)
    }

    @Test fun volumeAndPanKeyframesFollowSourceTime() {
        // Volume ramps 0 -> 1 across the first second of source time.
        val anim = PropTracks.fromMap(mapOf("volume" to listOf(
            mapOf("ms" to 0, "v" to 0.0, "i" to "linear"), mapOf("ms" to 1000, "v" to 1.0))))
        val out = run(fx(AudioChain.NONE, anim), tone(1000.0, 1.0, .5)).first
        val early = rms(out.copyOfRange(0, 4000)); val late = rms(out.copyOfRange(rate - 4000, rate))
        assertTrue(early < .05 && late > .3)
        // A processor that starts at source 500 ms begins half way up the ramp.
        val offset = PikoAudioFx(AudioChain.NONE, anim, 500, 1f)
        val o = run(offset, tone(1000.0, .2, .5)).first
        assertTrue(rms(o.copyOfRange(0, 2000)) in .15..3.0)
    }

    @Test fun pitchShiftsFrequencyWithoutChangingDuration() {
        val procs = AudioChain.processors(chain(mapOf("pitch" to 12)), PropTracks(emptyMap()), 0, 1f)
        assertEquals(1, procs.size)
        val input = tone(400.0, 1.0, .5)
        var out = run(procs[0], input).first
        // Sonic may buffer; flush the tail.
        val tail = procs[0].also { it.queueEndOfStream() }.getOutput().order(ByteOrder.nativeOrder())
        val extra = ArrayList<Short>(); while (tail.hasRemaining()) extra.add(tail.getShort())
        out += extra.toShortArray()
        assertTrue("duration ${out.size}", abs(out.size - input.size) < rate / 10)
        var crossings = 0
        for (i in rate / 4 until rate * 3 / 4 - 1) if (out[i] < 0 && out[i + 1] >= 0) crossings++
        val hz = crossings * 2.0
        assertTrue("pitch ${hz} Hz", hz in 720.0..880.0)
    }

    @Test fun validationRejectsOutOfRangeValues() {
        assertThrows(IllegalArgumentException::class.java) { chain(mapOf("pan" to 2)) }
        assertThrows(IllegalArgumentException::class.java) { chain(mapOf("pitch" to 40)) }
        assertThrows(IllegalArgumentException::class.java) { chain(mapOf("comp" to mapOf("thr" to 5, "ratio" to 2))) }
        assertThrows(IllegalArgumentException::class.java) { chain("nope") }
        assertThrows(IllegalArgumentException::class.java) { PropTracks.fromMap(mapOf("volume" to listOf(mapOf("ms" to 0, "v" to 3.0)))) }
    }

    @Test fun fadeCurvesAreMonotonicAndEqualPowerHoldsLoudness() {
        for (c in AudioCurves.NAMES) {
            assertEquals(0f, AudioCurves.fadeIn(c, 0f), 1e-6f)
            assertEquals(1f, AudioCurves.fadeIn(c, 1f), 1e-6f)
            var prev = -1f
            for (i in 0..20) { val v = AudioCurves.fadeIn(c, i / 20f); assertTrue(v >= prev); prev = v }
            assertEquals(1f, AudioCurves.fadeOut(c, 0f), 1e-6f); assertEquals(0f, AudioCurves.fadeOut(c, 1f), 1e-6f)
        }
        for (i in 0..10) { val x = i / 10f
            val a = AudioCurves.fadeIn("equalPower", x); val b = AudioCurves.fadeOut("equalPower", x)
            assertEquals(1f, a * a + b * b, 1e-4f) }
        assertNotNull(AudioCurves.NAMES)
    }
}
