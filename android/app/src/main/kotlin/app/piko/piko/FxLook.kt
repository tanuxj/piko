package app.piko.piko

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/** Per-clip effect settings, as sent from Dart. All amounts are 0..1. */
data class ClipFx(val look: String = "none", val lookAmount: Float = 1f, val grain: Float = 0f,
    val vignette: Float = 0f, val blur: Float = 0f) {
    init {
        require(look in FxLook.NAMES) { "Invalid filter look." }
        require(listOf(lookAmount, grain, vignette, blur).all { it.isFinite() && it in 0f..1f }) { "Invalid clip effects." }
    }
    val hasLook: Boolean get() = look != "none" && lookAmount > 0f
    val isEmpty: Boolean get() = !hasLook && grain == 0f && vignette == 0f && blur == 0f

    companion object {
        fun fromMap(m: Map<String, Any?>?): ClipFx {
            if (m == null) return ClipFx()
            fun f(k: String, d: Float) = (m[k] as? Number)?.toFloat() ?: d
            return ClipFx(m["look"] as? String ?: "none", f("lookAmount", 1f), f("grain", 0f), f("vignette", 0f), f("blur", 0f))
        }
    }
}

/** Pure colour maths behind the filter looks, shared by the lookup-table builder and tests. */
object FxLook {
    /** A look described by a few grading moves; applied in this order: gain, gamma, contrast + brightness, saturation, split tone, fade. */
    class Grade(
        val sat: Float = 1f, val con: Float = 1f, val bri: Float = 0f, val gamma: Float = 1f, val fade: Float = 0f,
        val gain: FloatArray = floatArrayOf(1f, 1f, 1f), val shadow: FloatArray = floatArrayOf(0f, 0f, 0f),
        val high: FloatArray = floatArrayOf(0f, 0f, 0f), val mono: Boolean = false,
    )

    private fun v(r: Float, g: Float, b: Float) = floatArrayOf(r, g, b)

