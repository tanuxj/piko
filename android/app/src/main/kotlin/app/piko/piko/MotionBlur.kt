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
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.roundToLong
import kotlin.math.sin

/**
 * Motion blur for a clip whose pose moves (keyed position, scale or turn, or a Motion preset). Instead of placing
 * the picture once per frame, the pass averages it over a shutter centred on the frame, as a film camera would.
 * The pose at the start, middle and end of the shutter is joined by a quadratic, so arcs and eases bend the smear.
 * Poses are row-major 3x3 matrices in normalised device coordinates: output = pose · input.
 */
object MotionBlur {
    /** The shutter at amount 1, in µs: two frames at 30 fps. */
    const val MAX_SHUTTER_US = 66_667L

    /** Most texture reads per pixel. */
    const val MAX_TAPS = 48

    /** Output pixels between taps that still read as one smooth smear. */
    const val TAP_SPACING = 1.5

    /** With taps further apart than this (a very fast move), each pixel shifts its taps so steps turn into grain. */
    const val JITTER_SPACING = 2.5

    fun shutterUs(amount: Double): Long = (amount.coerceIn(0.0, 1.0) * MAX_SHUTTER_US).roundToLong()

    /**
     * The clip pose: scale [zoom] (mirrored when [flip]), a clockwise turn of [turnDeg] done in pixel space so a
     * non-square canvas does not shear, then a move of [x], [y] (-1..1 across the frame, y up). Matches the
     * placement the clip has always had: postScale, then the turn, then postTranslate(x, -y).
     */
    fun pose(zoom: Double, flip: Boolean, turnDeg: Double, x: Double, y: Double, aspect: Double): DoubleArray {
        val r = turnDeg * PI / 180
        val c = cos(r)
        val s = sin(r)
        val sx = if (flip) -zoom else zoom
        return doubleArrayOf(
            c * sx, zoom * s / aspect, x,
            -aspect * s * sx, c * zoom, -y,
            0.0, 0.0, 1.0,
        )
    }

    /** Inverse of a row-major 3x3 affine matrix. */
    fun invert(m: DoubleArray): DoubleArray {
        val det = m[0] * m[4] - m[1] * m[3]
        require(abs(det) > 1e-12) { "The clip pose cannot be undone." }
        val a = m[4] / det
        val b = -m[1] / det
        val c = -m[3] / det
        val d = m[0] / det
        return doubleArrayOf(a, b, -(a * m[2] + b * m[5]), c, d, -(c * m[2] + d * m[5]), 0.0, 0.0, 1.0)
    }

    fun times(a: DoubleArray, b: DoubleArray): DoubleArray = DoubleArray(9) { i ->
        val r = i / 3
        val k = i % 3
        a[r * 3] * b[k] + a[r * 3 + 1] * b[3 + k] + a[r * 3 + 2] * b[6 + k]
    }

    private fun apply(m: DoubleArray, x: Double, y: Double) =
        doubleArrayOf(m[0] * x + m[1] * y + m[2], m[3] * x + m[4] * y + m[5])

    /**
     * What the shader needs for one frame. Sampling point u (0..1 across the shutter) of output position o reads
     * the input at (a + u·(b + u·c))·o. [taps] is how many points a pixel averages; [jitter] is 1 when they are
     * far enough apart to show steps.
     */
    class Plan(val a: DoubleArray, val b: DoubleArray, val c: DoubleArray, val taps: Int, val jitter: Boolean) {
        /** The input position read at point [u] of the shutter for output position (x, y). */
        fun read(u: Double, x: Double, y: Double): DoubleArray {
            val m = DoubleArray(9) { a[it] + u * (b[it] + u * c[it]) }
            return apply(m, x, y)
        }
    }

    /**
     * The inverse pose across a shutter of [shutterUs] centred on [tUs], as a quadratic in u (0..1 across the
     * shutter): a + u·(b + u·c), through the start, middle and end.
     */
    fun curve(pose: (Long) -> DoubleArray, tUs: Long, shutterUs: Long): Array<DoubleArray> {
        val half = shutterUs / 2
        val n0 = invert(pose(tUs - half))
        val nm = invert(pose(tUs))
        val n1 = invert(pose(tUs + half))
        return arrayOf(
            n0,
            DoubleArray(9) { -3 * n0[it] + 4 * nm[it] - n1[it] },
            DoubleArray(9) { 2 * n0[it] - 4 * nm[it] + 2 * n1[it] },
        )
    }

    /** How many points to average for content that travels [reach] output pixels, and whether to jitter them. */
    fun taps(reach: Double): Pair<Int, Boolean> {
        val taps = ceil(reach / TAP_SPACING).toInt().coerceIn(1, MAX_TAPS)
        return taps to (reach / taps > JITTER_SPACING)
    }

