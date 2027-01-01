package app.piko.piko

import android.content.Context
import android.opengl.GLES20
import androidx.media3.common.util.GlProgram
import androidx.media3.common.util.GlUtil
import androidx.media3.common.util.Size
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.BaseGlShaderProgram
import androidx.media3.effect.GlEffect
import androidx.media3.effect.GlShaderProgram
import androidx.media3.common.Effect
import kotlin.math.PI

/**
 * A shape that decides where a clip is visible. Coordinates are fractions of the frame; angles in degrees.
 * A "pen" mask is a free shape: [points] are its corners (x, y, x, y, ...) in the mask box, -1..1 across it
 * with y up, so the box's place, size and angle move the whole shape.
 */
data class ClipMask(
    val shape: String = "rect",
    val x: Float = .5f, val y: Float = .5f, val w: Float = .6f, val h: Float = .6f,
    val rotation: Float = 0f, val feather: Float = .1f, val invert: Boolean = false, val strength: Float = 1f,
    val points: List<Float> = emptyList(), val smooth: Boolean = true,
) {
    init {
        require(shape in SHAPES) { "Unknown mask shape: $shape" }
        require(x in 0f..1f && y in 0f..1f && w in .02f..2f && h in .02f..2f) { "Mask position or size is out of range." }
        require(rotation in -180f..180f && feather in 0f..1f && strength in 0f..1f) { "Mask settings are out of range." }
        if (shape == "pen") {
            require(points.size % 2 == 0 && points.size / 2 in 3..PenMask.MAX_POINTS) { "A pen mask needs 3 to 16 points." }
            require(points.all { it.isFinite() && it in -1f..1f }) { "A pen mask point is out of range." }
        }
    }
    companion object {
        val SHAPES = listOf("rect", "ellipse", "linear", "band", "pen")
        fun fromMap(value: Any?): ClipMask? {
            if (value == null) return null
            require(value is Map<*, *>) { "Invalid mask." }
            fun num(key: String, default: Float): Float {
                val v = value[key] ?: return default
                require(v is Number && v.toDouble().isFinite()) { "Invalid mask $key." }
                return v.toFloat()
            }
            val shape = value["shape"] as? String ?: "rect"
            val points = if (shape != "pen") emptyList() else {
                val raw = value["points"]
                require(raw is List<*>) { "A pen mask needs its points." }
                raw.flatMap { pt ->
                    require(pt is List<*> && pt.size == 2 && pt.all { it is Number }) { "Invalid pen mask point." }
                    pt.map { (it as Number).toFloat() }
                }
            }
            return ClipMask(shape, num("x", .5f), num("y", .5f), num("w", .6f), num("h", .6f), num("rot", 0f),
                num("feather", .1f), value["invert"] as? Boolean ?: false, num("strength", 1f),
                points, value["smooth"] as? Boolean ?: true)
        }
    }
}

/** Removes one colour (green or blue screen) so what is behind shows through. */
data class ChromaKey(val argb: Int, val similarity: Float = .4f, val smoothness: Float = .25f, val spill: Float = .5f) {
    init { require(similarity in 0f..1f && smoothness in 0f..1f && spill in 0f..1f) { "Chroma key settings are out of range." } }
    val r get() = ((argb shr 16) and 0xFF) / 255f
    val g get() = ((argb shr 8) and 0xFF) / 255f
    val b get() = (argb and 0xFF) / 255f
    companion object {
        fun fromMap(value: Any?): ChromaKey? {
            if (value == null) return null
            require(value is Map<*, *>) { "Invalid chroma key." }
            val color = value["color"]
            require(color is Number) { "Chroma key needs a colour." }
            fun num(key: String, default: Float): Float {
                val v = value[key] ?: return default
                require(v is Number && v.toDouble().isFinite()) { "Invalid chroma key $key." }
                return v.toFloat()
            }
            return ChromaKey(color.toLong().toInt(), num("sim", .4f), num("smooth", .25f), num("spill", .5f))
        }
    }
}

