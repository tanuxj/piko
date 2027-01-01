package app.piko.piko

import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow

/** Native twin of lib/domain/title_style.dart; both must agree frame for frame. */
data class TitleLook(
    val font: String = "sans", val weight: Int? = null, val letterSpacing: Float = 0f, val lineSpacing: Float = 1f,
    val colorArgb: Long? = null, val strokeWidth: Float = 0f, val strokeArgb: Long = 0xFF000000, val shadow: Float = 0f,
    val animIn: String = "none", val animOut: String = "none", val animInMs: Int = 500, val animOutMs: Int = 400,
    val easing: String = "easeOut",
    val fontFile: String? = null, val gradientArgb: Long? = null, val gradientAngle: Float = 90f,
    val stroke2Width: Float = 0f, val stroke2Argb: Long = 0xFFFFFFFF, val glow: Float = 0f, val glowArgb: Long = 0xFFFFFFFF,
    val boxArgb: Long? = null,
    /** Bends the text onto an arc: 1 arches up in a half circle, -1 bows down, 0 is straight. */
    val curve: Float = 0f,
    /** A drawn path the text runs along (x, y pairs on the frame, 0..1, y down; see [TitlePath]); wins over [curve]. */
    val path: List<Float>? = null,
) {
    init {
        require(font in FAMILIES.keys) { "Invalid title font." }
        require(weight == null || (weight in 100..900 && weight % 100 == 0)) { "Invalid title weight." }
        require(letterSpacing.isFinite() && letterSpacing in -0.1f..0.6f) { "Invalid letter spacing." }
        require(lineSpacing.isFinite() && lineSpacing in 0.8f..2f) { "Invalid line spacing." }
        require(strokeWidth.isFinite() && strokeWidth in 0f..12f && shadow.isFinite() && shadow in 0f..1f) { "Invalid outline." }
        require(animInMs in 0..3000 && animOutMs in 0..3000) { "Invalid animation time." }
        require(animIn in ANIMATIONS && animOut in ANIMATIONS && easing in EASINGS) { "Invalid animation." }
        require((colorArgb ?: 0) in 0..0xFFFFFFFFL && strokeArgb in 0..0xFFFFFFFFL) { "Invalid color." }
        require(fontFile == null || (fontFile.length < 600 && (fontFile.lowercase().endsWith(".ttf") || fontFile.lowercase().endsWith(".otf")))) { "Invalid font file." }
        require((gradientArgb ?: 0) in 0..0xFFFFFFFFL && stroke2Argb in 0..0xFFFFFFFFL && glowArgb in 0..0xFFFFFFFFL && (boxArgb ?: 0) in 0..0xFFFFFFFFL) { "Invalid color." }
        require(gradientAngle.isFinite() && gradientAngle in 0f..360f) { "Invalid gradient angle." }
        require(stroke2Width.isFinite() && stroke2Width in 0f..12f && glow.isFinite() && glow in 0f..1f) { "Invalid outline." }
        require(curve.isFinite() && curve in -1f..1f) { "Invalid text curve." }
        require(path == null || TitlePath.valid(path)) { "Invalid text path." }
    }
    val hasFinish: Boolean get() = gradientArgb != null || stroke2Width > 0f || glow > 0f
    val plain: Boolean get() = this == DEFAULT
    companion object {
        val FAMILIES = mapOf("sans" to "sans-serif", "serif" to "serif", "mono" to "monospace",
            "script" to "cursive", "condensed" to "sans-serif-condensed", "medium" to "sans-serif-medium")
        val ANIMATIONS = setOf("none", "fade", "slideUp", "slideDown", "slideLeft", "slideRight", "scale", "bounce",
            "softReveal", "tracking", "typewriter", "wordByWord", "letterByLetter", "wipe", "kinetic")
        val EASINGS = setOf("linear", "easeIn", "easeOut", "easeInOut", "bounce", "overshoot")
        val DEFAULT = TitleLook()
        fun fromMap(value: Any?): TitleLook {
            @Suppress("UNCHECKED_CAST") val m = value as? Map<String, Any?> ?: return DEFAULT
            fun num(k: String) = (m[k] as? Number)
            return TitleLook(
                font = m["font"] as? String ?: "sans", weight = num("weight")?.toInt(),
                letterSpacing = num("letterSpacing")?.toFloat() ?: 0f, lineSpacing = num("lineSpacing")?.toFloat() ?: 1f,
                colorArgb = num("colorArgb")?.toLong(), strokeWidth = num("strokeWidth")?.toFloat() ?: 0f,
                strokeArgb = num("strokeArgb")?.toLong() ?: 0xFF000000, shadow = num("shadow")?.toFloat() ?: 0f,
                animIn = m["animIn"] as? String ?: "none", animOut = m["animOut"] as? String ?: "none",
                animInMs = num("animInMs")?.toInt() ?: 500, animOutMs = num("animOutMs")?.toInt() ?: 400,
                easing = m["easing"] as? String ?: "easeOut",
                fontFile = m["fontFile"] as? String, gradientArgb = num("gradientArgb")?.toLong(),
                gradientAngle = num("gradientAngle")?.toFloat() ?: 90f,
                stroke2Width = num("stroke2Width")?.toFloat() ?: 0f, stroke2Argb = num("stroke2Argb")?.toLong() ?: 0xFFFFFFFF,
                glow = num("glow")?.toFloat() ?: 0f, glowArgb = num("glowArgb")?.toLong() ?: 0xFFFFFFFF,
                boxArgb = num("boxArgb")?.toLong(), curve = num("curve")?.toFloat() ?: 0f,
                path = (m["path"] as? List<*>)?.map { (it as? Number)?.toFloat() ?: Float.NaN })
        }
    }
}

