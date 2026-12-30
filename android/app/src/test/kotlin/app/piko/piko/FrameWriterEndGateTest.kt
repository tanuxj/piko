package app.piko.piko

import org.junit.Assert.*
import org.junit.Test

class FrameWriterEndGateTest {
    @Test fun itemBoundariesDoNotEndTheEncoder() {
        val gate = FrameWriterEndGate()
        repeat(90) { gate.inputQueued(); assertFalse(gate.outputQueued()) }
        assertFalse(gate.requestEnd()) // End of the first 3-second item.
        repeat(120) { gate.inputQueued(); assertFalse(gate.outputQueued()) }
        gate.inputEnded()
        assertTrue(gate.requestEnd())
        assertFalse(gate.requestEnd())
    }

    @Test fun endWaitsForTheLastProcessedPacket() {
        val gate = FrameWriterEndGate()
        repeat(3) { gate.inputQueued() }
        assertFalse(gate.requestEnd())
        gate.inputEnded()
        assertFalse(gate.outputQueued())
        assertFalse(gate.outputQueued())
        assertTrue(gate.outputQueued())
        assertFalse(gate.requestEnd())
    }

    @Test fun drainedFramesStillWaitForCompositionEnd() {
        val gate = FrameWriterEndGate()
        gate.inputQueued()
        assertFalse(gate.outputQueued())
        assertFalse(gate.requestEnd())
        gate.inputEnded()
        assertTrue(gate.requestEnd())
    }

    @Test fun lateEndRequestTerminatesOnlyOnce() {
        val gate = FrameWriterEndGate()
        gate.inputQueued()
        gate.inputEnded()
        assertFalse(gate.outputQueued())
        assertTrue(gate.requestEnd())
        repeat(4) { assertFalse(gate.requestEnd()) }
    }

    @Test fun outputMayCompleteBeforeQueueReturns() {
        val gate = FrameWriterEndGate()
        assertFalse(gate.outputQueued())
        gate.inputQueued()
        assertFalse(gate.requestEnd())
        gate.inputEnded()
        assertTrue(gate.requestEnd())
    }
}