/** Picks one range of colours and changes only those (secondary colour correction). Angles are degrees. */
data class ClipQualifier(
    val hue: Float = 120f, val width: Float = 30f, val softness: Float = .5f, val satFloor: Float = .15f,
    val hueShift: Float = 0f, val satGain: Float = 1f, val lumGain: Float = 0f,
) {
    init {
        require(hue in 0f..360f && width in 5f..180f && softness in 0f..1f && satFloor in 0f..1f) { "Colour selection is out of range." }
        require(hueShift in -180f..180f && satGain in 0f..2f && lumGain in -1f..1f) { "Colour adjustment is out of range." }
    }
    val isNeutral: Boolean get() = hueShift == 0f && satGain == 1f && lumGain == 0f
    companion object {
        fun fromMap(value: Any?): ClipQualifier? {
            if (value == null) return null
            require(value is Map<*, *>) { "Invalid colour selection." }
            fun num(key: String, default: Float): Float {
                val v = value[key] ?: return default
                require(v is Number && v.toDouble().isFinite()) { "Invalid colour selection $key." }
                return v.toFloat()
            }
            return ClipQualifier(num("hue", 120f), num("width", 30f), num("soft", .5f), num("floor", .15f),
                num("shift", 0f), num("sat", 1f), num("lum", 0f))
        }
    }
}

object Compositing {
    /** HSL secondary correction; runs before the clip's other finishing effects. */
    fun qualifier(q: ClipQualifier?): List<Effect> {
        if (q == null || q.isNeutral) return emptyList()
        return listOf(ParamFx(ShaderLib.QUALIFIER) { _ ->
            floatArrayOf(q.hue / 360f, q.width / 360f, q.softness, q.satFloor, q.hueShift / 360f, q.satGain, q.lumGain, 0f)
        })
    }

    /**
     * Key first, then mask, so a keyed clip can also be cropped to a shape. Both go last in a clip's chain.
     * [premultiply] is true on the main track (cut-out areas become black); the overlay compositor blends
     * straight colour itself, so overlay layers pass false.
     */
    fun effects(mask: ClipMask?, key: ChromaKey?, anim: PropTracks, clock: ClipClock, premultiply: Boolean = true): List<Effect> {
        val out = mutableListOf<Effect>()
        if (key != null) out.add(ParamFx(ShaderLib.CHROMA_KEY) { _ ->
            floatArrayOf(key.r, key.g, key.b, key.similarity, key.smoothness, key.spill, if (premultiply) 1f else 0f, 0f)
        })
        if (mask != null && mask.shape == "pen") {
            out.add(PenMaskFx(mask, anim, clock, premultiply))
        } else if (mask != null) {
            val shape = ClipMask.SHAPES.indexOf(mask.shape).toFloat()
            out.add(ParamFx(ShaderLib.MASK) { t ->
                val ms = clock.sourceMs(t)
                floatArrayOf(
                    anim.at("mask.x", ms, mask.x), anim.at("mask.y", ms, mask.y),
                    anim.at("mask.w", ms, mask.w), anim.at("mask.h", ms, mask.h),
                    (anim.at("mask.rot", ms, mask.rotation) * PI / 180).toFloat(),
                    anim.at("mask.feather", ms, mask.feather), (if (mask.invert) 1f else 0f) + (if (premultiply) 2f else 0f),
                    mask.strength + shape * 10f)
            })
        }
        return out
    }
}

/** A GPU pass with eight free floats (two vec4s), for effects that need more than amount and one setting. */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
class ParamFx(private val body: String, private val params: (Long) -> FloatArray) : GlEffect {
    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram = ParamFxProgram(body, params, useHdr)
}

@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
private class ParamFxProgram(body: String, private val params: (Long) -> FloatArray, useHdr: Boolean) : BaseGlShaderProgram(useHdr, 1) {
    private val program = GlProgram(ShaderLib.VERTEX, ShaderLib.paramFragment(body)).also {
        it.setBufferAttribute("aFramePosition", GlUtil.getNormalizedCoordinateBounds(), GlUtil.HOMOGENEOUS_COORDINATE_VECTOR_SIZE)
    }
    private var width = 1
    private var height = 1

    override fun configure(inputWidth: Int, inputHeight: Int): Size {
        width = inputWidth; height = inputHeight
        return Size(inputWidth, inputHeight)
    }

    override fun drawFrame(inputTexId: Int, presentationTimeUs: Long) {
        val p = params(presentationTimeUs)
        program.use()
        program.setSamplerTexIdUniform("uTexSampler", inputTexId, 0)
        program.setFloatsUniform("uA", floatArrayOf(p[0], p[1], p[2], p[3]))
        program.setFloatsUniform("uB", floatArrayOf(p[4], p[5], p[6], p[7]))
        program.setFloatUniform("uTime", (presentationTimeUs % 3_600_000_000L) / 1_000_000f)
        program.setFloatsUniform("uRes", floatArrayOf(width.toFloat(), height.toFloat()))
        program.bindAttributesAndUniforms()
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        GlUtil.checkGlError()
    }

    override fun release() {
        super.release()
        program.delete()
    }
}