    /** Instagram-style, cinematic and creative looks. Kept in step with FilterLook in lib/domain/clip_fx.dart. */
    val GRADES: Map<String, Grade> = mapOf(
        "clarendon" to Grade(sat = 1.3f, con = 1.18f, bri = .02f, shadow = v(0f, .02f, .06f), high = v(.03f, .02f, 0f)),
        "gingham" to Grade(sat = .8f, con = .92f, bri = .05f, fade = .08f, shadow = v(.03f, .01f, .05f)),
        "juno" to Grade(sat = 1.3f, con = 1.1f, gain = v(1.06f, 1f, .92f), high = v(.05f, .03f, -.02f)),
        "lark" to Grade(sat = .92f, con = 1.04f, bri = .06f, gain = v(1f, 1.02f, 1.06f), high = v(0f, .02f, .03f)),
        "ludwig" to Grade(sat = .9f, con = 1.08f, gain = v(1.03f, 1f, .96f), high = v(.04f, .02f, 0f)),
        "reyes" to Grade(sat = .72f, con = .94f, bri = .07f, fade = .12f, gain = v(1.04f, 1f, .94f)),
        "valencia" to Grade(sat = 1.08f, con = 1.05f, fade = .06f, gain = v(1.08f, 1.02f, .9f)),
        "moon" to Grade(con = 1.12f, bri = .02f, mono = true, high = v(.01f, .01f, .03f)),
        "slumber" to Grade(sat = .78f, con = .98f, bri = -.02f, fade = .08f, shadow = v(.04f, .02f, 0f), gain = v(1.04f, 1f, .92f)),
        "crema" to Grade(sat = .85f, con = 1.02f, fade = .05f, gain = v(1.04f, 1f, .94f)),
        "aden" to Grade(sat = .85f, con = .96f, fade = .08f, gain = v(1.04f, .98f, 1.02f), shadow = v(.04f, 0f, .05f)),
        "perpetua" to Grade(sat = 1.05f, bri = .03f, gain = v(.98f, 1.03f, 1f), high = v(0f, .03f, .02f)),
        "cyberpunk" to Grade(sat = 1.3f, con = 1.2f, shadow = v(.03f, -.01f, .08f), high = v(-.02f, .06f, .1f)),
        "goldenHour" to Grade(sat = 1.15f, bri = .03f, fade = .03f, gain = v(1.12f, 1.03f, .82f)),
        "bleach" to Grade(sat = .5f, con = 1.35f, bri = -.02f),
        "matte" to Grade(sat = .9f, con = .95f, fade = .14f),
        "moody" to Grade(sat = .8f, con = 1.15f, bri = -.06f, gain = v(.95f, 1f, 1.05f), shadow = v(0f, .02f, .04f)),
        "pastel" to Grade(sat = .7f, con = .85f, bri = .1f, fade = .05f),
        "neon" to Grade(sat = 1.8f, con = 1.25f, shadow = v(.06f, 0f, .1f)),
        "crossProcess" to Grade(sat = 1.1f, con = 1.2f, gain = v(1.1f, .98f, .85f), shadow = v(0f, .04f, .1f), high = v(.08f, .04f, -.1f)),
        "arctic" to Grade(sat = .9f, bri = .04f, gain = v(.9f, 1f, 1.15f), high = v(-.02f, .02f, .06f)),
        "dream" to Grade(sat = 1.15f, con = .9f, bri = .07f, fade = .05f, high = v(.06f, .02f, .05f)),
        "retro70" to Grade(sat = .9f, fade = .1f, gain = v(1.1f, 1f, .82f), shadow = v(.04f, .02f, 0f)),
        "kodak" to Grade(sat = 1.15f, con = 1.1f, gain = v(1.06f, 1.01f, .9f)),
        "fujiGreen" to Grade(sat = 1.1f, con = 1.08f, gain = v(.96f, 1.04f, .98f), shadow = v(0f, .03f, .02f)),
        "sunset" to Grade(sat = 1.3f, gain = v(1.15f, .95f, .85f), high = v(.08f, 0f, -.04f)),
        "noirBlue" to Grade(con = 1.2f, mono = true, shadow = v(0f, .02f, .07f), high = v(-.01f, .01f, .03f)),
        "drama" to Grade(sat = 1.1f, con = 1.45f, bri = -.04f),
        "hdr" to Grade(sat = 1.4f, con = 1.25f, gamma = 1.1f),
        "lofi" to Grade(sat = 1.25f, con = 1.15f, fade = .06f),
    )

    val NAMES = setOf("none", "mono", "noir", "sepia", "warm", "cool", "tealOrange", "fade", "vivid", "vintage") + GRADES.keys

    private fun grade(g: Grade, r0: Float, g0: Float, b0: Float): FloatArray {
        var r = r0 * g.gain[0]; var gg = g0 * g.gain[1]; var b = b0 * g.gain[2]
        if (g.gamma != 1f) {
            val k = 1f / g.gamma
            r = Math.pow(c(r).toDouble(), k.toDouble()).toFloat(); gg = Math.pow(c(gg).toDouble(), k.toDouble()).toFloat(); b = Math.pow(c(b).toDouble(), k.toDouble()).toFloat()
        }
        r = (r - .5f) * g.con + .5f + g.bri; gg = (gg - .5f) * g.con + .5f + g.bri; b = (b - .5f) * g.con + .5f + g.bri
        if (g.mono) { val l = lum(r, gg, b); r = l; gg = l; b = l } else if (g.sat != 1f) { val s = sat(r, gg, b, g.sat); r = s[0]; gg = s[1]; b = s[2] }
        val l = c(lum(r, gg, b))
        r += g.shadow[0] * (1f - l) + g.high[0] * l
        gg += g.shadow[1] * (1f - l) + g.high[1] * l
        b += g.shadow[2] * (1f - l) + g.high[2] * l
        if (g.fade > 0f) { r = g.fade + r * (1f - g.fade); gg = g.fade + gg * (1f - g.fade); b = g.fade + b * (1f - g.fade) }
        return floatArrayOf(c(r), c(gg), c(b))
    }

