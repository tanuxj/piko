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
    @Test fun keyframesMoveScaleTurnAndFadeTheLayerInSourceTime() {
        // Source 500..3500 ms plays from 2000 ms on the timeline; keys are in source ms.
        val keys=mapOf("x" to listOf(mapOf("ms" to 500,"v" to -.5),mapOf("ms" to 1500,"v" to .5)),
            "scale" to listOf(mapOf("ms" to 500,"v" to 1.0),mapOf("ms" to 1500,"v" to 2.0)),
            "rotation" to listOf(mapOf("ms" to 1500,"v" to 90.0)),
            "opacity" to listOf(mapOf("ms" to 500,"v" to 0.0),mapOf("ms" to 1500,"v" to 1.0)))
        val s=VideoOverlaySpec.read(fixture()+("keys" to keys),1920,1080,8000000)!!
        val start=s.pose(2_000_000)
        assertEquals(-.5,2*(start.x+start.width/2)-1,1e-6)
        assertEquals(.35,start.width,1e-6)
        assertEquals(0.0,start.alpha,1e-6)
        val mid=s.pose(2_500_000) // source 1000: halfway
        assertEquals(0.0,2*(mid.x+mid.width/2)-1,1e-6)
        assertEquals(.35*1.5,mid.width,1e-6)
        assertEquals(.5,mid.alpha,1e-6)
        assertEquals(90.0,mid.rotation,1e-6)
        // The vertical centre stays where the layer rests: y .1 plus half its height.
        assertEquals(2*(.1+s.height/2)-1,2*(mid.y+mid.height/2)-1,1e-5)
        val end=s.pose(3_400_000)
        assertEquals(.5,2*(end.x+end.width/2)-1,1e-6)
        assertEquals(1.0,end.alpha,1e-6)
    }
    @Test fun layersWithoutKeysKeepTheirOldPose() {
        val s=VideoOverlaySpec.read(fixture(),1920,1080,8000000)!!
        val p=s.pose(2_500_000)
        assertEquals(.6,p.x,1e-6); assertEquals(.1,p.y,1e-6); assertEquals(0.0,p.rotation,0.0)
    }
    @Test fun layerKeysMayOnlyAnimateItemProperties() {
        val bad=mapOf("fx0.a" to listOf(mapOf("ms" to 0,"v" to .5)))
        assertThrows(IllegalArgumentException::class.java) { VideoOverlaySpec.read(fixture()+("keys" to bad),1920,1080,8000000) }
        val outOfRange=mapOf("opacity" to listOf(mapOf("ms" to 0,"v" to 2.0)))
        assertThrows(IllegalArgumentException::class.java) { VideoOverlaySpec.read(fixture()+("keys" to outOfRange),1920,1080,8000000) }
    }
    @Test fun maskKeysAreAcceptedAndTimedInTheLayersSource() {
        val keys=mapOf("mask.x" to listOf(mapOf("ms" to 500,"v" to .2),mapOf("ms" to 1500,"v" to .8)))
        val s=VideoOverlaySpec.read(fixture()+("keys" to keys),1920,1080,8000000)!!
        assertTrue(s.keys.has("mask.x"))
        // The layer starts at 2000 ms on the timeline with source 500 ms; half a second in is source 1000.
        assertEquals(1000.0,s.clock.sourceMs(2_500_000),1e-9)
        assertEquals(.5f,s.keys.at("mask.x",s.clock.sourceMs(2_500_000),0f),1e-6f)
    }
}
