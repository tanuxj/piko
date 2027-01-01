package app.piko.piko

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.pow
import kotlin.math.sin

/** One keyframe. [ms] is source time, so trimming and splitting keep animation attached to the footage. */
data class Key(val ms: Long, val value: Float, val interp: String = "linear", val bz: List<Float>? = null) {
    init {
        require(ms >= 0) { "Invalid keyframe time." }
        require(value.isFinite()) { "Invalid keyframe value." }
        require(interp in Easing.TYPES) { "Invalid interpolation." }
        require((interp == "bezier") == (bz != null)) { "Bezier handles must go with the bezier type." }
        bz?.let { require(it.size == 4 && it.all(Float::isFinite) && it[0] in 0f..1f && it[2] in 0f..1f) { "Invalid bezier handles." } }
    }
}

/** Easing curves applied to a 0..1 segment progress. The Dart twin in keyframes.dart must match. */
object Easing {
    val TYPES = setOf("linear", "hold", "easeIn", "easeOut", "easeInOut", "smooth", "overshoot", "bounce", "elastic", "spring", "bezier")

    fun apply(type: String, bz: List<Float>?, t0: Float): Float {
        val t = t0.coerceIn(0f, 1f)
        return when (type) {
            "linear" -> t
            "hold" -> if (t >= 1f) 1f else 0f
            "easeIn" -> t * t * t
            "easeOut" -> 1f - (1f - t).pow(3)
            "easeInOut" -> if (t < .5f) 4f * t * t * t else 1f - (-2f * t + 2f).pow(3) / 2f
            "smooth" -> t * t * t * (t * (6f * t - 15f) + 10f)
            "overshoot" -> { val c1 = 1.70158f; val c3 = c1 + 1f; 1f + c3 * (t - 1f).pow(3) + c1 * (t - 1f).pow(2) }
            "bounce" -> bounce(t)
            "elastic" -> if (t == 0f || t == 1f) t else (2.0.pow(-10.0 * t) * sin((t * 10.0 - 0.75) * (2.0 * PI / 3.0)) + 1.0).toFloat()
            "spring" -> if (t >= 1f) 1f else (1.0 - kotlin.math.exp(-6.0 * t) * kotlin.math.cos(10.0 * t)).toFloat()
            "bezier" -> bezier(requireNotNull(bz), t)
            else -> throw IllegalArgumentException("Invalid interpolation.")
        }
    }

    private fun bounce(t: Float): Float {
        val n = 7.5625f; val d = 2.75f
        return when {
            t < 1f / d -> n * t * t
            t < 2f / d -> { val u = t - 1.5f / d; n * u * u + .75f }
            t < 2.5f / d -> { val u = t - 2.25f / d; n * u * u + .9375f }
            else -> { val u = t - 2.625f / d; n * u * u + .984375f }
        }
    }

    /** CSS-style cubic-bezier(x1, y1, x2, y2) easing: solve x(s) = t, return y(s). */
    fun bezier(p: List<Float>, t: Float): Float {
        val (x1, y1, x2, y2) = p
        fun cx(s: Float) = 3f * (1 - s) * (1 - s) * s * x1 + 3f * (1 - s) * s * s * x2 + s * s * s
        fun cy(s: Float) = 3f * (1 - s) * (1 - s) * s * y1 + 3f * (1 - s) * s * s * y2 + s * s * s
        var lo = 0f; var hi = 1f
        repeat(30) { val mid = (lo + hi) / 2; if (cx(mid) < t) lo = mid else hi = mid }
        return cy((lo + hi) / 2)
    }
}

