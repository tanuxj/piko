package app.piko.piko

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.audio.SonicAudioProcessor
import androidx.media3.common.util.UnstableApi
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

/** Fade curve shapes for audio ramps. x runs 0..1 along the fade; result is the gain 0..1. */
object AudioCurves {
    val NAMES = listOf("linear", "equalPower", "log", "sCurve")
    fun fadeIn(curve: String, x: Float): Float {
        val t = x.coerceIn(0f, 1f)
        return when (curve) {
            "equalPower" -> sin(t * PI.toFloat() / 2)
            "log" -> t * t * t
            "sCurve" -> t * t * (3 - 2 * t)
            else -> t
        }
    }
    fun fadeOut(curve: String, x: Float): Float = when (curve) {
        // Equal-power pairs cos with the sin of the fade-in so crossfades keep constant loudness.
        "equalPower" -> cos(x.coerceIn(0f, 1f) * PI.toFloat() / 2)
        else -> fadeIn(curve, 1f - x)
    }
}

class AudioEq(val low: Float, val lowMid: Float, val highMid: Float, val high: Float) {
    val isFlat get() = low == 0f && lowMid == 0f && highMid == 0f && high == 0f
}
class AudioGate(val thresholdDb: Float)
class AudioComp(val thresholdDb: Float, val ratio: Float, val attackMs: Float, val releaseMs: Float, val makeupDb: Float)
class AudioEcho(val delayMs: Float, val feedback: Float, val mix: Float)
class AudioReverb(val size: Float, val mix: Float)
class AudioChorus(val rateHz: Float, val depth: Float, val mix: Float)
class AudioDenoise(val amount: Float)
/** Cuts mains hum: narrow notches at [freqHz] and its first harmonics, [depthDb] deep. */
class AudioHum(val freqHz: Float, val depthDb: Float)

