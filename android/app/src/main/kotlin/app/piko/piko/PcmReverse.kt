package app.piko.piko

/** Small PCM helpers for reversing sound. Pure functions so they can be unit tested on the JVM. */
object PcmReverse {
    /**
     * Reverses the order of whole sample frames (one frame = one sample for every channel), in place.
     * Channels inside a frame keep their order, so left stays left.
     */
    fun reverseFrames(pcm: ByteArray, length: Int, frameBytes: Int) {
        require(frameBytes > 0 && length >= 0 && length <= pcm.size) { "Invalid PCM range." }
        require(length % frameBytes == 0) { "PCM data is not a whole number of frames." }
        var low = 0
        var high = length - frameBytes
        while (low < high) {
            for (i in 0 until frameBytes) {
                val a = pcm[low + i]
                pcm[low + i] = pcm[high + i]
                pcm[high + i] = a
            }
            low += frameBytes
            high -= frameBytes
        }
    }

    /** Converts little-endian 32-bit float samples to little-endian 16-bit, clipping at full scale. */
    fun floatToPcm16(source: ByteArray, offset: Int, length: Int): ByteArray {
        require(length % 4 == 0) { "Float PCM data is not a whole number of samples." }
        val out = ByteArray(length / 2)
        var o = 0
        var i = offset
        while (i < offset + length) {
            val bits = (source[i].toInt() and 0xff) or ((source[i + 1].toInt() and 0xff) shl 8) or
                ((source[i + 2].toInt() and 0xff) shl 16) or ((source[i + 3].toInt() and 0xff) shl 24)
            val value = java.lang.Float.intBitsToFloat(bits)
            val clipped = if (value.isNaN()) 0f else value.coerceIn(-1f, 1f)
            val sample = Math.round(clipped * 32767f)
            out[o++] = (sample and 0xff).toByte()
            out[o++] = ((sample shr 8) and 0xff).toByte()
            i += 4
        }
        return out
    }

    /**
     * Which frames of a decoded buffer fall inside the wanted window.
     * [bufferStartUs] is the buffer's first frame time; the result is a half open frame range.
     */
    fun keptFrames(bufferStartUs: Long, frames: Int, rate: Int, windowStartUs: Long, windowEndUs: Long): IntRange {
        require(rate > 0 && frames >= 0)
        fun frameAt(us: Long): Long = Math.floorDiv((us - bufferStartUs) * rate + 999_999L, 1_000_000L)
        val first = frameAt(windowStartUs).coerceIn(0L, frames.toLong()).toInt()
        val end = frameAt(windowEndUs).coerceIn(0L, frames.toLong()).toInt()
        return if (end > first) first until end else IntRange.EMPTY
    }
}
