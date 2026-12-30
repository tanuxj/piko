package app.piko.piko

import android.media.AudioFormat
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.fail
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder

class WavExportTest {
    @Test fun headerDescribesSixteenBitPcm() {
        val h = WavExport.header(44100, 2, 1000)
        val b = ByteBuffer.wrap(h).order(ByteOrder.LITTLE_ENDIAN)
        assertEquals(44, h.size)
        assertEquals("RIFF", String(h, 0, 4)); assertEquals("WAVE", String(h, 8, 4))
        assertEquals("fmt ", String(h, 12, 4)); assertEquals("data", String(h, 36, 4))
        assertEquals(1036, b.getInt(4))
        assertEquals(1, b.getShort(20).toInt())
        assertEquals(2, b.getShort(22).toInt())
        assertEquals(44100, b.getInt(24))
        assertEquals(44100 * 4, b.getInt(28))
        assertEquals(4, b.getShort(32).toInt())
        assertEquals(16, b.getShort(34).toInt())
        assertEquals(1000, b.getInt(40))
    }

    @Test fun headerRejectsNonsense() {
        for (args in listOf(Triple(100, 2, 10L), Triple(44100, 0, 10L), Triple(44100, 2, -1L), Triple(44100, 2, 5_000_000_000L))) {
            try { WavExport.header(args.first, args.second, args.third); fail("expected a rejection for $args") }
            catch (_: IllegalArgumentException) {}
        }
    }

    @Test fun sixteenBitSamplesPassThroughAsLittleEndian() {
        val src = ByteBuffer.allocate(4).order(ByteOrder.nativeOrder()).putShort(1000).putShort(-2).apply { flip() }
        val out = WavExport.toPcm16(src, AudioFormat.ENCODING_PCM_16BIT)
        assertArrayEquals(byteArrayOf(0xE8.toByte(), 0x03, 0xFE.toByte(), 0xFF.toByte()), out)
    }

    @Test fun floatSamplesAreClampedAndScaled() {
        val src = ByteBuffer.allocate(16).order(ByteOrder.nativeOrder()).putFloat(0f).putFloat(1f).putFloat(-1f).putFloat(3f).apply { flip() }
        val out = ByteBuffer.wrap(WavExport.toPcm16(src, AudioFormat.ENCODING_PCM_FLOAT)).order(ByteOrder.LITTLE_ENDIAN)
        assertEquals(0, out.getShort(0).toInt())
        assertEquals(32767, out.getShort(2).toInt())
        assertEquals(-32767, out.getShort(4).toInt())
        assertEquals(32767, out.getShort(6).toInt())
    }
}
