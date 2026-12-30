package app.piko.piko

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class ClipReverserTest {
    @Test fun reversesWholeFramesAndKeepsChannelOrder() {
        // Two 16-bit stereo frames L1 R1 L2 R2 -> L2 R2 L1 R1
        val pcm = byteArrayOf(1, 0, 2, 0, 3, 0, 4, 0)
        PcmReverse.reverseFrames(pcm, pcm.size, 4)
        assertArrayEquals(byteArrayOf(3, 0, 4, 0, 1, 0, 2, 0), pcm)
    }

    @Test fun reversingTwiceGivesTheOriginal() {
        val original = ByteArray(2 * 2 * 1000) { (it * 31 % 251).toByte() }
        val copy = original.copyOf()
        PcmReverse.reverseFrames(copy, copy.size, 4)
        assertTrue(!copy.contentEquals(original))
        PcmReverse.reverseFrames(copy, copy.size, 4)
        assertArrayEquals(original, copy)
    }

    @Test fun monoFramesReverseSampleBySample() {
        val pcm = byteArrayOf(1, 0, 2, 0, 3, 0)
        PcmReverse.reverseFrames(pcm, pcm.size, 2)
        assertArrayEquals(byteArrayOf(3, 0, 2, 0, 1, 0), pcm)
    }

    @Test fun oddFrameCountKeepsTheMiddle() {
        val pcm = byteArrayOf(1, 0, 2, 0, 3, 0, 4, 0, 5, 0)
        PcmReverse.reverseFrames(pcm, pcm.size, 2)
        assertArrayEquals(byteArrayOf(5, 0, 4, 0, 3, 0, 2, 0, 1, 0), pcm)
    }

    @Test fun rejectsPartialFramesAndBadRanges() {
        assertThrows(IllegalArgumentException::class.java) { PcmReverse.reverseFrames(ByteArray(6), 6, 4) }
        assertThrows(IllegalArgumentException::class.java) { PcmReverse.reverseFrames(ByteArray(4), 8, 4) }
        assertThrows(IllegalArgumentException::class.java) { PcmReverse.reverseFrames(ByteArray(4), 4, 0) }
    }

    @Test fun floatSamplesBecomeClippedSixteenBit() {
        fun bytes(vararg values: Float): ByteArray = values.flatMap { v ->
            val bits = java.lang.Float.floatToIntBits(v)
            listOf(bits.toByte(), (bits shr 8).toByte(), (bits shr 16).toByte(), (bits shr 24).toByte())
        }.toByteArray()
        val out = PcmReverse.floatToPcm16(bytes(0f, 1f, -1f, 2f, -3f, Float.NaN, .5f), 0, 28)
        fun sample(i: Int) = ((out[2 * i].toInt() and 0xff) or (out[2 * i + 1].toInt() shl 8)).toShort().toInt()
        assertEquals(0, sample(0))
        assertEquals(32767, sample(1))
        assertEquals(-32767, sample(2))
        assertEquals(32767, sample(3))
        assertEquals(-32767, sample(4))
        assertEquals(0, sample(5))
        assertEquals(16384, sample(6))
    }

    @Test fun keptFramesTrimTheWindowExactly() {
        // 1000 frames at 1 kHz starting at 0 us: 1 frame per ms.
        assertEquals(0 until 1000, PcmReverse.keptFrames(0, 1000, 1000, 0, 10_000_000))
        assertEquals(200 until 700, PcmReverse.keptFrames(0, 1000, 1000, 200_000, 700_000))
        // A buffer that begins before the window loses its head, one that ends after loses its tail.
        assertEquals(500 until 1000, PcmReverse.keptFrames(0, 1000, 1000, 500_000, 5_000_000))
        assertEquals(0 until 300, PcmReverse.keptFrames(0, 1000, 1000, -5_000_000, 300_000))
        // A buffer wholly outside the window keeps nothing.
        assertTrue(PcmReverse.keptFrames(0, 1000, 1000, 2_000_000, 3_000_000).isEmpty())
        assertTrue(PcmReverse.keptFrames(5_000_000, 1000, 1000, 0, 1_000_000).isEmpty())
    }

    @Test fun keptFramesOfConsecutiveBuffersTileWithoutGapsOrOverlap() {
        val rate = 44_100
        val frames = 1024
        val startUs = 12_345L
        val endUs = 500_000L
        var total = 0
        var time = 0L
        var index = 0
        while (time < 600_000) {
            val bufferStart = index.toLong() * frames * 1_000_000L / rate
            total += PcmReverse.keptFrames(bufferStart, frames, rate, startUs, endUs).count()
            index++
            time = bufferStart
        }
        val expected = ((endUs - startUs) * rate / 1_000_000.0)
        assertTrue("kept $total, expected about $expected", Math.abs(total - expected) <= 2)
    }

    @Test fun fitSizeKeepsSmallPicturesAndShrinksBigOnesEven() {
        assertEquals(1080 to 1920, ClipReverser.fitSize(1080, 1920))
        assertEquals(1280 to 720, ClipReverser.fitSize(1280, 720))
        val (w, h) = ClipReverser.fitSize(3840, 2160)
        assertEquals(1920 to 1080, w to h)
        val (pw, ph) = ClipReverser.fitSize(2160, 3840)
        assertEquals(1080 to 1920, pw to ph)
        val (ow, oh) = ClipReverser.fitSize(4001, 3001)
        assertTrue(ow % 2 == 0 && oh % 2 == 0 && maxOf(ow, oh) <= 1920)
    }

    @Test fun intraBitrateIsBounded() {
        assertEquals(6_000_000, ClipReverser.intraBitrate(320, 240, 30))
        assertEquals(40_000_000, ClipReverser.intraBitrate(3840, 2160, 60))
        val hd = ClipReverser.intraBitrate(1920, 1080, 30)
        assertTrue(hd in 15_000_000..25_000_000)
    }
}
