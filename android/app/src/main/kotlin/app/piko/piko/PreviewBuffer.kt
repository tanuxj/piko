package app.piko.piko

import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * The preview surface's buffer size. Tool panels and the keyboard resize the
 * preview but keep its shape; a buffer that keeps its size is then scaled by the
 * system, so a paused picture follows the new size at once. A new shape (another
 * aspect ratio) gets a new buffer, at least as wide as the screen so the
 * full-screen preview stays sharp.
 */
object PreviewBuffer {
    /** Aspect ratios closer than this count as the same shape (layout rounding). */
    private const val SAME_SHAPE = 0.01f

    /** The buffer for a preview laid out at [w]x[h], or null to keep [current]. */
    fun sizeFor(current: Pair<Int, Int>?, w: Int, h: Int, screenWidth: Int): Pair<Int, Int>? {
        if (w <= 0 || h <= 0) return null
        if (current != null && abs(w.toFloat() / h - current.first.toFloat() / current.second) < SAME_SHAPE) return null
        val scale = maxOf(1f, screenWidth.toFloat() / maxOf(w, h))
        // Even sizes: some encoders and GPUs round odd buffer sizes.
        fun even(v: Float) = (v.roundToInt() / 2 * 2).coerceAtLeast(2)
        return even(w * scale) to even(h * scale)
    }
}
