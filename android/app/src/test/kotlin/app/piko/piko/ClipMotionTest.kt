package app.piko.piko

import org.junit.Assert.*
import org.junit.Test

class ClipMotionTest {
    private val motion = ClipMotion(1000, 5000, MotionPose(.8f,-.4f,.2f), MotionPose(1.6f,.4f,-.2f))
    @Test fun compositionOffsetsAndSourceTrimsSampleTheOriginalCurve() {
        assertEquals(motion.start, motion.atCompositionTime(2_000_000, 2000, 1000))
        val mid = motion.atCompositionTime(4_000_000, 2000, 1000)
        assertEquals(1.2f, mid.zoom, .00001f); assertEquals(0f,mid.x,.00001f)
        assertEquals(motion.end, motion.atCompositionTime(6_000_000,2000,1000))
    }
    @Test fun holdsBeforeAndAfterTheKeyframes() {
        assertEquals(motion.start, motion.atCompositionTime(0,2000,1000))
        assertEquals(motion.end, motion.atCompositionTime(10_000_000,2000,1000))
    }
    @Test fun splitAndSeekOrderNeverRestartTheAnimation() {
        for (time in listOf(4_500_000L,4_000_000L,5_000_000L,4_100_000L)) {
            assertEquals(motion.atCompositionTime(time,2000,1000), motion.atCompositionTime(time,4000,3000))
        }
    }
    @Test fun rejectsNonFiniteAndOutOfRangePoseValues() {
        for (pose in listOf(listOf(Float.NaN,0f,0f),listOf(3.1f,0f,0f),listOf(1f,1.1f,0f),listOf(1f,0f,Float.POSITIVE_INFINITY))) {
            assertThrows(IllegalArgumentException::class.java) { MotionPose(pose[0],pose[1],pose[2]) }
        }
    }
    @Test fun parserRejectsFractionalAndOutOfSourceTiming() {
        val pose = mapOf("zoom" to 1, "x" to 0, "y" to 0)
        val valid = mapOf("sourceInMs" to 1000, "sourceOutMs" to 5000, "start" to pose, "end" to pose)
        assertNotNull(ClipMotion.fromMap(valid,6000))
        for (change in listOf(mapOf("sourceInMs" to -1),mapOf("sourceInMs" to 1.5),mapOf("sourceOutMs" to 1000),mapOf("sourceOutMs" to 6001))) {
            assertThrows(IllegalArgumentException::class.java) { ClipMotion.fromMap(valid+change,6000) }
        }
    }
    @Test fun previewChangesPixelCountWhileExportKeepsEveryCanvas() {
        for ((width,height) in listOf(Pair(1920,1080),Pair(1080,1920),Pair(1080,1080))) {
            assertEquals(PreviewCanvas(width,height,1f),PreviewCanvas.forOutput(width,height,false))
            val preview = PreviewCanvas.forOutput(width,height,true)
            assertEquals(width*height/4, preview.width*preview.height)
            assertEquals(.5f,preview.scale,0f)
        }
        assertThrows(IllegalArgumentException::class.java) { PreviewCanvas.forOutput(123,456,true) }
    }
}