/** A per-source audio effect chain. Every field is optional and omitted from the project when off. */
class AudioChain(
    val pan: Float = 0f,
    val pitchSemis: Float = 0f,
    val highPassHz: Float = 0f,
    val lowPassHz: Float = 0f,
    val eq: AudioEq? = null,
    val gate: AudioGate? = null,
    val comp: AudioComp? = null,
    val limiterDb: Float? = null,
    val echo: AudioEcho? = null,
    val reverb: AudioReverb? = null,
    val chorus: AudioChorus? = null,
    val denoise: AudioDenoise? = null,
    val hum: AudioHum? = null,
) {
    /** True when the DSP stage has work to do (pitch is a separate Sonic stage). */
    val needsDsp: Boolean get() = pan != 0f || highPassHz != 0f || lowPassHz != 0f || (eq != null && !eq.isFlat) ||
        gate != null || comp != null || limiterDb != null || echo != null || reverb != null || chorus != null || hum != null
    /** True when the chain does nothing, so no processor is added. */
    val isEmpty: Boolean get() = !needsDsp && pitchSemis == 0f && denoise == null

    companion object {
        val NONE = AudioChain()
        private fun num(m: Map<*, *>, key: String, lo: Float, hi: Float, default: Float? = null): Float {
            val v = m[key] ?: return requireNotNull(default) { "Missing audio effect value $key." }
            require(v is Number && v.toDouble().isFinite()) { "Invalid audio effect value $key." }
            val f = v.toFloat()
            require(f in lo..hi) { "Audio effect value $key is out of range." }
            return f
        }
        private fun section(m: Map<*, *>, key: String): Map<*, *>? {
            val v = m[key] ?: return null
            require(v is Map<*, *>) { "Invalid audio effect $key." }
            return v
        }
        fun fromMap(value: Any?): AudioChain {
            if (value == null) return NONE
            require(value is Map<*, *>) { "Invalid audio effects." }
            return AudioChain(
                pan = num(value, "pan", -1f, 1f, 0f),
                pitchSemis = num(value, "pitch", -12f, 12f, 0f),
                highPassHz = num(value, "hp", 0f, 2000f, 0f),
                lowPassHz = num(value, "lp", 0f, 20000f, 0f),
                eq = section(value, "eq")?.let {
                    AudioEq(num(it, "low", -15f, 15f, 0f), num(it, "lowMid", -15f, 15f, 0f),
                        num(it, "highMid", -15f, 15f, 0f), num(it, "high", -15f, 15f, 0f))
                },
                gate = section(value, "gate")?.let { AudioGate(num(it, "thr", -80f, 0f)) },
                comp = section(value, "comp")?.let {
                    AudioComp(num(it, "thr", -60f, 0f), num(it, "ratio", 1f, 20f), num(it, "att", 1f, 200f, 10f),
                        num(it, "rel", 10f, 2000f, 150f), num(it, "makeup", 0f, 24f, 0f))
                },
                limiterDb = section(value, "limiter")?.let { num(it, "ceil", -24f, 0f) },
                echo = section(value, "echo")?.let {
                    AudioEcho(num(it, "ms", 20f, 1500f), num(it, "fb", 0f, .9f, .35f), num(it, "mix", 0f, 1f, .3f))
                },
                reverb = section(value, "reverb")?.let { AudioReverb(num(it, "size", 0f, 1f, .5f), num(it, "mix", 0f, 1f, .25f)) },
                chorus = section(value, "chorus")?.let {
                    AudioChorus(num(it, "rate", .1f, 5f, .8f), num(it, "depth", 0f, 1f, .5f), num(it, "mix", 0f, 1f, .4f))
                },
                denoise = section(value, "denoise")?.let { AudioDenoise(num(it, "amount", 0f, 1f, .5f)) },
                hum = section(value, "hum")?.let { AudioHum(num(it, "freq", 40f, 70f, 50f), num(it, "depth", 0f, 40f, 24f)) },
            )
        }

        /**
         * The processors for one source. [anim] holds volume/pan keyframes in source ms; [sourceInMs] and
         * [speed] map the output position back to source time. Pitch uses Sonic, which keeps duration.
         */
        fun processors(chain: AudioChain, anim: PropTracks, sourceInMs: Long, speed: Float): List<AudioProcessor> =
            processors(chain, anim, sourceInMs, FixedRate(speed))

        @androidx.annotation.OptIn(markerClass = [UnstableApi::class])
        fun processors(chain: AudioChain, anim: PropTracks, sourceInMs: Long, speed: ClipTime): List<AudioProcessor> {
            val out = mutableListOf<AudioProcessor>()
            // Clean the signal first, so later stages (pitch, EQ, compression) do not amplify the noise.
            chain.denoise?.let { out.add(SpectralDenoiser(it.amount)) }
            if (chain.pitchSemis != 0f) out.add(SonicAudioProcessor().apply {
                setPitch(2f.pow(chain.pitchSemis / 12f))
            })
            val animated = anim.has("volume") || anim.has("pan")
            if (chain.needsDsp || animated) out.add(PikoAudioFx(chain, anim, sourceInMs, speed))
            return out
        }
    }
}