/** Animated properties and their allowed ranges. */
object AnimProps {
    val RANGES = mapOf("x" to (-1f..1f), "y" to (-1f..1f), "scale" to (.1f..4f), "rotation" to (-360f..360f), "opacity" to (0f..1f),
        // Audio: a gain multiplier on the clip volume, and stereo position.
        "volume" to (0f..2f), "pan" to (-1f..1f),
        // Mask shape animation.
        "mask.x" to (0f..1f), "mask.y" to (0f..1f), "mask.w" to (.02f..2f), "mask.h" to (.02f..2f),
        "mask.rot" to (-180f..180f), "mask.feather" to (0f..1f),
        // Adjust (colour) animation: the same ranges as the static controls.
        "color.exposure" to (-2f..2f), "color.contrast" to (-1f..1f), "color.saturation" to (-1f..1f), "color.warmth" to (-1f..1f),
        // Adjustment layers also animate their vignette.
        "vignette" to (0f..1f),
        // How much of the clip's grade shows (see GradeMix).
        "grade.mix" to (0f..1f))
    fun isAllowed(prop: String) = prop in RANGES || Regex("""fx[0-7]\.[ab]""").matches(prop)
    fun range(prop: String): ClosedFloatingPointRange<Float> = RANGES[prop] ?: (0f..1f)
}

class PropTracks(val tracks: Map<String, List<Key>>) {
    init {
        for ((prop, keys) in tracks) {
            require(AnimProps.isAllowed(prop)) { "Unknown animated property: $prop" }
            require(keys.size in 1..MAX_KEYS) { "Invalid keyframe count." }
            require(keys.zipWithNext().all { (a, b) -> b.ms > a.ms }) { "Keyframes must be in time order." }
            val r = AnimProps.range(prop)
            require(keys.all { it.value in r }) { "Keyframe value out of range." }
        }
    }
    val isEmpty: Boolean get() = tracks.isEmpty()
    fun has(prop: String) = tracks.containsKey(prop)

    /** Value of [prop] at source time [ms], or [fallback] when it is not animated. */
    fun at(prop: String, ms: Double, fallback: Float): Float {
        val keys = tracks[prop] ?: return fallback
        if (ms <= keys.first().ms) return keys.first().value
        if (ms >= keys.last().ms) return keys.last().value
        var i = 0
        while (i < keys.size - 2 && ms >= keys[i + 1].ms) i++
        val a = keys[i]; val b = keys[i + 1]
        val t = ((ms - a.ms) / (b.ms - a.ms)).toFloat()
        return a.value + (b.value - a.value) * Easing.apply(a.interp, a.bz, t)
    }

    companion object {
        /** Same as ClipAnim.maxKeysPerTrack in Dart: room for a tracked path. */
        const val MAX_KEYS = 256
        val NONE = PropTracks(emptyMap())
        /** What a text, sticker or overlay layer may animate. */
        val ITEM_PROPS = setOf("x", "y", "scale", "rotation", "opacity")

        /** Mask shape properties, which an overlay layer may also animate. */
        val MASK_PROPS = setOf("mask.x", "mask.y", "mask.w", "mask.h", "mask.rot", "mask.feather")

        /** Keyframes of a text, sticker or overlay layer: only [ITEM_PROPS] (and [extra]). */
        fun forItem(raw: Any?, extra: Set<String> = emptySet()): PropTracks = fromMap(raw).also { t ->
            require(t.tracks.keys.all { it in ITEM_PROPS || it in extra }) { "Unknown animated property." }
        }
        @Suppress("UNCHECKED_CAST")
        fun fromMap(raw: Any?): PropTracks {
            val m = raw as? Map<String, Any?> ?: return NONE
            return PropTracks(m.mapValues { (_, v) ->
                (v as List<Map<String, Any?>>).map {
                    Key((it["ms"] as Number).toLong(), (it["v"] as Number).toFloat(), it["i"] as? String ?: "linear",
                        (it["bz"] as? List<Number>)?.map { n -> n.toFloat() })
                }
            })
        }
    }
}

/** Maps composition time to the clip's source time (speed aware). */
class ClipClock(private val clipStartUs: Long, private val sourceInMs: Long, private val speed: ClipTime) {
    fun sourceMs(timeUs: Long): Double = speed.sourceUs(timeUs.toDouble() - clipStartUs) / 1000.0 + sourceInMs
}
