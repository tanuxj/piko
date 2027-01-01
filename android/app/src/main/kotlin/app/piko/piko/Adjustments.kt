package app.piko.piko

import androidx.media3.common.Effect
import kotlin.math.max
import kotlin.math.min

/**
 * A look applied to everything underneath it for a stretch of the timeline, like an adjustment layer in a desktop editor.
 * Exposure is in stops; contrast, saturation and warmth are -1..1 offsets; vignette is 0..1.
 */
data class AdjustmentLayer(
    val startMs: Long, val endMs: Long, val fadeMs: Int,
    val exposure: Float, val contrast: Float, val saturation: Float, val warmth: Float, val vignette: Float,
    /** Keyframes in ms from [startMs]: color.exposure/contrast/saturation/warmth and vignette. */
    val keys: PropTracks = PropTracks.NONE,
) {
    init {
        require(startMs >= 0 && endMs > startMs && endMs - startMs <= 86_400_000L) { "Invalid adjustment time range." }
        require(fadeMs in 0..5000) { "Invalid adjustment fade." }
        require(exposure.isFinite() && exposure in -2f..2f) { "Invalid exposure." }
        require(listOf(contrast, saturation, warmth).all { it.isFinite() && it in -1f..1f }) { "Invalid adjustment value." }
        require(vignette.isFinite() && vignette in 0f..1f) { "Invalid vignette." }
        require(keys.tracks.keys.all { it in PROPS }) { "Unknown animated property." }
    }

    /** exposure, contrast, saturation, warmth, vignette at timeline [ms], keyframes applied. */
    fun valuesAt(ms: Long): FloatArray {
        val local = (ms - startMs).toDouble()
        return floatArrayOf(keys.at("color.exposure", local, exposure), keys.at("color.contrast", local, contrast),
            keys.at("color.saturation", local, saturation), keys.at("color.warmth", local, warmth), keys.at("vignette", local, vignette))
    }

    val isNeutral: Boolean get() = keys.isEmpty && exposure == 0f && contrast == 0f && saturation == 0f && warmth == 0f && vignette == 0f

    /** 0 outside the layer, ramping up over [fadeMs] at the start and down at the end (never more than half the length each). */
    fun gate(ms: Long): Float {
        if (ms < startMs || ms >= endMs) return 0f
        val ramp = min(fadeMs.toLong(), (endMs - startMs) / 2)
        if (ramp <= 0) return 1f
        val up = min(1f, (ms - startMs).toFloat() / ramp)
        val down = min(1f, (endMs - ms).toFloat() / ramp)
        val t = max(0f, min(up, down))
        return t * t * (3 - 2 * t)
    }

    companion object {
        val PROPS = setOf("color.exposure", "color.contrast", "color.saturation", "color.warmth", "vignette")

        fun listFromMap(value: Any?): List<AdjustmentLayer> {
            if (value == null) return emptyList()
            require(value is List<*> && value.size <= 20) { "Invalid adjustments." }
            return value.map { item ->
                require(item is Map<*, *>) { "Invalid adjustment." }
                fun num(k: String, d: Double): Double {
                    val v = item[k] ?: return d
                    require(v is Number && v.toDouble().isFinite()) { "Invalid adjustment $k." }
                    return v.toDouble()
                }
                val start = num("startMs", -1.0).toLong()
                AdjustmentLayer(start, num("endMs", -1.0).toLong(), num("fadeMs", 0.0).toInt(), num("exposure", 0.0).toFloat(),
                    num("contrast", 0.0).toFloat(), num("saturation", 0.0).toFloat(), num("warmth", 0.0).toFloat(), num("vignette", 0.0).toFloat(),
                    PropTracks.fromMap(item["keys"]))
            }
        }
    }
}

object Adjustments {
    /** One GPU pass per layer, placed first among the whole-video effects so titles and the logo sit on top. */
    fun effects(layers: List<AdjustmentLayer>): List<Effect> = layers.filterNot { it.isNeutral }.map { l ->
        ParamFx(ShaderLib.ADJUST) { us ->
            val ms = us / 1000
            val v = l.valuesAt(ms)
            floatArrayOf(v[0], v[1], v[2], v[3], l.gate(ms), v[4], 0f, 0f)
        }
    }
}