/** RBJ biquad, one per channel. */
private class Biquad {
    var b0 = 1f; var b1 = 0f; var b2 = 0f; var a1 = 0f; var a2 = 0f
    private var z1 = 0f; private var z2 = 0f
    fun reset() { z1 = 0f; z2 = 0f }
    fun process(x: Float): Float {
        val y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        return y
    }
    private fun set(nb0: Double, nb1: Double, nb2: Double, a0: Double, na1: Double, na2: Double) {
        b0 = (nb0 / a0).toFloat(); b1 = (nb1 / a0).toFloat(); b2 = (nb2 / a0).toFloat()
        a1 = (na1 / a0).toFloat(); a2 = (na2 / a0).toFloat()
    }
    fun peaking(rate: Int, f: Double, gainDb: Double, q: Double) {
        val a = 10.0.pow(gainDb / 40); val w = 2 * PI * f / rate; val al = sin(w) / (2 * q); val c = cos(w)
        set(1 + al * a, -2 * c, 1 - al * a, 1 + al / a, -2 * c, 1 - al / a)
    }
    fun lowShelf(rate: Int, f: Double, gainDb: Double) {
        val a = 10.0.pow(gainDb / 40); val w = 2 * PI * f / rate; val c = cos(w)
        val al = sin(w) / 2 * sqrt(2.0); val s = 2 * sqrt(a) * al
        set(a * ((a + 1) - (a - 1) * c + s), 2 * a * ((a - 1) - (a + 1) * c), a * ((a + 1) - (a - 1) * c - s),
            (a + 1) + (a - 1) * c + s, -2 * ((a - 1) + (a + 1) * c), (a + 1) + (a - 1) * c - s)
    }
    fun highShelf(rate: Int, f: Double, gainDb: Double) {
        val a = 10.0.pow(gainDb / 40); val w = 2 * PI * f / rate; val c = cos(w)
        val al = sin(w) / 2 * sqrt(2.0); val s = 2 * sqrt(a) * al
        set(a * ((a + 1) + (a - 1) * c + s), -2 * a * ((a - 1) + (a + 1) * c), a * ((a + 1) + (a - 1) * c - s),
            (a + 1) - (a - 1) * c + s, 2 * ((a - 1) - (a + 1) * c), (a + 1) - (a - 1) * c - s)
    }
    fun highPass(rate: Int, f: Double, q: Double = .7071) {
        val w = 2 * PI * f / rate; val al = sin(w) / (2 * q); val c = cos(w)
        set((1 + c) / 2, -(1 + c), (1 + c) / 2, 1 + al, -2 * c, 1 - al)
    }
    fun lowPass(rate: Int, f: Double, q: Double = .7071) {
        val w = 2 * PI * f / rate; val al = sin(w) / (2 * q); val c = cos(w)
        set((1 - c) / 2, 1 - c, (1 - c) / 2, 1 + al, -2 * c, 1 - al)
    }
}

private class DelayLine(size: Int) {
    val buf = FloatArray(max(1, size))
    var pos = 0
    fun write(x: Float) { buf[pos] = x; pos = (pos + 1) % buf.size }
    /** Sample written [delay] samples ago (fractional, linear interpolation). */
    fun read(delay: Float): Float {
        val d = delay.coerceIn(1f, (buf.size - 1).toFloat())
        val i = d.toInt(); val frac = d - i
        val a = buf[((pos - i) % buf.size + buf.size) % buf.size]
        val b = buf[((pos - i - 1) % buf.size + buf.size) % buf.size]
        return a + (b - a) * frac
    }
    fun clear() { buf.fill(0f); pos = 0 }
}

private class Comb(size: Int) {
    private val buf = FloatArray(size); private var i = 0; private var store = 0f
    fun process(x: Float, feedback: Float, damp: Float): Float {
        val out = buf[i]
        store = out * (1 - damp) + store * damp
        buf[i] = x + store * feedback
        i = (i + 1) % buf.size
        return out
    }
}
private class AllPass(size: Int) {
    private val buf = FloatArray(size); private var i = 0
    fun process(x: Float): Float {
        val b = buf[i]
        buf[i] = x + b * .5f
        i = (i + 1) % buf.size
        return b - x
    }
}

/**
 * One DSP stage: high/low-pass, 4-band EQ, gate, compressor, volume and pan (animatable), chorus, echo,
 * reverb, limiter. Works on 16-bit or float PCM. A mono source becomes stereo when it is panned.
 */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