    /** The plan for the frame at [tUs] (composition time) under a shutter of [shutterUs]. */
    fun plan(pose: (Long) -> DoubleArray, tUs: Long, shutterUs: Long, width: Int, height: Int): Plan {
        val mid = pose(tUs)
        val (a, b, c) = curve(pose, tUs, shutterUs)
        // How far the content under the frame's corners and centre travels across the shutter, in output pixels.
        val curve = Plan(a, b, c, 1, false)
        var reach = 0.0
        for ((x, y) in listOf(0.0 to 0.0, -1.0 to -1.0, 1.0 to -1.0, -1.0 to 1.0, 1.0 to 1.0)) {
            var last: DoubleArray? = null
            var path = 0.0
            for (k in 0..4) {
                val q = curve.read(k / 4.0, x, y)
                val p = apply(mid, q[0], q[1])
                last?.let { path += hypot((p[0] - it[0]) * width / 2, (p[1] - it[1]) * height / 2) }
                last = p
            }
            reach = maxOf(reach, path)
        }
        val (taps, jitter) = taps(reach)
        return Plan(a, b, c, taps, jitter)
    }

    /** A row-major matrix as GL wants a mat3: column by column. */
    fun columns(m: DoubleArray) = floatArrayOf(
        m[0].toFloat(), m[3].toFloat(), m[6].toFloat(),
        m[1].toFloat(), m[4].toFloat(), m[7].toFloat(),
        m[2].toFloat(), m[5].toFloat(), m[8].toFloat(),
    )

    const val FRAGMENT = """
precision highp float;
varying vec2 vTexSamplingCoord;
uniform sampler2D uTexSampler;
uniform mat3 uA;   // inverse pose at the shutter start: output position -> input position
uniform mat3 uB;   // and the linear and
uniform mat3 uC;   // square terms through the middle and end of the shutter
uniform float uTaps;
uniform float uJitter;
const int MAX_TAPS = 48;
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void main() {
  vec3 o = vec3(vTexSamplingCoord * 2.0 - 1.0, 1.0);
  vec2 a = (uA * o).xy;
  vec2 b = (uB * o).xy;
  vec2 c = (uC * o).xy;
  vec4 sum = vec4(0.0);
  for (int i = 0; i < MAX_TAPS; i++) {
    if (float(i) >= uTaps) break;
    float j = uJitter * (hash(gl_FragCoord.xy + float(i) * 7.13) - 0.5);
    float u = (float(i) + 0.5 + j) / uTaps;
    vec2 uv = (a + u * (b + u * c)) * 0.5 + 0.5;
    // Outside the picture there is nothing, as with the plain pose.
    float inside = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
    sum += inside * texture2D(uTexSampler, clamp(uv, 0.0, 1.0));
  }
  gl_FragColor = sum / uTaps;
}
"""
}

/** Places the clip at [pose] (row-major NDC matrix for a composition time) blurred over a shutter of [shutterUs]. */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
class MotionBlurFx(private val pose: (Long) -> DoubleArray, private val shutterUs: Long) : GlEffect {
    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram =
        MotionBlurProgram(pose, shutterUs, useHdr)
}

@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
private class MotionBlurProgram(
    private val pose: (Long) -> DoubleArray,
    private val shutterUs: Long,
    useHdr: Boolean,
) : BaseGlShaderProgram(useHdr, 1) {
    private val program = GlProgram(ShaderLib.VERTEX, MotionBlur.FRAGMENT).also {
        it.setBufferAttribute("aFramePosition", GlUtil.getNormalizedCoordinateBounds(), GlUtil.HOMOGENEOUS_COORDINATE_VECTOR_SIZE)
    }
    private var width = 1
    private var height = 1

    override fun configure(inputWidth: Int, inputHeight: Int): Size {
        width = inputWidth
        height = inputHeight
        return Size(inputWidth, inputHeight)
    }

    override fun drawFrame(inputTexId: Int, presentationTimeUs: Long) {
        val plan = MotionBlur.plan(pose, presentationTimeUs, shutterUs, width, height)
        program.use()
        program.setSamplerTexIdUniform("uTexSampler", inputTexId, 0)
        program.setFloatsUniform("uA", MotionBlur.columns(plan.a))
        program.setFloatsUniform("uB", MotionBlur.columns(plan.b))
        program.setFloatsUniform("uC", MotionBlur.columns(plan.c))
        program.setFloatUniform("uTaps", plan.taps.toFloat())
        program.setFloatUniform("uJitter", if (plan.jitter) 1f else 0f)
        program.bindAttributesAndUniforms()
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        GlUtil.checkGlError()
    }

    override fun release() {
        super.release()
        program.delete()
    }
}
