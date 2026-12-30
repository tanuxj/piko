package app.piko.piko

import org.junit.Assert.*
import org.junit.Test

class ExportPlaybackTest {
    @Test fun aBurstDispatchesOnlyTheNewestTarget() {
        val pending=LatestPreviewSeek()
        assertTrue(pending.offer(100,0));assertTrue(pending.offer(900,0));assertTrue(pending.offer(300,0))
        assertEquals(300L,pending.take());assertNull(pending.take())
    }
    @Test fun duplicateTargetsAndResetNeverRestartOldWork() {
        val pending=LatestPreviewSeek()
        assertFalse(pending.offer(100,100));assertTrue(pending.offer(200,100));assertFalse(pending.offer(200,100))
        pending.clear();assertNull(pending.take())
        assertTrue(pending.offer(50,100));assertEquals(50L,pending.take())
        assertThrows(IllegalArgumentException::class.java) { pending.offer(-1,0) }
    }
    @Test fun returningToTheCurrentPositionReplacesAnOlderQueuedSeek() {
        val pending=LatestPreviewSeek()
        pending.offer(500,100);pending.offer(100,100)
        assertEquals(100L,pending.take())
    }
    @Test fun presetsKeepRequestedCanvasAndEncoderBudgets() {
        assertEquals(1280,ExportOptions(720,"smaller",30).width(1920))
        assertEquals(720,ExportOptions(720,"smaller",30).height(1080))
        assertEquals(8709120,ExportOptions().bitrate(1920,1080))
        assertTrue(ExportOptions(1080,"higher",60).bitrate(1920,1080)<=28000000)
        assertEquals(PreviewCanvas(1080,1350,1f),PreviewCanvas.forOutput(1080,1350,false))
        assertEquals(PreviewCanvas(720,900,720/1080f),PreviewCanvas.forOutput(1080,1350,false,"fast",720))
        assertEquals(PreviewCanvas(480,270,.25f),PreviewCanvas.forOutput(1920,1080,true,"fast"))
        assertEquals(PreviewCanvas(1280,720,720/1080f),PreviewCanvas.forOutput(1920,1080,false,"fast",720))
    }
    @Test fun fourKHevcAndCustomBitrate() {
        assertEquals(3840,ExportOptions(2160).width(1920)); assertEquals(2160,ExportOptions(2160).height(1080))
        assertEquals(2700,ExportOptions(2160).height(1350))
        assertEquals(PreviewCanvas(3840,2160,2f),PreviewCanvas.forOutput(1920,1080,false,"clear",2160))
        assertTrue(ExportOptions(2160).bitrate(3840,2160) in 28_000_001..80_000_000)
        val h264=ExportOptions().bitrate(1920,1080).toDouble()
        assertEquals(.65,ExportOptions(codec="h265").bitrate(1920,1080)/h264,.01)
        assertEquals("video/hevc",ExportOptions(codec="h265").mime); assertEquals("video/avc",ExportOptions().mime)
        assertEquals(12_500_000,ExportOptions(codec="h265",bitrateMbps=12.5).bitrate(1920,1080))
        val parsed=ExportOptions.fromMap(mapOf("resolution" to 1440,"codec" to "h265","bitrateMbps" to 20))
        assertEquals(ExportOptions(1440,"balanced",null,"h265",20.0),parsed)
        for (bad in listOf(mapOf("codec" to "vp9"),mapOf("codec" to 3),mapOf("bitrateMbps" to 0.2),mapOf("bitrateMbps" to 900),mapOf("bitrateMbps" to "fast"),mapOf("resolution" to 1000))) {
            assertThrows(IllegalArgumentException::class.java) { ExportOptions.fromMap(bad) }
        }
    }
    @Test fun malformedRequestsFailInsteadOfSilentlyChangingTheExport() {
        for (value in listOf(mapOf("resolution" to 480),mapOf("resolution" to 720.5),mapOf("quality" to "unknown"),mapOf("quality" to 1),mapOf("maxFrameRate" to 25))) {
            assertThrows(IllegalArgumentException::class.java) { ExportOptions.fromMap(value) }
        }
        assertEquals(ExportOptions(),ExportOptions.fromMap(null))
        assertEquals(ExportOptions(720,"smaller",24),ExportOptions.fromMap(mapOf("resolution" to 720,"quality" to "smaller","maxFrameRate" to 24)))
    }
}
