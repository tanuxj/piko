package app.piko.piko

/**
 * Turns decoded 16-bit little-endian PCM of any sample rate and channel count into the 16 kHz mono
 * 16-bit samples a speech recogniser wants. Channels are averaged and each output sample is the
 * average of the input it covers (a box filter), which also keeps aliasing down when shrinking 48 kHz.
 * Streaming: input can arrive in any whole-frame pieces and the result is the same as one big push.
 */
class SpeechResampler(private val rate: Int, private val channels: Int, private val target: Int = 16_000) {
    init {
        require(rate in 4_000..192_000 && channels in 1..8) { "Unsupported sound format." }
    }

    private val step = rate.toDouble() / target
    private var acc = 0.0
    private var weight = 0.0

    /** Samples produced so far. */
    var produced = 0L
        private set

    fun process(pcm: ByteArray, size: Int): ShortArray {
        val frameBytes = channels * 2
        val frames = size / frameBytes
        val out = ShortArray((frames / step).toInt() + 2)
        var count = 0
        var p = 0
        for (f in 0 until frames) {
            var sum = 0
            for (c in 0 until channels) {
                sum += ((pcm[p + 1].toInt() shl 8) or (pcm[p].toInt() and 0xFF)).toShort().toInt()
                p += 2
            }
            val m = sum.toDouble() / channels
            var left = 1.0
            while (left > 1e-12) {
                val need = step - weight
                if (left < need - 1e-12) {
                    acc += m * left
                    weight += left
                    left = 0.0
                } else {
                    acc += m * need
                    out[count++] = Math.round(acc / step).coerceIn(-32768L, 32767L).toInt().toShort()
                    acc = 0.0
                    weight = 0.0
                    left -= need
                }
            }
        }
        produced += count
        return out.copyOf(count)
    }

    /** Samples a clip of [seconds] would give at the target rate. */
    fun samplesFor(seconds: Double): Long = (seconds * target).toLong()
}
