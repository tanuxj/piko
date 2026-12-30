package app.piko.piko

/** Item-effect stream boundaries must not terminate the composition's encoder. */
class FrameWriterEndGate {
    private var inputs = 0L
    private var outputs = 0L
    private var inputEnded = false
    private var endRequested = false
    private var sent = false

    @Synchronized fun inputQueued() { inputs++ }
    @Synchronized fun inputEnded() { inputEnded = true }
    @Synchronized fun outputQueued(): Boolean {
        outputs++
        return maybeEnd()
    }
    @Synchronized fun requestEnd(): Boolean {
        endRequested = true
        return maybeEnd()
    }
    private fun maybeEnd(): Boolean {
        if (sent || !inputEnded || !endRequested || outputs < inputs) return false
        sent = true
        return true
    }
}
