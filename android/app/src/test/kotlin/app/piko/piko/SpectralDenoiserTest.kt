package app.piko.piko

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.Random
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.sin
import kotlin.math.sqrt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class SpectralDenoiserTest {
    private val rate = 44100

    private fun noise(seconds: Double, rms: Double, seed: Long = 1): FloatArray {
        val r = Random(seed)
        return FloatArray((rate * seconds).toInt()) { (r.nextGaussian() * rms).toFloat() }
    }

    private fun tone(freq: Double, seconds: Double, amp: Double) =
        FloatArray((rate * seconds).toInt()) { (sin(2 * PI * freq * it / rate) * amp).toFloat() }

    private fun plus(a: FloatArray, b: FloatArray) = FloatArray(max(a.size, b.size)) {
        (if (it < a.size) a[it] else 0f) + (if (it < b.size) b[it] else 0f)
    }

    /** Pushes float mono/stereo (interleaved) PCM through [p] in odd-sized chunks, ends the stream, returns all output. */
    private fun run(p: AudioProcessor, input: FloatArray, channels: Int = 1, chunkFrames: Int = 3001): FloatArray {
        p.configure(AudioProcessor.AudioFormat(rate, channels, C.ENCODING_PCM_FLOAT))
        p.flush(AudioProcessor.StreamMetadata.DEFAULT)
        val out = ArrayList<Float>()
        fun drain() {
            val o = p.getOutput().order(ByteOrder.nativeOrder())
            while (o.hasRemaining()) out.add(o.getFloat())
        }
        var i = 0
        val chunk = chunkFrames * channels
        while (i < input.size) {
            val end = minOf(input.size, i + chunk)
            val buf = ByteBuffer.allocateDirect((end - i) * 4).order(ByteOrder.nativeOrder())
            for (k in i until end) buf.putFloat(input[k])
            buf.flip()
            p.queueInput(buf)
            drain()
            i = end
        }
        p.queueEndOfStream()
        drain()
        assertTrue("stream must report ended once drained", p.isEnded)
        return out.toFloatArray()
    }

    private fun rms(x: FloatArray, from: Int = 0, to: Int = x.size): Double {
        var s = 0.0
        for (i in from until to) s += x[i].toDouble() * x[i]
        return sqrt(s / max(1, to - from))
    }
    private fun db(x: Double) = 20 * log10(max(x, 1e-9))

    /** Level of one frequency in a stretch of signal (Goertzel), as an amplitude. */
    private fun level(x: FloatArray, freq: Double, from: Int, to: Int): Double {
        var re = 0.0; var im = 0.0
        for (i in from until to) { val a = 2 * PI * freq * i / rate; re += x[i] * cos(a); im -= x[i] * sin(a) }
        return 2 * sqrt(re * re + im * im) / (to - from)
    }

    @Test fun steadyNoiseIsPushedDown() {
        val input = noise(5.0, .05)
        val out = run(SpectralDenoiser(.8f), input)
        val settled = rate * 2
        val cut = db(rms(input, settled)) - db(rms(out, settled))
        assertTrue("noise only dropped by $cut dB", cut >= 15)
    }

    @Test fun moreAmountMeansMoreReduction() {
        val input = noise(5.0, .05)
        val low = rms(run(SpectralDenoiser(.1f), input), rate * 2)
        val high = rms(run(SpectralDenoiser(.9f), input), rate * 2)
        assertTrue("low=$low high=$high", db(low) - db(high) >= 8)
    }

    /** Tone bursts (0.4 s on, 0.4 s off) after a second of room noise: a stand-in for speech with pauses. */
    private fun burstTone(freq: Double, seconds: Double, amp: Double): FloatArray {
        val t = tone(freq, seconds, amp)
        for (i in t.indices) {
            val sec = i.toDouble() / rate
            if (sec < 1.0 || ((sec - 1.0) % .8) >= .4) t[i] = 0f
        }
        return t
    }

    @Test fun speechLikeBurstsKeepTheirLevelWhileTheNoiseGoes() {
        val tone = burstTone(1000.0, 6.0, .3)
        val input = plus(tone, noise(6.0, .02, 7))
        val out = run(SpectralDenoiser(.6f), input)
        // Judge a late burst (the estimate has settled): 1.0 + 4 * .8 = 4.2 .. 4.6 s.
        val on = (rate * 4.3).toInt() to (rate * 4.5).toInt()
        val kept = level(out, 1000.0, on.first, on.second) / level(tone, 1000.0, on.first, on.second)
        assertTrue("burst kept ${db(kept)} dB", abs(db(kept)) < 2.0)
        // Between bursts only noise remains: it must be well below the input noise.
        val gap = (rate * 4.7).toInt() to (rate * 4.95).toInt()
        val cut = db(rms(input, gap.first, gap.second)) - db(rms(out, gap.first, gap.second))
        assertTrue("noise in the gap only dropped $cut dB", cut >= 10)
    }

    @Test fun loudSpeechLikeBurstsPassAfterAQuietFloor() {
        val quiet = noise(2.0, .01, 3)
        val loud = noise(1.5, .2, 4)
        val input = quiet + loud
        val out = run(SpectralDenoiser(.7f), input)
        val from = quiet.size + rate / 5; val to = input.size - rate / 10
        val change = db(rms(out, from, to)) - db(rms(input, from, to))
        assertTrue("loud part changed by $change dB", abs(change) < 1.5)
    }

    @Test fun outputLengthMatchesInputForAnySizeMonoAndStereo() {
        for (frames in listOf(1, 100, 511, 512, 513, 1024, 4097, rate + 37)) {
            for (channels in 1..2) {
                val input = noise(frames.toDouble() / rate, .05, frames.toLong())
                val data = FloatArray(frames * channels) { input.getOrElse(it / channels) { 0f } }
                val out = run(SpectralDenoiser(.5f), data, channels, 777)
                assertEquals("frames=$frames channels=$channels", data.size, out.size)
                assertTrue(out.all { it.isFinite() })
            }
        }
    }

    @Test fun silenceStaysSilentAndNothingBlowsUp() {
        val out = run(SpectralDenoiser(1f), FloatArray(rate * 2))
        assertEquals(rate * 2, out.size)
        assertTrue(out.all { it == 0f })
    }

    @Test fun sixteenBitAndFloatAgree() {
        val input = plus(tone(440.0, 2.0, .3), noise(2.0, .02, 9))
        val asFloat = run(SpectralDenoiser(.5f), input)
        val p = SpectralDenoiser(.5f)
        p.configure(AudioProcessor.AudioFormat(rate, 1, C.ENCODING_PCM_16BIT))
        p.flush(AudioProcessor.StreamMetadata.DEFAULT)
        val shorts = ByteBuffer.allocateDirect(input.size * 2).order(ByteOrder.nativeOrder())
        input.forEach { shorts.putShort((it * 32767).toInt().toShort()) }
        shorts.flip()
        p.queueInput(shorts)
        val got = ArrayList<Float>()
        fun drain() { val o = p.getOutput().order(ByteOrder.nativeOrder()); while (o.hasRemaining()) got.add(o.getShort() / 32768f) }
        drain(); p.queueEndOfStream(); drain()
        assertEquals(input.size, got.size)
        var worst = 0f
        for (i in rate until input.size) worst = max(worst, abs(got[i] - asFloat[i]))
        assertTrue("16-bit differs from float by $worst", worst < .01f)
    }

    @Test fun aFlushStartsFresh() {
        val p = SpectralDenoiser(.7f)
        val a = run(p, noise(1.0, .05, 5))
        val b = run(p, noise(1.0, .05, 5))
        assertEquals(a.size, b.size)
        for (i in a.indices) assertEquals(a[i], b[i], 1e-6f)
    }

    @Test fun theChainBuildsItAndValidatesTheValues() {
        val chain = AudioChain.fromMap(mapOf("denoise" to mapOf("amount" to .5)))
        assertFalse(chain.isEmpty)
        val list = AudioChain.processors(chain, PropTracks(emptyMap()), 0, 1f)
        assertEquals(1, list.size)
        assertTrue(list[0] is SpectralDenoiser)
        assertThrows(IllegalArgumentException::class.java) { AudioChain.fromMap(mapOf("denoise" to mapOf("amount" to 2))) }
        assertThrows(IllegalArgumentException::class.java) { AudioChain.fromMap(mapOf("hum" to mapOf("freq" to 90, "depth" to 20))) }
    }

    @Test fun humNotchRemovesMainsHumAndLeavesTheRest() {
        val input = plus(plus(tone(50.0, 3.0, .4), tone(150.0, 3.0, .2)), tone(1000.0, 3.0, .3))
        val chain = AudioChain.fromMap(mapOf("hum" to mapOf("freq" to 50, "depth" to 30)))
        val out = run(PikoAudioFx(chain, PropTracks(emptyMap()), 0, 1f), input)
        val from = rate; val to = rate * 3
        assertTrue("50 Hz only dropped ${db(level(input, 50.0, from, to)) - db(level(out, 50.0, from, to))} dB",
            db(level(input, 50.0, from, to)) - db(level(out, 50.0, from, to)) >= 20)
        assertTrue(db(level(input, 150.0, from, to)) - db(level(out, 150.0, from, to)) >= 15)
        assertEquals(0.0, db(level(out, 1000.0, from, to)) - db(level(input, 1000.0, from, to)), 0.5)
    }
}
