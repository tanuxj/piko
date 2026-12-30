package app.piko.piko

import android.graphics.Bitmap
import android.graphics.Color
import androidx.media3.common.OverlaySettings
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.BitmapOverlay
import androidx.media3.effect.StaticOverlaySettings

/** A full-frame colour whose opacity follows a join's flash (film burn, glitch). */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
class TransitionFlashOverlay(private val timeline: TransitionTimeline, private val channel: Int,
    private val width: Int, private val height: Int) : BitmapOverlay() {
    private val bitmaps = HashMap<Int, Bitmap>()
    private fun solid(color: Int) = bitmaps.getOrPut(color) {
        Bitmap.createBitmap(SIZE, SIZE, Bitmap.Config.ARGB_8888).also { it.eraseColor(color) }
    }
    private fun colorAt(timeUs: Long): Int = when (channel) {
        TransitionFx.FLASH_BURN -> Color.rgb(255, 150, 50)
        TransitionFx.FLASH_MAGENTA -> Color.rgb(255, 40, 200)
        TransitionFx.FLASH_COLOR -> timeline.flashColor(timeUs) or (0xFF shl 24)
        else -> Color.rgb(40, 230, 255)
    }
    private val hidden = StaticOverlaySettings.Builder().setAlphaScale(0f).build()
    override fun getBitmap(presentationTimeUs: Long): Bitmap = solid(colorAt(presentationTimeUs))
    override fun getOverlaySettings(presentationTimeUs: Long): OverlaySettings {
        val alpha = timeline.flashAlpha(channel, presentationTimeUs)
        if (alpha <= 0f) return hidden
        return StaticOverlaySettings.Builder().setAlphaScale(alpha.coerceIn(0f, 1f))
            .setScale(width.toFloat() / SIZE, height.toFloat() / SIZE).build()
    }
    private companion object { const val SIZE = 16 }
}