class PikoAudioFx(
    private val chain: AudioChain,
    private val anim: PropTracks,
    private val sourceInMs: Long,
    private val speed: ClipTime,
) : BaseAudioProcessor() {
    constructor(chain: AudioChain, anim: PropTracks, sourceInMs: Long, speed: Float) :
        this(chain, anim, sourceInMs, FixedRate(speed))

    private var rate = 44100
    private var inCh = 1
    private var outCh = 1
    private var float = false
    private var offsetFrames = 0L
    private var ready = false
    private var frame = 0L

    private lateinit var hp: Array<Biquad>
    private lateinit var hum: Array<Array<Biquad>>
    private lateinit var lp: Array<Biquad>
    private lateinit var bands: Array<Array<Biquad>>
    private var gateGain = 1f; private var gateEnv = 0f
    private var compEnv = 0f; private var limGain = 1f
    private lateinit var echoLines: Array<DelayLine>
    private lateinit var chorusLines: Array<DelayLine>
    private var chorusPhase = 0.0
    private lateinit var combs: Array<Array<Comb>>
    private lateinit var allpasses: Array<Array<AllPass>>
    private var volCache = 1f; private var panCache = chain.pan

    private val panAnimated = anim.has("pan")
    private val needsStereo = chain.pan != 0f || panAnimated

    override fun onConfigure(inputAudioFormat: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat {
        val e = inputAudioFormat.encoding
        if ((e != C.ENCODING_PCM_16BIT && e != C.ENCODING_PCM_FLOAT) || inputAudioFormat.channelCount !in 1..2 ||
            inputAudioFormat.sampleRate <= 0) throw AudioProcessor.UnhandledAudioFormatException(inputAudioFormat)
        val channels = if (inputAudioFormat.channelCount == 1 && needsStereo) 2 else inputAudioFormat.channelCount
        return AudioProcessor.AudioFormat(inputAudioFormat.sampleRate, channels, e)
    }

    override fun onFlush(streamMetadata: AudioProcessor.StreamMetadata) {
        // The graph can flush a processor whose format was never set (no audio reached it yet).
        if (inputAudioFormat.sampleRate <= 0 || inputAudioFormat.channelCount <= 0 ||
            outputAudioFormat.channelCount <= 0) { ready = false; return }
        ready = true
        rate = inputAudioFormat.sampleRate
        inCh = inputAudioFormat.channelCount
        outCh = outputAudioFormat.channelCount
        float = inputAudioFormat.encoding == C.ENCODING_PCM_FLOAT
        offsetFrames = streamMetadata.positionOffsetUs * rate / 1_000_000
        frame = 0
        val n = max(inCh, outCh)
        hp = Array(n) { Biquad() }; lp = Array(n) { Biquad() }
        val humPoints = chain.hum?.let { h -> (1..4).map { h.freqHz * it }.filter { it < rate * .45 } } ?: emptyList()
        hum = Array(n) { Array(humPoints.size) { Biquad() } }
        chain.hum?.let { h -> for (ch in 0 until n) humPoints.forEachIndexed { i, f -> hum[ch][i].peaking(rate, f.toDouble(), -h.depthDb.toDouble(), 30.0) } }
        if (chain.highPassHz > 0) hp.forEach { it.highPass(rate, chain.highPassHz.toDouble()) }
        if (chain.lowPassHz > 0) lp.forEach { it.lowPass(rate, chain.lowPassHz.toDouble()) }
        bands = Array(n) { Array(4) { Biquad() } }
        chain.eq?.let { eq ->
            for (ch in 0 until n) {
                bands[ch][0].lowShelf(rate, 120.0, eq.low.toDouble())
                bands[ch][1].peaking(rate, 450.0, eq.lowMid.toDouble(), 1.0)
                bands[ch][2].peaking(rate, 2500.0, eq.highMid.toDouble(), 1.0)
                bands[ch][3].highShelf(rate, 8000.0, eq.high.toDouble())
            }
        }
        gateGain = 1f; gateEnv = 0f; compEnv = 0f; limGain = 1f
        echoLines = Array(n) { DelayLine((rate * 1.6f).toInt()) }
        chorusLines = Array(n) { DelayLine((rate * .06f).toInt()) }
        chorusPhase = 0.0
        val scale = rate / 44100.0
        val combSizes = intArrayOf(1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617)
        val apSizes = intArrayOf(556, 441, 341, 225)
        combs = Array(n) { ch -> Array(8) { Comb(((combSizes[it] + ch * 23) * scale).toInt().coerceAtLeast(8)) } }
        allpasses = Array(n) { ch -> Array(4) { AllPass(((apSizes[it] + ch * 23) * scale).toInt().coerceAtLeast(8)) } }
        volCache = 1f; panCache = chain.pan
    }

    private fun db(x: Float) = 20f * log10(max(x, 1e-9f))
    private fun lin(db: Float) = 10f.pow(db / 20f)
    private fun coef(ms: Float) = exp(-1.0 / (ms / 1000.0 * rate)).toFloat()

    override fun queueInput(inputBuffer: ByteBuffer) {
        if (!inputBuffer.hasRemaining()) return
        if (!ready) {
            // Unconfigured: pass the audio through untouched rather than fail playback.
            replaceOutputBuffer(inputBuffer.remaining()).put(inputBuffer).flip()
            return
        }
        val bpf = inputAudioFormat.bytesPerFrame
        val frames = inputBuffer.remaining() / bpf
        val outBpf = outputAudioFormat.bytesPerFrame
        val out = replaceOutputBuffer(frames * outBpf).order(ByteOrder.nativeOrder())
        val input = inputBuffer.order(ByteOrder.nativeOrder())
        val x = FloatArray(max(inCh, outCh))
        val gateAtt = coef(5f); val gateRel = coef(90f)
        val comp = chain.comp
        val compAtt = comp?.let { coef(it.attackMs) } ?: 0f
        val compRel = comp?.let { coef(it.releaseMs) } ?: 0f
        val makeup = comp?.let { lin(it.makeupDb) } ?: 1f
        val limCeil = chain.limiterDb?.let { lin(it) } ?: 1f
        val limRel = coef(60f)
        val echo = chain.echo
        val echoDelay = echo?.let { it.delayMs / 1000f * rate } ?: 0f
        val chorus = chain.chorus
        val reverb = chain.reverb
        val fb = reverb?.let { .7f + .28f * it.size } ?: 0f
        val damp = reverb?.let { .4f - .2f * it.size } ?: 0f
        for (f in 0 until frames) {
            // Source time of this frame for keyframe lookup, refreshed every 64 frames.
            if (f and 63 == 0) {
                val sourceMs = sourceInMs + speed.sourceUs((offsetFrames + frame).toDouble() / rate * 1_000_000.0) / 1000.0
                volCache = anim.at("volume", sourceMs, 1f)
                panCache = anim.at("pan", sourceMs, chain.pan)
            }
            frame++
            for (c in 0 until inCh) x[c] = if (float) input.getFloat() else input.getShort() / 32768f
            if (inCh == 1 && outCh == 2) x[1] = x[0]
            val n = outCh
            for (c in 0 until n) {
                var s = x[c]
                if (chain.hum != null) for (b in hum[c]) s = b.process(s)
                if (chain.highPassHz > 0) s = hp[c].process(s)
                if (chain.lowPassHz > 0) s = lp[c].process(s)
                if (chain.eq?.isFlat == false) for (b in bands[c]) s = b.process(s)
                x[c] = s
            }
            var peak = 0f
            for (c in 0 until n) peak = max(peak, abs(x[c]))
            // Gate: closes below the threshold, opens fast.
            chain.gate?.let { g ->
                gateEnv = if (peak > gateEnv) peak else peak + (gateEnv - peak) * gateRel
                val target = if (db(gateEnv) < g.thresholdDb) 0f else 1f
                gateGain = target + (gateGain - target) * (if (target > gateGain) gateAtt else gateRel)
                for (c in 0 until n) x[c] *= gateGain
            }
            // Compressor: feed-forward peak detector with smoothed gain reduction.
            if (comp != null) {
                val level = db(peak)
                val over = level - comp.thresholdDb
                val wanted = if (over > 0) over * (1f - 1f / comp.ratio) else 0f
                compEnv = if (wanted > compEnv) wanted + (compEnv - wanted) * compAtt else wanted + (compEnv - wanted) * compRel
                val g = lin(-compEnv) * makeup
                for (c in 0 until n) x[c] *= g
            }
            // Volume automation and equal-power pan (centre stays at unity gain).
            if (volCache != 1f) for (c in 0 until n) x[c] *= volCache
            if (n == 2 && panCache != 0f) {
                val angle = (panCache + 1f) * PI.toFloat() / 4f
                x[0] *= cos(angle) * 1.41421356f
                x[1] *= sin(angle) * 1.41421356f
            }
            if (chorus != null) {
                chorusPhase += chorus.rateHz / rate
                for (c in 0 until n) {
                    chorusLines[c].write(x[c])
                    val lfo = sin(2 * PI * (chorusPhase + c * .25)).toFloat()
                    val d = (.012f + .006f * chorus.depth * lfo) * rate
                    x[c] = x[c] * (1 - chorus.mix * .5f) + chorusLines[c].read(d) * chorus.mix * .5f * 1.4f
                }
            }
            if (echo != null) {
                for (c in 0 until n) {
                    val delayed = echoLines[c].read(echoDelay)
                    echoLines[c].write(x[c] + delayed * echo.feedback)
                    x[c] += delayed * echo.mix
                }
            }
            if (reverb != null) {
                val mono = if (n == 2) (x[0] + x[1]) * .5f else x[0]
                for (c in 0 until n) {
                    var wet = 0f
                    for (cb in combs[c]) wet += cb.process(mono * .015f, fb, damp)
                    for (ap in allpasses[c]) wet = ap.process(wet)
                    x[c] += wet * reverb.mix * 3f
                }
            }
            if (chain.limiterDb != null) {
                var p = 0f
                for (c in 0 until n) p = max(p, abs(x[c]))
                val need = if (p > limCeil) limCeil / p else 1f
                limGain = if (need < limGain) need else need + (limGain - need) * limRel
                val g = min(limGain, need)
                for (c in 0 until n) x[c] = (x[c] * g).coerceIn(-limCeil, limCeil)
            }
            for (c in 0 until n) {
                if (float) out.putFloat(x[c])
                else out.putShort((x[c] * 32768f).toInt().coerceIn(-32768, 32767).toShort())
            }
        }
        inputBuffer.position(inputBuffer.limit())
        out.flip()
    }
}

/** Peak levels (0..1) per source since the last read. Fed by [MeterProcessor] during preview only. */
object AudioMeter {
    private val peaks = java.util.concurrent.ConcurrentHashMap<String, Float>()
    fun report(key: String, peak: Float) { peaks.merge(key, peak) { a, b -> max(a, b) } }
    /** Returns and clears the peaks seen since the previous call. */
    fun drain(): Map<String, Double> {
        val out = HashMap<String, Double>()
        for (k in peaks.keys.toList()) peaks.remove(k)?.let { out[k] = it.toDouble() }
        return out
    }
    fun clear() = peaks.clear()
}

/** Pass-through tap that reports the peak of whatever flows through it. */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
class MeterProcessor(private val key: String) : BaseAudioProcessor() {
    override fun onConfigure(inputAudioFormat: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat {
        val e = inputAudioFormat.encoding
        if (e != C.ENCODING_PCM_16BIT && e != C.ENCODING_PCM_FLOAT) throw AudioProcessor.UnhandledAudioFormatException(inputAudioFormat)
        return inputAudioFormat
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        if (!inputBuffer.hasRemaining()) return
        val size = inputBuffer.remaining()
        val view = inputBuffer.duplicate().order(ByteOrder.nativeOrder())
        var peak = 0f
        if (inputAudioFormat.encoding == C.ENCODING_PCM_FLOAT) {
            while (view.remaining() >= 4) peak = max(peak, abs(view.getFloat()))
        } else {
            while (view.remaining() >= 2) peak = max(peak, abs(view.getShort().toInt()) / 32768f)
        }
        if (peak > 0f) AudioMeter.report(key, peak)
        val out = replaceOutputBuffer(size)
        out.put(inputBuffer).flip()
    }
}

/** A plain constant rate as a [ClipTime] (used where the speed is just a number, such as tests and 1x sound). */
internal class FixedRate(private val rate: Float) : ClipTime {
    override val isIdentity: Boolean get() = rate == 1f
    override fun timelineUs(sourceOffsetUs: Long): Long = (sourceOffsetUs / rate.toDouble()).toLong()
    override fun sourceUs(localTimelineUs: Double): Double = localTimelineUs * rate
}
