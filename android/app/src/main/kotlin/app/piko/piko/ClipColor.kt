package app.piko.piko

import kotlin.math.pow

/** User controls are neutral at zero; contrast avoids the singular +1 endpoint. */
data class ClipColor(
    val exposure: Float = 0f,
    val contrast: Float = 0f,
    val saturation: Float = 0f,
    val warmth: Float = 0f,
) {
    init {
        require(exposure.isFinite() && exposure in -2f..2f) { "Invalid exposure." }
        require(listOf(contrast, saturation, warmth).all { it.isFinite() && it in -1f..1f }) {
            "Invalid color adjustments."
        }
    }

    // Gains use Media3's working RGB space (SDR code values in the verified
    // pipeline). These are creative adjustments, not calibrated camera values.
    val exposureScale: Float get() = 2f.pow(exposure)
    val redScale: Float get() = exposureScale * (1f + 0.2f * warmth)
    val greenScale: Float get() = exposureScale
    val blueScale: Float get() = exposureScale * (1f - 0.2f * warmth)
    val mediaContrast: Float get() = contrast * 0.5f

    /** Media3's Contrast factor for [mediaContrast]; the animated pass uses the same formula. */
    val contrastFactor: Float get() = (1f + mediaContrast) / (1.0001f - mediaContrast)

    /** Uniforms for [ShaderLib.COLOR_ADJUST]: channel gains, contrast factor, saturation shift. */
    fun params(): FloatArray = floatArrayOf(redScale, greenScale, blueScale, contrastFactor, saturation, 0f, 0f, 0f)

    /** This adjustment with keyed values at source time [ms] in place of the resting ones (clamped: springy easings overshoot). */
    fun at(anim: PropTracks, ms: Double): ClipColor = ClipColor(
        anim.at("color.exposure", ms, exposure).coerceIn(-2f, 2f), anim.at("color.contrast", ms, contrast).coerceIn(-1f, 1f),
        anim.at("color.saturation", ms, saturation).coerceIn(-1f, 1f), anim.at("color.warmth", ms, warmth).coerceIn(-1f, 1f))

    companion object {
        val PROPS = listOf("color.exposure", "color.contrast", "color.saturation", "color.warmth")
        fun fromMap(values: Map<String, Any?>?): ClipColor {
            if (values == null) return ClipColor()
            fun value(key: String) = requireNotNull(values[key] as? Number) {
                "Missing color adjustment: $key"
            }.toFloat()
            return ClipColor(value("exposure"), value("contrast"), value("saturation"), value("warmth"))
        }
    }
}
