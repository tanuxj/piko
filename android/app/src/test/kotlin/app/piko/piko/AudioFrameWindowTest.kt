package app.piko.piko

import org.junit.Assert.assertEquals
import org.junit.Test
import java.nio.ByteBuffer

class AudioFrameWindowTest {
    @Test fun emptyDrainBufferNeverRequestsAnAliasedOutputBuffer() {
        val empty = ByteBuffer.allocateDirect(0)
        val window = AudioFrameWindow(3_804_000)
        window.reset(48_000, 0)
        var requests = 0
        window.copyInput(empty, 2) { requests++; empty }
        assertEquals(0, requests)
    }

    @Test fun copiesWholeStereoFramesAndConsumesTheDiscardedTail() {
        val input = ByteBuffer.wrap(ByteArray(20) { it.toByte() })
        val window = AudioFrameWindow(3_000)
        window.reset(1_000, 0)
        var copied = ByteBuffer.allocate(0)
        window.copyInput(input, 4) { bytes -> ByteBuffer.allocate(bytes).also { copied = it } }
        assertEquals(12, copied.remaining())
        assertEquals((0..11).map { it.toByte() }, List(12) { copied.get() })
        assertEquals(0, input.remaining())
        val discarded = ByteBuffer.allocate(8)
        window.copyInput(discarded, 4) { throw AssertionError("No output after source-out") }
        assertEquals(0, discarded.remaining())
    }

    @Test fun capsAnOversizedDecoderPacketAtSourceOut() {
        val window = AudioFrameWindow(3_804_000)
        window.reset(48_000, 0)
        assertEquals(180_000, window.take(180_000))
        assertEquals(2_592, window.take(10_000))
        assertEquals(0, window.take(10_000))
    }

    @Test fun seekingLeavesOnlyTheRemainingClipFrames() {
        val window = AudioFrameWindow(3_804_000)
        window.reset(48_000, 1_518_000)
        assertEquals(109_728, window.take(1_000_000))
        window.reset(48_000, 4_000_000)
        assertEquals(0, window.take(100))
        window.reset(48_000, 0)
        assertEquals(182_592, window.take(1_000_000))
    }

    @Test fun fractionalFramesAreBoundedAt44100Hz() {
        val window = AudioFrameWindow(3_804_000)
        window.reset(44_100, 1_518_000)
        assertEquals(100_813, window.take(1_000_000))
    }
}
