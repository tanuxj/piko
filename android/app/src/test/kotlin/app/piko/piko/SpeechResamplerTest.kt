package app.piko.piko

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.sin

class SpeechResamplerTest {
    private fun pcm(rate: Int, channels: Int, seconds: Double, hz: Double, amp: Double = 12000.0): ByteArray {
        val frames = (rate * seconds).toInt()
        val out = ByteArray(frames * channels * 2)
        var p = 0
        for (f in 0 until frames) {
            val v = (amp * sin(2 * PI * hz * f / rate)).toInt()
            repeat(channels) {
                out[p++] = (v and 0xFF).toByte()
                out[p++] = ((v shr 8) and 0xFF).toByte()
            }
        }
        return out
    }

    private fun rms(a: ShortArray, from: Int = 0, to: Int = a.size): Double {
        var s = 0.0
        for (i in from until to) s += a[i].toDouble() * a[i]
        return Math.sqrt(s / (to - from))
    }

    @Test fun lengthFollowsTheRatio() {
        for ((rate, ch) in listOf(48_000 to 2, 44_100 to 1, 16_000 to 1, 8_000 to 1, 22_050 to 2)) {
            val r = SpeechResampler(rate, ch)
            val out = r.process(pcm(rate, ch, 2.0, 300.0), (rate * 2.0).toInt() * ch * 2)
            assertTrue("$rate/$ch gave ${out.size}", abs(out.size - 32_000) <= 2)
        }
    }

    @Test fun speechBandKeepsItsLevelAndChannelsAreAveraged() {
        val r = SpeechResampler(48_000, 2)
        val bytes = pcm(48_000, 2, 1.0, 440.0)
        val out = r.process(bytes, bytes.size)
        // A sine of amplitude 12000 has an RMS of about 8485.
        assertEquals(8485.0, rms(out, 100, out.size - 100), 250.0)
    }

    @Test fun sameRateIsPassedThrough() {
        val r = SpeechResampler(16_000, 1)
        val bytes = pcm(16_000, 1, .5, 200.0)
        val out = r.process(bytes, bytes.size)
        assertEquals(8000, out.size)
        assertEquals(((bytes[1].toInt() shl 8) or (bytes[0].toInt() and 0xFF)).toShort(), out[0])
        assertEquals(((bytes[201].toInt() shl 8) or (bytes[200].toInt() and 0xFF)).toShort(), out[100])
    }

    @Test fun aToneAboveTheNewNyquistIsMostlyRemoved() {
        val r = SpeechResampler(48_000, 1)
        val bytes = pcm(48_000, 1, 1.0, 20_000.0)
        val out = r.process(bytes, bytes.size)
        assertTrue("alias level ${rms(out)}", rms(out) < 3000)
    }

    @Test fun pieceSizeDoesNotChangeTheResult() {
        val bytes = pcm(44_100, 2, 1.0, 523.0)
        val whole = SpeechResampler(44_100, 2).process(bytes, bytes.size)
        val r = SpeechResampler(44_100, 2)
        val parts = ArrayList<Short>()
        var at = 0
        val sizes = intArrayOf(4, 40, 1000, 4096, 12, 8)
        var i = 0
        while (at < bytes.size) {
            val n = minOf(sizes[i++ % sizes.size], bytes.size - at)
            parts += r.process(bytes.copyOfRange(at, at + n), n).toList()
            at += n
        }
        assertArrayEquals(whole, parts.toShortArray())
    }

    @Test fun silenceStaysSilent() {
        val out = SpeechResampler(48_000, 2).process(ByteArray(48_000 * 4), 48_000 * 4)
        assertTrue(out.all { it.toInt() == 0 })
    }

    @Test fun clipsAreClampedNotWrapped() {
        val r = SpeechResampler(16_000, 1)
        val b = ByteArray(200)
        for (i in 0 until 100) { b[i * 2] = 0xFF.toByte(); b[i * 2 + 1] = 0x7F }
        val out = r.process(b, b.size)
        assertTrue(out.all { it.toInt() == 32767 })
    }

    @Test(expected = IllegalArgumentException::class) fun rejectsNonsenseFormats() { SpeechResampler(100, 1) }
}