    private fun lum(r: Float, g: Float, b: Float) = .2126f * r + .7152f * g + .0722f * b
    private fun c(v: Float) = v.coerceIn(0f, 1f)
    private fun sat(r: Float, g: Float, b: Float, k: Float): FloatArray {
        val l = lum(r, g, b)
        return floatArrayOf(l + (r - l) * k, l + (g - l) * k, l + (b - l) * k)
    }

    /** The look at full strength. Inputs and outputs are 0..1. */
    fun apply(name: String, r: Float, g: Float, b: Float): FloatArray = when (name) {
        "none" -> floatArrayOf(r, g, b)
        "mono" -> lum(r, g, b).let { floatArrayOf(it, it, it) }
        "noir" -> { val l = c((lum(r, g, b) - .5f) * 1.5f + .47f); floatArrayOf(l, l, l) }
        "sepia" -> floatArrayOf(c(.393f * r + .769f * g + .189f * b), c(.349f * r + .686f * g + .168f * b), c(.272f * r + .534f * g + .131f * b))
        "warm" -> floatArrayOf(c(r * 1.08f + .02f), c(g + .005f), c(b * .9f))
        "cool" -> floatArrayOf(c(r * .92f), c(g * .98f), c(b * 1.1f + .02f))
        "tealOrange" -> {
            val l = lum(r, g, b)
            floatArrayOf(c(r + .15f * (l - .5f)), c(g + .03f * (.5f - l)), c(b - .15f * (l - .5f)))
        }
        "fade" -> sat(r, g, b, .8f).map { c(it * .85f + .08f) }.toFloatArray()
        "vivid" -> sat(r, g, b, 1.35f).map { c((it - .5f) * 1.08f + .5f) }.toFloatArray()
        "vintage" -> {
            val f = apply("fade", r, g, b); val s = apply("sepia", f[0], f[1], f[2])
            floatArrayOf(c(f[0] * .5f + s[0] * .5f), c(f[1] * .5f + s[1] * .5f + .01f), c(f[2] * .5f + s[2] * .5f))
        }
        else -> GRADES[name]?.let { grade(it, r, g, b) } ?: throw IllegalArgumentException("Invalid filter look.")
    }

    /** The look blended with the original by [amount]. */
    fun blend(name: String, amount: Float, r: Float, g: Float, b: Float): FloatArray {
        val out = apply(name, r, g, b)
        val a = amount.coerceIn(0f, 1f)
        return floatArrayOf(r + (out[0] - r) * a, g + (out[1] - g) * a, b + (out[2] - b) * a)
    }

    /** cube[r][g][b] as ARGB ints, ready for SingleColorLut.createFromCube. */
    fun cube(name: String, amount: Float, size: Int = 17): Array<Array<IntArray>> {
        require(size in 2..65)
        val step = 1f / (size - 1)
        fun byte(v: Float) = (c(v) * 255f + .5f).toInt()
        return Array(size) { ri -> Array(size) { gi -> IntArray(size) { bi ->
            val o = blend(name, amount, ri * step, gi * step, bi * step)
            (0xFF shl 24) or (byte(o[0]) shl 16) or (byte(o[1]) shl 8) or byte(o[2])
        } } }
    }

    /** Blur sigma in pixels of a frame [width] wide: 0..1 maps to 0..14 px at 1080 wide. */
    fun blurSigma(blur: Float, width: Int): Float = if (blur <= 0f) 0f else max(.5f, blur * 14f * width / 1080f)

    /** Grain frame to show: noise changes about 12 times a second. */
    fun grainFrame(presentationTimeUs: Long, frames: Int): Int = ((max(0L, presentationTimeUs) / 83_333L) % frames).toInt()

    /** Visible strength of grain overlay, so a full slider is strong but not a blizzard. */
    fun grainAlpha(grain: Float): Float = min(1f, grain * .45f)
    fun vignetteAlpha(v: Float): Float = min(1f, abs(v))
}
