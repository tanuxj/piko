package app.piko.piko

import java.nio.ByteBuffer

/** Counts whole PCM frames, including an offset after a preview seek. */
class AudioFrameWindow(private val durationUs: Long) {
    private var remaining = 0L

    init { require(durationUs > 0) }

    fun reset(sampleRate: Int, positionOffsetUs: Long) {
        require(sampleRate > 0 && positionOffsetUs >= 0)
        val endFrame = durationUs * sampleRate / 1_000_000
        val startFrame = positionOffsetUs * sampleRate / 1_000_000
        remaining = (endFrame - startFrame).coerceAtLeast(0)
    }

    fun take(availableFrames: Int): Int {
        require(availableFrames >= 0)
        val count = minOf(availableFrames.toLong(), remaining).toInt()
        remaining -= count
        return count
    }

    fun copyInput(input: ByteBuffer, bytesPerFrame: Int, outputBuffer: (Int) -> ByteBuffer) {
        // Media3 may pass its shared EMPTY_BUFFER while draining a pipeline.
        // Do not request another empty buffer and try to copy it into itself.
        if (!input.hasRemaining()) return
        require(bytesPerFrame > 0 && input.remaining() % bytesPerFrame == 0)
        val bytes = take(input.remaining() / bytesPerFrame) * bytesPerFrame
        val originalLimit = input.limit()
        if (bytes > 0) {
            val output = outputBuffer(bytes)
            input.limit(input.position() + bytes)
            output.put(input).flip()
            input.limit(originalLimit)
        }
        input.position(originalLimit)
    }
}
