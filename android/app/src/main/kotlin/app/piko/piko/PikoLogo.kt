package app.piko.piko

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.media3.common.OverlaySettings
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.BitmapOverlay
import androidx.media3.effect.StaticOverlaySettings
import java.io.File

/** A brand logo pinned to a corner of the whole video. */
data class LogoSpec(val path: String, val corner: String, val scale: Float, val opacity: Float) {
    init {
        require(path.isNotEmpty())
        require(corner in CORNERS) { "Invalid logo corner." }
        require(scale.isFinite() && scale in .05f..0.4f) { "Invalid logo size." }
        require(opacity.isFinite() && opacity in .1f..1f) { "Invalid logo opacity." }
    }
    companion object {
        val CORNERS = setOf("topLeft", "topRight", "bottomLeft", "bottomRight")
        fun fromMap(m: Map<String, Any?>?): LogoSpec? {
            if (m == null) return null
            return LogoSpec(m["path"] as String, m["corner"] as? String ?: "topRight",
                (m["scale"] as? Number)?.toFloat() ?: .16f, (m["opacity"] as? Number)?.toFloat() ?: .9f)
        }
    }
}

object LogoLayout {
    const val MARGIN = .05f

    /** (backgroundAnchor, overlayAnchor) so the logo's matching corner sits [MARGIN] inside the frame. */
    fun anchors(corner: String): Pair<Pair<Float, Float>, Pair<Float, Float>> {
        require(corner in LogoSpec.CORNERS)
        val x = if (corner.endsWith("Left")) -1f else 1f
        val y = if (corner.startsWith("top")) 1f else -1f
        return (x * (1f - MARGIN) to y * (1f - MARGIN)) to (x to y)
    }

    /** Scale that makes a logo [bitmapWidth] px wide cover [fraction] of a frame [frameWidth] px wide. */
    fun scaleFor(bitmapWidth: Int, frameWidth: Int, fraction: Float): Float {
        require(bitmapWidth > 0 && frameWidth > 0)
        return fraction * frameWidth / bitmapWidth
    }

    /** Power-of-two downsample so a huge logo never fills memory. */
    fun sampleSize(width: Int, height: Int, maxEdge: Int = 1024): Int {
        var sample = 1
        while (maxOf(width, height) / sample > maxEdge) sample *= 2
        return sample
    }
}

@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
class PikoLogoOverlay(spec: LogoSpec, frameWidth: Int, frameHeight: Int) : BitmapOverlay() {
    private val bitmap: Bitmap
    private val settings: OverlaySettings
    init {
        val file = File(spec.path)
        require(file.isFile) { "The brand logo file is missing." }
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(spec.path, bounds)
        require(bounds.outWidth > 0 && bounds.outHeight > 0) { "The brand logo could not be read." }
        val options = BitmapFactory.Options().apply { inSampleSize = LogoLayout.sampleSize(bounds.outWidth, bounds.outHeight) }
        bitmap = requireNotNull(BitmapFactory.decodeFile(spec.path, options)) { "The brand logo could not be read." }
        val scale = LogoLayout.scaleFor(bitmap.width, frameWidth, spec.scale)
        val (background, overlay) = LogoLayout.anchors(spec.corner)
        // The overlay is sized relative to the frame: scale is in output pixels per bitmap pixel.
        settings = StaticOverlaySettings.Builder().setAlphaScale(spec.opacity)
            .setBackgroundFrameAnchor(background.first, background.second)
            .setOverlayFrameAnchor(overlay.first, overlay.second)
            .setScale(scale, scale).build()
    }
    override fun getBitmap(presentationTimeUs: Long): Bitmap = bitmap
    override fun getOverlaySettings(presentationTimeUs: Long): OverlaySettings = settings
}
