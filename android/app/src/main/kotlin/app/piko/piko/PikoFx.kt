package app.piko.piko

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RadialGradient
import android.graphics.Shader
import androidx.media3.common.Effect
import androidx.media3.common.OverlaySettings
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.BitmapOverlay
import androidx.media3.effect.GaussianBlur
import androidx.media3.effect.OverlayEffect
import androidx.media3.effect.SingleColorLut
import androidx.media3.effect.StaticOverlaySettings
import java.util.Random

/** Builds the Media3 effects for a clip's [ClipFx]. */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
object PikoFx {
    /** Colour filter; goes before the geometry transform. */
    fun look(fx: ClipFx): List<Effect> =
        if (fx.hasLook) listOf(SingleColorLut.createFromCube(FxLook.cube(fx.look, fx.lookAmount))) else emptyList()

    /**
     * The professional grade, baked to one LUT shared by preview and export. With a keyed
     * [GradeMix.PROP] the same table is blended with the ungraded picture each frame.
     */
    fun grade(grade: ClipGrade, anim: PropTracks = PropTracks.NONE, clock: ClipClock? = null,
              keys: List<Pair<Long, ClipGrade>> = emptyList()): List<Effect> = when {
        // Keyed grades replace the resting one; with keys that are all neutral there is nothing to draw.
        keys.isNotEmpty() && clock != null -> if (keys.all { it.second.isEmpty }) emptyList() else {
            val times = keys.map { it.first }.toLongArray()
            listOf(GradeKeysFx(keys.map { it.second.cube() }, { t -> GradeKeys.segment(times, clock.sourceMs(t)) }) { t ->
                GradeMix.amount(anim, clock.sourceMs(t))
            })
        }
        grade.isEmpty -> emptyList()
        clock != null && anim.has(GradeMix.PROP) -> listOf(GradeMixFx(grade.cube()) { t -> GradeMix.amount(anim, clock.sourceMs(t)) })
        else -> listOf(SingleColorLut.createFromCube(grade.cube()))
    }

    /** Blur, vignette and grain; these go after the frame is at canvas size. */
    fun finish(fx: ClipFx, width: Int, height: Int, seed: Long, stack: List<EffectInstance> = emptyList(),
        anim: PropTracks = PropTracks.NONE, clock: ClipClock = ClipClock(0, 0, ClipSpeed.NORMAL)): List<Effect> {
        val effects = mutableListOf<Effect>()
        // Stack order is render order; each entry is one GPU pass.
        stack.forEachIndexed { i, e ->
            if (e.enabled && (e.amount > 0f || anim.has("fx$i.a"))) {
                effects.add(if (e.id == "trail") TrailFx(e, i, anim, clock) else ShaderFx(e, i, anim, clock))
            }
        }
        if (fx.blur > 0f) effects.add(GaussianBlur(FxLook.blurSigma(fx.blur, width)))
        val overlays = mutableListOf<androidx.media3.effect.TextureOverlay>()
        if (fx.vignette > 0f) overlays.add(VignetteOverlay(fx.vignette, width, height))
        if (fx.grain > 0f) overlays.add(GrainOverlay(fx.grain, width, height, seed))
        if (overlays.isNotEmpty()) effects.add(OverlayEffect(overlays))
        return effects
    }

    private class VignetteOverlay(private val amount: Float, private val width: Int, private val height: Int) : BitmapOverlay() {
        private val bitmap = Bitmap.createBitmap(SIZE, SIZE, Bitmap.Config.ARGB_8888).also { bmp ->
            val half = SIZE / 2f
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = RadialGradient(half, half, half * 1.42f, intArrayOf(Color.TRANSPARENT, Color.TRANSPARENT, Color.argb(235, 0, 0, 0)),
                    floatArrayOf(0f, .45f, 1f), Shader.TileMode.CLAMP)
            }
            Canvas(bmp).drawRect(0f, 0f, SIZE.toFloat(), SIZE.toFloat(), paint)
        }
        private val settings = StaticOverlaySettings.Builder().setAlphaScale(FxLook.vignetteAlpha(amount))
            .setScale(width.toFloat() / SIZE, height.toFloat() / SIZE).build()
        override fun getBitmap(presentationTimeUs: Long): Bitmap = bitmap
        override fun getOverlaySettings(presentationTimeUs: Long): OverlaySettings = settings
        private companion object { const val SIZE = 128 }
    }

    private class GrainOverlay(amount: Float, private val width: Int, private val height: Int, seed: Long) : BitmapOverlay() {
        private val frames: List<Bitmap>
        init {
            val random = Random(seed)
            frames = List(FRAMES) {
                val pixels = IntArray(W * H) {
                    // Symmetric light/dark specks keep the average brightness unchanged.
                    val v = (random.nextGaussian() * .45).coerceIn(-1.0, 1.0)
                    val a = (Math.abs(v) * 255).toInt().coerceIn(0, 255)
                    Color.argb(a, if (v > 0) 255 else 0, if (v > 0) 255 else 0, if (v > 0) 255 else 0)
                }
                Bitmap.createBitmap(pixels, W, H, Bitmap.Config.ARGB_8888)
            }
        }
        private val settings = StaticOverlaySettings.Builder().setAlphaScale(FxLook.grainAlpha(amount))
            .setScale(width.toFloat() / W, height.toFloat() / H).build()
        override fun getBitmap(presentationTimeUs: Long): Bitmap = frames[FxLook.grainFrame(presentationTimeUs, FRAMES)]
        override fun getOverlaySettings(presentationTimeUs: Long): OverlaySettings = settings
        private companion object { const val FRAMES = 4; const val W = 270; const val H = 480 }
    }
}
