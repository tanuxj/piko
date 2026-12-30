package app.piko.piko

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Streaming spectral noise reduction: 1024-point FFT frames with 50% overlap and square-root-Hann windows
 * (so untouched audio is rebuilt exactly). The noise floor of every frequency bin is tracked on its own
 * (it follows quiet moments down at once and climbs back slowly), so no noise sample is needed. Each bin
 * then gets a Wiener-style gain that is smoothed over time and frequency to avoid "musical" artefacts.
 *
 * [amount] 0..1 sets how hard it works: how far noise is pushed down (6 to 30 dB) and how cautiously
 * speech is protected. Output has exactly the length of the input; the stage only delays audio by one hop.
 */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
class SpectralDenoiser(private val amount: Float) : BaseAudioProcessor() {
    companion object {
        const val N = 1024
        const val H = N / 2
        private const val BINS = N / 2 + 1
        /** Smoothing for the gain decision (short, so speech onsets stay sharp) and for noise tracking (long, so it is steady). */
        private const val SMOOTH = .5f
        private const val TRACK = .92f
        /** Noise climbs at most this much per hop (about 3 dB a second), so held vowels are not learned as noise. */
        private const val RISE = 1.0075f
        /** The minimum of a smoothed spectrum sits below the true mean; this puts the estimate back. */
        private const val BIAS = 1.25f

        private val window = FloatArray(N) { sqrt(.5f - .5f * cos(2 * PI * it / N).toFloat()) }
        private val cosT = FloatArray(N / 2) { cos(2 * PI * it / N).toFloat() }
        private val sinT = FloatArray(N / 2) { sin(2 * PI * it / N).toFloat() }
        private val rev = IntArray(N).also { r ->
            val bits = Integer.numberOfTrailingZeros(N)
            for (i in 0 until N) r[i] = Integer.reverse(i) ushr (32 - bits)
        }

        /** In-place radix-2 FFT; the inverse is unscaled (the caller divides by N). */
        fun fft(re: FloatArray, im: FloatArray, inverse: Boolean) {
            for (i in 0 until N) {
                val j = rev[i]
                if (j > i) {
                    val tr = re[i]; re[i] = re[j]; re[j] = tr
                    val ti = im[i]; im[i] = im[j]; im[j] = ti
                }
            }
            var size = 2
            while (size <= N) {
                val half = size / 2
                val step = N / size
                var start = 0
                while (start < N) {
                    for (k in 0 until half) {
                        val wr = cosT[k * step]
                        val wi = if (inverse) sinT[k * step] else -sinT[k * step]
                        val a = start + k
                        val b = a + half
                        val xr = re[b] * wr - im[b] * wi
                        val xi = re[b] * wi + im[b] * wr
                        re[b] = re[a] - xr; im[b] = im[a] - xi
                        re[a] += xr; im[a] += xi
                    }
                    start += size
                }
                size *= 2
            }
        }
    }

    private class Lane {
        val win = FloatArray(N)
        val ola = FloatArray(N)
        val hop = FloatArray(H)
        var hopCount = 0
        val noise = FloatArray(BINS)
        val smooth = FloatArray(BINS)
        val track = FloatArray(BINS)
        val gain = FloatArray(BINS)
        var warm = false
    }

    private val reduceFloor = 10f.pow(-(6f + 24f * amount.coerceIn(0f, 1f)) / 20f)
    private val over = BIAS * (1f + 1.5f * amount.coerceIn(0f, 1f))
    private val re = FloatArray(N)
    private val im = FloatArray(N)
    private val rawGain = FloatArray(BINS)
    private var lanes: Array<Lane> = emptyArray()
    private var channels = 1
    private var float = false
    private var ready = false
    private var frameIndex = 0L
    private var inFrames = 0L
    private var emittedFrames = 0L
    private var pending = FloatArray(0)
    private var pendingFrames = 0

