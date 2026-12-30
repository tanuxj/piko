package app.piko.piko

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.max

/** Bounded, source-time peaks. Inspect all channels so opposite phases cannot cancel. */
class PcmPeakBins(val durationUs: Long, val maxBins: Int = 60000) {
    init { require(durationUs > 0 && maxBins in 1..60000) }
    val binUs = max(10000L, ((durationUs-1)/maxBins/10000+1)*10000)
    val peaks = FloatArray(((durationUs-1)/binUs+1).toInt())
    enum class Encoding(val bytes: Int) { U8(1), S16(2), S24(3), S32(4), F32(4) }
    fun append(pcm: ByteBuffer, timeUs: Long, sampleRate: Int, channels: Int, encoding: Encoding) {
        require(sampleRate > 0 && channels in 1..32)
        val bytesPerFrame=channels*encoding.bytes
        require(pcm.remaining()%bytesPerFrame == 0) { "Unaligned PCM waveform input." }
        pcm.order(ByteOrder.LITTLE_ENDIAN)
        val frames=pcm.remaining()/bytesPerFrame
        for (frame in 0 until frames) {
            var peak=0.0
            repeat(channels) {
                val value=when(encoding) {
                    Encoding.U8 -> ((pcm.get().toInt() and 255)-128)/128.0
                    Encoding.S16 -> pcm.short.toDouble()/32768
                    Encoding.S24 -> {
                        val packed=(pcm.get().toInt() and 255) or ((pcm.get().toInt() and 255) shl 8) or
                            ((pcm.get().toInt() and 255) shl 16)
                        ((packed shl 8) shr 8)/8388608.0
                    }
                    Encoding.S32 -> pcm.int.toDouble()/2147483648.0
                    Encoding.F32 -> pcm.float.toDouble()
                }
                if (value.isFinite()) peak=max(peak,abs(value).coerceAtMost(1.0))
            }
            val sourceUs=timeUs+frame*1_000_000L/sampleRate
            if (sourceUs >= 0 && sourceUs < durationUs) {
                val bin=(sourceUs/binUs).toInt()
                peaks[bin]=max(peaks[bin],peak.toFloat())
            }
        }
    }
}