object TitleEasing {
    fun apply(name: String, t: Float): Float {
        val x = t.coerceIn(0f, 1f)
        return when (name) {
            "linear" -> x
            "easeIn" -> x * x * x
            "easeOut" -> 1 - (1 - x).pow(3)
            "easeInOut" -> if (x < .5f) 4 * x * x * x else 1 - (-2 * x + 2).pow(3) / 2
            "bounce" -> {
                val n = 7.5625f; val d = 2.75f
                when {
                    x < 1 / d -> n * x * x
                    x < 2 / d -> { val y = x - 1.5f / d; n * y * y + .75f }
                    x < 2.5f / d -> { val y = x - 2.25f / d; n * y * y + .9375f }
                    else -> { val y = x - 2.625f / d; n * y * y + .984375f }
                }
            }
            "overshoot" -> { val c1 = 1.70158f; val c3 = c1 + 1; 1 + c3 * (x - 1).pow(3) + c1 * (x - 1).pow(2) }
            else -> throw IllegalArgumentException("Invalid easing.")
        }
    }
}

data class TitlePose(val alpha: Float = 1f, val scale: Float = 1f, val dx: Float = 0f, val dy: Float = 0f,
    val reveal: Float = 1f, val tracking: Float = 0f) {
    companion object {
        fun at(look: TitleLook, localMs: Long, totalMs: Long, wordCount: Int = 1): TitlePose {
            if (totalMs <= 0 || localMs < 0 || localMs >= totalMs) return TitlePose(alpha = 0f)
            var pose = TitlePose()
            val inMs = min(look.animInMs.toLong(), totalMs / 2 + if (look.animOut == "none") totalMs / 2 else 0)
            if (look.animIn != "none" && inMs > 0 && localMs < inMs) {
                val linear = localMs.toFloat() / inMs
                pose = enter(look, TitleEasing.apply(look.easing, linear), linear, wordCount)
            }
            val outMs = min(look.animOutMs.toLong(), totalMs - min(inMs, totalMs))
            if (look.animOut != "none" && outMs > 0 && localMs >= totalMs - outMs) {
                val t = TitleEasing.apply(look.easing, (localMs - (totalMs - outMs)).toFloat() / outMs)
                pose = leave(look.animOut, t, pose)
            }
            return pose
        }

        private fun enter(look: TitleLook, e: Float, linear: Float, words: Int): TitlePose = when (look.animIn) {
            "fade" -> TitlePose(alpha = e.coerceIn(0f, 1f))
            "slideUp" -> TitlePose(alpha = e.coerceIn(0f, 1f), dy = (1 - e) * .12f)
            "slideDown" -> TitlePose(alpha = e.coerceIn(0f, 1f), dy = -(1 - e) * .12f)
            "slideLeft" -> TitlePose(alpha = e.coerceIn(0f, 1f), dx = (1 - e) * .25f)
            "slideRight" -> TitlePose(alpha = e.coerceIn(0f, 1f), dx = -(1 - e) * .25f)
            "scale" -> TitlePose(alpha = e.coerceIn(0f, 1f), scale = .6f + .4f * e)
            "bounce" -> TitlePose(alpha = min(1f, linear * 4), scale = .5f + .5f * TitleEasing.apply("bounce", linear))
            "softReveal" -> TitlePose(alpha = e.coerceIn(0f, 1f), scale = 1.18f - .18f * e)
            "tracking" -> TitlePose(alpha = e.coerceIn(0f, 1f), tracking = (1 - e) * .35f)
            "typewriter", "letterByLetter", "wordByWord" -> TitlePose(reveal = linear)
            "wipe" -> TitlePose(reveal = e.coerceIn(0f, 1f))
            "kinetic" -> {
                val steps = max(1, words)
                val within = (linear * steps) % 1f
                TitlePose(reveal = linear, scale = 1 + .1f * (1 - TitleEasing.apply("bounce", min(1f, within * 2))))
            }
            else -> TitlePose()
        }

        private fun leave(out: String, t: Float, base: TitlePose): TitlePose {
            val a = (1 - t).coerceIn(0f, 1f)
            return when (out) {
                "slideUp" -> TitlePose(alpha = a, dy = -t * .12f, reveal = base.reveal)
                "slideDown" -> TitlePose(alpha = a, dy = t * .12f, reveal = base.reveal)
                "slideLeft" -> TitlePose(alpha = a, dx = -t * .25f, reveal = base.reveal)
                "slideRight" -> TitlePose(alpha = a, dx = t * .25f, reveal = base.reveal)
                "scale" -> TitlePose(alpha = a, scale = 1 - .3f * t, reveal = base.reveal)
                else -> TitlePose(alpha = a, reveal = base.reveal)
            }
        }
    }
}

/** Which characters are visible when a reveal is [reveal] of the way done. */
object TitleReveal {
    fun units(text: String, byWord: Boolean): Int =
        if (byWord) text.split(Regex("\\s+")).count { it.isNotEmpty() } else text.count { !it.isWhitespace() }

    fun shown(reveal: Float, count: Int): Int = if (reveal >= 1f) count else ceil(reveal * count).toInt().coerceIn(0, count)

    /** Exclusive end index into [text] of the visible part. */
    fun endIndex(text: String, shownUnits: Int, byWord: Boolean): Int {
        if (shownUnits <= 0) return 0
        var seen = 0
        var i = 0
        while (i < text.length) {
            if (byWord) {
                while (i < text.length && text[i].isWhitespace()) i++
                if (i >= text.length) break
                while (i < text.length && !text[i].isWhitespace()) i++
                seen++
                if (seen == shownUnits) return i
            } else {
                if (!text[i].isWhitespace()) { seen++; if (seen == shownUnits) return i + 1 }
                i++
            }
        }
        return text.length
    }
}
