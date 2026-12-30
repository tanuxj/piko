package app.piko.piko

import org.junit.Assert.*
import org.junit.Test
import java.nio.file.Files

class VideoSourceSpecTest {
    private fun image(start: Long = 0, end: Long = 2000) = mapOf<String, Any?>("kind" to "image", "sourceInMs" to start,
        "sourceOutMs" to end, "sourceDurationMs" to 10000, "speed" to 1)

    @Test fun imageUsesTheSelectedDurationInsteadOfItsVirtualSourceCapacity() {
        val spec = VideoSourceSpec.fromMap(image())
        assertTrue(spec.image)
        assertEquals(2000000L, spec.itemDurationUs)
        assertEquals(2000L, spec.selectedDurationMs)
        assertEquals(10000L, spec.sourceDurationMs)
    }

    @Test fun earlierVideoPayloadsKeepTheirSourceClippingAndSpeed() {
        val source = image(500, 3500) - "kind" + ("speed" to 1.5)
        val spec = VideoSourceSpec.fromMap(source)
        assertFalse(spec.image)
        assertEquals(10000000L, spec.itemDurationUs)
        assertEquals(2000000L, ClipSpeed.durationUs(source))
    }

    @Test fun trimmedAndSplitImageRangesKeepTheirVirtualTitleClock() {
        val spec = VideoSourceSpec.fromMap(image(1000, 3000))
        assertEquals(2000000L, spec.itemDurationUs)
        val title = TitleTiming.intersect(2800, spec.sourceInMs, spec.sourceOutMs, 0, 10000)!!
        assertEquals(2800000L, title.startUs)
        assertEquals(4800000L, title.endUs)
    }

    @Test fun timelineIncludesTheSilentHoldBetweenSpedVideoPieces() {
        val video = image(500, 1700) + mapOf("kind" to "video", "speed" to 1.5)
        val resumed = image(1700, 3500) + mapOf("kind" to "video", "speed" to 1.5)
        val t = TransitionTimeline.fromClips(listOf(video, image(), resumed))
        assertEquals(listOf(0L, 800000L, 2800000L), t.startsUs)
        assertEquals(4000000L, t.durationUs)
    }

    @Test fun malformedImageAndVideoRecordsCannotReachMedia3() {
        for (bad in listOf(mapOf("kind" to "audio"), mapOf("kind" to "other"), mapOf("speed" to .5),
            mapOf("sourceDurationMs" to 10001), mapOf("sourceInMs" to -.5), mapOf("sourceInMs" to -1),
            mapOf("sourceOutMs" to 0), mapOf("sourceOutMs" to 10001), mapOf("sourceOutMs" to Double.NaN))) {
            assertThrows(IllegalArgumentException::class.java) { VideoSourceSpec.fromMap(image() + bad) }
        }
    }

    @Test fun extractionCannotOverwriteOrDeleteAnExistingTarget() {
        val dir = Files.createTempDirectory("piko-freeze-owner-").toFile()
        try {
            val source = dir.resolve("source.mp4").apply { writeText("source") }
            val target = dir.resolve("frame.png").apply { writeText("existing") }
            assertThrows(IllegalStateException::class.java) { FreezeFrameExtractor.extract(source, target, 1000) }
            assertEquals("existing", target.readText())
            assertThrows(IllegalArgumentException::class.java) { FreezeFrameExtractor.extract(source, source, 1000) }
            assertEquals("source", source.readText())
        } finally { dir.listFiles()?.forEach { it.delete() }; dir.delete() }
    }
}
