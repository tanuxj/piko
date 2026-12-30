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

    companion object {
        fun fromMap(values: Map<String, Any?>?): ClipColor {
            if (values == null) return ClipColor()
            fun value(key: String) = requireNotNull(values[key] as? Number) {
                "Missing color adjustment: $key"
            }.toFloat()
            return ClipColor(value("exposure"), value("contrast"), value("saturation"), value("warmth"))
        }
    }
}
