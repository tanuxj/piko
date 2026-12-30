package app.piko.piko

import org.junit.Assert.*
import org.junit.Test
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.file.Files

class WaveformTest {
    private fun shorts(vararg samples: Short): ByteBuffer = ByteBuffer.allocate(samples.size*2)
        .order(ByteOrder.LITTLE_ENDIAN).apply { samples.forEach { putShort(it) };flip() }
    @Test fun stereoPeaksDoNotCancelAndSourceTimestampsPreserveSilence() {
        val bins=PcmPeakBins(40000)
        bins.append(shorts(16384,-16384),0,1000,2,PcmPeakBins.Encoding.S16)
        bins.append(shorts(-32768,0),10000,1000,2,PcmPeakBins.Encoding.S16)
        bins.append(shorts(8192,4096),30000,1000,2,PcmPeakBins.Encoding.S16)
        assertArrayEquals(floatArrayOf(.5f,1f,0f,.25f),bins.peaks,.00001f)
    }
    @Test fun chunkingAndSampleRateDoNotChangePeakPositions() {
        val one=PcmPeakBins(40000);val chunks=PcmPeakBins(40000)
        val values=ShortArray(40) { if(it==12) 30000 else if(it==31) -15000 else 0 }
        one.append(shorts(*values),0,1000,1,PcmPeakBins.Encoding.S16)
        chunks.append(shorts(*values.copyOfRange(0,17)),0,1000,1,PcmPeakBins.Encoding.S16)
        chunks.append(shorts(*values.copyOfRange(17,40)),17000,1000,1,PcmPeakBins.Encoding.S16)
        assertArrayEquals(one.peaks,chunks.peaks,0f)
        assertEquals(30000/32768f,one.peaks[1],.00001f)
        assertEquals(15000/32768f,one.peaks[3],.00001f)
    }
    @Test fun allCommonPcmDepthsAreSignedAndNormalizedCorrectly() {
        val cases=listOf(
            PcmPeakBins.Encoding.U8 to byteArrayOf(128.toByte(),0),
            PcmPeakBins.Encoding.S16 to byteArrayOf(0,0,0,128.toByte()),
            PcmPeakBins.Encoding.S24 to byteArrayOf(0,0,0,0,0,128.toByte()),
            PcmPeakBins.Encoding.S32 to byteArrayOf(0,0,0,0,0,0,0,128.toByte()))
        for((encoding,bytes) in cases) {
            val bins=PcmPeakBins(10000)
            bins.append(ByteBuffer.wrap(bytes),0,48000,1,encoding)
            assertEquals(1f,bins.peaks[0],.00001f)
        }
        val floats=ByteBuffer.allocate(12).order(ByteOrder.LITTLE_ENDIAN)
            .putFloat(Float.NaN).putFloat(Float.POSITIVE_INFINITY).putFloat(-.5f).flip() as ByteBuffer
        val bins=PcmPeakBins(10000);bins.append(floats,0,48000,1,PcmPeakBins.Encoding.F32)
        assertEquals(.5f,bins.peaks[0],.00001f)
    }
    @Test fun primingBeforeZeroAndSamplesAfterDurationAreExcluded() {
        val bins=PcmPeakBins(10000)
        bins.append(shorts(32767,8192),-1000,1000,1,PcmPeakBins.Encoding.S16)
        bins.append(shorts(32767),10000,1000,1,PcmPeakBins.Encoding.S16)
        assertEquals(.25f,bins.peaks[0],.00001f)
    }
    @Test fun longFilesHaveBoundedStorageAndMalformedPcmIsRejected() {
        assertTrue(PcmPeakBins(86_400_000_000L).peaks.size<=60000)
        assertThrows(IllegalArgumentException::class.java) { PcmPeakBins(0) }
        assertThrows(IllegalArgumentException::class.java) { PcmPeakBins(10000).append(ByteBuffer.allocate(3),0,48000,2,PcmPeakBins.Encoding.S16) }
        assertThrows(IllegalArgumentException::class.java) { PcmPeakBins(10000).append(ByteBuffer.allocate(0),0,0,1,PcmPeakBins.Encoding.S16) }
    }
    @Test fun cacheHitsAreExactAndFileChangesOrCorruptionBecomeMisses() {
        val root=Files.createTempDirectory("piko-wave-cache-").toFile()
        try {
            val source=File(root,"source.wav").apply { writeBytes(byteArrayOf(1,2)) }
            val cacheRoot=File(root,"cache");val cache=WaveformCache(cacheRoot)
            val data=WaveformData(20000,10000,floatArrayOf(.25f,.5f))
            cache.write(source,20000,data)
            assertArrayEquals(data.peaks,cache.read(source,20000)!!.peaks,0f)
            assertNull(cache.read(source,30000))
            source.appendBytes(byteArrayOf(3));assertNull(cache.read(source,20000))
            cache.write(source,20000,data);assertNotNull(cache.read(source,20000))
            cacheRoot.listFiles()!!.single().writeBytes(byteArrayOf(0,1))
            assertNull(cache.read(source,20000))
        } finally { root.deleteRecursively() }
    }
    @Test fun invalidCachedSamplesAreNeverReturnedForPainting() {
        assertThrows(IllegalArgumentException::class.java) { WaveformData(10000,10000,floatArrayOf(Float.NaN)).validate() }
        assertThrows(IllegalArgumentException::class.java) { WaveformData(20000,10000,floatArrayOf(1f)).validate() }
    }
}