    override fun onConfigure(inputAudioFormat: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat {
        val e = inputAudioFormat.encoding
        if ((e != C.ENCODING_PCM_16BIT && e != C.ENCODING_PCM_FLOAT) || inputAudioFormat.channelCount !in 1..2 ||
            inputAudioFormat.sampleRate <= 0) throw AudioProcessor.UnhandledAudioFormatException(inputAudioFormat)
        return inputAudioFormat
    }

    override fun onFlush(streamMetadata: AudioProcessor.StreamMetadata) {
        if (inputAudioFormat.sampleRate <= 0 || inputAudioFormat.channelCount <= 0) { ready = false; return }
        ready = true
        channels = inputAudioFormat.channelCount
        float = inputAudioFormat.encoding == C.ENCODING_PCM_FLOAT
        lanes = Array(channels) { Lane() }
        frameIndex = 0; inFrames = 0; emittedFrames = 0
        pendingFrames = 0
    }

    override fun onReset() { lanes = emptyArray(); ready = false; pending = FloatArray(0) }

    private fun ensurePending(extraFrames: Int) {
        val need = (pendingFrames + extraFrames) * channels
        if (pending.size < need) pending = pending.copyOf(max(need, pending.size * 2))
    }

    /** One input frame (one sample per channel). Completes a hop every [H] frames. */
    private fun feed(x: FloatArray) {
        for (c in 0 until channels) { val l = lanes[c]; l.hop[l.hopCount] = x[c] }
        val full = ++lanes[0].hopCount == H
        for (c in 1 until channels) lanes[c].hopCount = lanes[0].hopCount
        if (full) runHop()
    }

    private fun runHop() {
        val emit = frameIndex > 0
        if (emit) ensurePending(H)
        for (c in 0 until channels) {
            val l = lanes[c]
            l.hopCount = 0
            System.arraycopy(l.win, H, l.win, 0, H)
            System.arraycopy(l.hop, 0, l.win, H, H)
            for (i in 0 until N) { re[i] = l.win[i] * window[i]; im[i] = 0f }
            fft(re, im, false)
            for (k in 0 until BINS) {
                val p = re[k] * re[k] + im[k] * im[k]
                if (!l.warm) { l.smooth[k] = p; l.track[k] = p; l.noise[k] = p; l.gain[k] = 1f }
                else {
                    l.smooth[k] = SMOOTH * l.smooth[k] + (1f - SMOOTH) * p
                    l.track[k] = TRACK * l.track[k] + (1f - TRACK) * p
                    l.noise[k] = if (l.track[k] < l.noise[k]) l.track[k] else l.noise[k] * RISE
                }
                val estimate = l.noise[k] * over + 1e-12f
                val xi = max(l.smooth[k] / estimate - 1f, 0f)
                val wanted = max(xi / (1f + xi), reduceFloor)
                // Open fast so speech onsets are not dulled; close more slowly so tails do not flutter.
                l.gain[k] += (wanted - l.gain[k]) * (if (wanted > l.gain[k]) .8f else .3f)
                rawGain[k] = l.gain[k]
            }
            l.warm = true
            for (k in 0 until BINS) {
                val g = (rawGain[max(0, k - 1)] + 2f * rawGain[k] + rawGain[min(BINS - 1, k + 1)]) * .25f
                re[k] *= g; im[k] *= g
                if (k in 1 until N / 2) { re[N - k] = re[k]; im[N - k] = -im[k] }
            }
            fft(re, im, true)
            for (i in 0 until N) l.ola[i] += re[i] / N * window[i]
            if (emit) for (i in 0 until H) pending[(pendingFrames + i) * channels + c] = l.ola[i]
            System.arraycopy(l.ola, H, l.ola, 0, H)
            java.util.Arrays.fill(l.ola, H, N, 0f)
        }
        if (emit) pendingFrames += H
        frameIndex++
    }

    private fun writePending(frames: Int) {
        val out = replaceOutputBuffer(frames * channels * (if (float) 4 else 2)).order(ByteOrder.nativeOrder())
        for (i in 0 until frames * channels) {
            val v = pending[i]
            if (float) out.putFloat(v) else out.putShort((v * 32768f).toInt().coerceIn(-32768, 32767).toShort())
        }
        out.flip()
        emittedFrames += frames
        pendingFrames = 0
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        if (!inputBuffer.hasRemaining()) return
        if (!ready) { replaceOutputBuffer(inputBuffer.remaining()).put(inputBuffer).flip(); return }
        val bpf = channels * (if (float) 4 else 2)
        val frames = inputBuffer.remaining() / bpf
        val input = inputBuffer.order(ByteOrder.nativeOrder())
        ensurePending(frames + H)
        val x = FloatArray(channels)
        for (f in 0 until frames) {
            for (c in 0 until channels) x[c] = if (float) input.getFloat() else input.getShort() / 32768f
            feed(x)
        }
        inFrames += frames
        inputBuffer.position(inputBuffer.limit())
        writePending(pendingFrames)
    }

    override fun onQueueEndOfStream() {
        if (!ready) return
        // The last audio is still inside the overlap; push silence through until all of it is out, then trim to size.
        val zero = FloatArray(channels)
        ensurePending(3 * H)
        while (emittedFrames + pendingFrames < inFrames) feed(zero)
        writePending((inFrames - emittedFrames).toInt().coerceIn(0, pendingFrames))
    }
}
