package app.piko.piko

import org.junit.Assert.*
import org.junit.Test

class VideoOverlaySpecTest {
    private fun fixture() = mapOf<String,Any?>("path" to "/owned/video.mp4", "sourceInMs" to 500,
        "sourceOutMs" to 3500, "sourceDurationMs" to 4000, "startMs" to 2000,
        "sourceWidth" to 640, "sourceHeight" to 360, "x" to .6, "y" to .1,
        "width" to .35, "opacity" to .4, "volume" to .5)
    @Test fun overlayTimingClipsAtExactVideoEndWithoutLosingStoredTrim() {
        val s=VideoOverlaySpec.read(fixture(),1920,1080,4500001)!!
        assertEquals(2500001L,s.visibleUs)
        assertEquals(3500L,s.sourceOutMs)
        assertEquals(0f,s.alpha(1999999),0f)
        assertEquals(.4f,s.alpha(2000000),0f)
        assertEquals(.4f,s.alpha(4500000),0f)
        assertEquals(0f,s.alpha(4500001),0f)
    }
    @Test fun geometryPreservesAspectInPortraitAndLandscapeCanvases() {
        val landscape=VideoOverlaySpec.read(fixture(),1920,1080,8000000)!!
        assertEquals(.35f,landscape.height,.00001f)
        val portrait=VideoOverlaySpec.read(fixture(),1080,1920,8000000)!!
        assertEquals(.35f*9/16*9/16,portrait.height,.00001f)
        val tall=fixture()+mapOf("sourceWidth" to 1080,"sourceHeight" to 1920)
        assertThrows(IllegalArgumentException::class.java) { VideoOverlaySpec.read(tall,1920,1080,8000000) }
    }
    @Test fun dormantAndMissingLayersDoNotExtendTimeline() {
        assertNull(VideoOverlaySpec.read(null,1920,1080,8000000))
        assertEquals(0L,VideoOverlaySpec.read(fixture()+("startMs" to 9000),1920,1080,8000000)!!.visibleUs)
    }
    @Test fun malformedRecordsAreRejectedBeforeDecode() {
        for(bad in listOf(mapOf("startMs" to -.5),mapOf("sourceInMs" to -1),
            mapOf("sourceOutMs" to 5000),mapOf("sourceWidth" to 0),mapOf("width" to 2),
            mapOf("opacity" to Double.NaN),mapOf("volume" to 1.1),mapOf("x" to -.01),mapOf("y" to 1))) {
            assertThrows(IllegalArgumentException::class.java) { VideoOverlaySpec.read(fixture()+bad,1920,1080,8000000) }
        }
    }
    @Test fun aPictureLayerIsMarkedAndKeepsItsTiming() {
        val photo=VideoOverlaySpec.read(fixture()+mapOf("kind" to "image","sourceDurationMs" to 10000,"sourceInMs" to 0,"sourceOutMs" to 4000),1920,1080,8000000)!!
        assertEquals(true,photo.image)
        assertEquals(4_000_000L,photo.visibleUs)
        assertEquals(false,VideoOverlaySpec.read(fixture(),1920,1080,8000000)!!.image)
        assertEquals(false,VideoOverlaySpec.read(fixture()+("kind" to "video"),1920,1080,8000000)!!.image)
        assertThrows(IllegalArgumentException::class.java) { VideoOverlaySpec.read(fixture()+("kind" to "audio"),1920,1080,8000000) }
    }
}
