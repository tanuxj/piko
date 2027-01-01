package app.piko.piko

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.AudioProcessor.AudioFormat
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.sin
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class StemFormatTest {
    private fun bytesPerSample(encoding: Int) = if (encoding == C.ENCODING_PCM_FLOAT) 4 else 2

    /** Configures [chain] the way Media3's pipeline does: a stage that says "not set" is skipped. */
    private fun configure(chain: List<AudioProcessor>, input: AudioFormat): AudioFormat {
        var format = input
        for (p in chain) {
            val out = p.configure(format)
            p.flush(AudioProcessor.StreamMetadata.DEFAULT)
            if (p.isActive) format = out
        }
        return format
    }

    /** Feeds all of [input] to [p], ends the stream and returns everything it gave back. */
    private fun processAll(p: AudioProcessor, input: ByteBuffer): ByteBuffer {
        val out = ByteArrayOutputStream()
        fun drain() {
            val b = p.output
            val bytes = ByteArray(b.remaining()); b.get(bytes); out.write(bytes)
        }
        while (input.hasRemaining()) {
            p.queueInput(input)
            drain()
        }
        p.queueEndOfStream()
        repeat(64) { drain() }
        return ByteBuffer.wrap(out.toByteArray()).order(ByteOrder.nativeOrder())
    }

    /** A half-scale 440 Hz mono tone in [format]. */
    private fun tone(format: AudioFormat, frames: Int): ByteBuffer {
        val data = ByteBuffer.allocateDirect(frames * bytesPerSample(format.encoding)).order(ByteOrder.nativeOrder())
        for (i in 0 until frames) {
            val v = sin(2 * PI * 440 * i / format.sampleRate) * .5
            if (format.encoding == C.ENCODING_PCM_FLOAT) data.putFloat(v.toFloat()) else data.putShort((v * 32767).toInt().toShort())
        }
        data.flip()
        return data
    }

    @Test fun aMono441kVoiceBecomes48kStereo() {
        for (encoding in listOf(C.ENCODING_PCM_16BIT, C.ENCODING_PCM_FLOAT)) {
            val input = AudioFormat(44_100, 1, encoding)
            val chain = StemFormat.processors()
            val format = configure(chain, input)
            assertEquals(StemFormat.SAMPLE_RATE, format.sampleRate)
            assertEquals(StemFormat.CHANNELS, format.channelCount)

            var buffer = tone(input, 44_100)
            for (p in chain) if (p.isActive) buffer = processAll(p, buffer)
            val frames = buffer.remaining() / (format.channelCount * bytesPerSample(format.encoding))
            assertTrue("one second stays one second, got $frames frames", abs(frames - 48_000) < 480)

            // Both channels carry the tone at the same level.
            var left = 0.0; var right = 0.0
            for (i in 0 until frames) {
                val l: Double; val r: Double
                if (format.encoding == C.ENCODING_PCM_FLOAT) { l = buffer.getFloat().toDouble(); r = buffer.getFloat().toDouble() }
                else { l = buffer.getShort() / 32768.0; r = buffer.getShort() / 32768.0 }
                left += l * l; right += r * r
            }
            assertTrue("the tone is there", left / frames > .05)
            assertEquals(left, right, left * .01)
        }
    }

    @Test fun a48kStereoMixPassesAsIs() {
        val chain = StemFormat.processors()
        val format = configure(chain, AudioFormat(48_000, 2, C.ENCODING_PCM_16BIT))
        assertEquals(48_000, format.sampleRate)
        assertEquals(2, format.channelCount)
        assertTrue("nothing to change, so both stages stay out of the way", chain.none { it.isActive })
    }
}
