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
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin

/**
 * Motion blur for a video layer (an overlay on V2 and up). The compositor normally places a layer; with blur on,
 * the layer places itself instead: the last pass of its own chain draws it onto a transparent canvas-sized frame,
 * averaged over the shutter like [MotionBlur] does for clips, and the compositor lays that frame over 1:1.
 * Layers carry straight (not premultiplied) alpha, so colour is averaged weighted by alpha.
 */
object LayerBlur {
    /**
     * Where [p] puts the layer, as a row-major NDC matrix (layer -1..1 to canvas, y up): its size, a clockwise
     * turn done in pixel space, then its centre. The same placement the compositor makes from the pose.
     */
    fun pose(p: OverlayPose, aspect: Double): DoubleArray {
        val r = p.rotation * PI / 180
        val c = cos(r)
        val s = sin(r)
        return doubleArrayOf(
            p.width * c, p.height * s / aspect, p.centerX,
            -aspect * p.width * s, p.height * c, p.centerY,
            0.0, 0.0, 1.0,
        )
    }

    private val PROBES = listOf(0.0 to 0.0, -1.0 to -1.0, 1.0 to -1.0, -1.0 to 1.0, 1.0 to 1.0)

    /**
     * The plan for the frame at [tUs]: the shutter curve as for clips, with the number of reads set by how far the
     * layer's own corners and centre travel on a [width] x [height] canvas.
     */
    fun plan(pose: (Long) -> DoubleArray, tUs: Long, shutterUs: Long, width: Int, height: Int): MotionBlur.Plan {
        val (a, b, c) = MotionBlur.curve(pose, tUs, shutterUs)
        val half = shutterUs / 2
        val steps = (0..4).map { pose(tUs - half + shutterUs * it / 4) }
        var reach = 0.0
        for ((x, y) in PROBES) {
            var path = 0.0
            for (k in 1..4) {
                val m0 = steps[k - 1]
                val m1 = steps[k]
                val dx = (m1[0] - m0[0]) * x + (m1[1] - m0[1]) * y + (m1[2] - m0[2])
                val dy = (m1[3] - m0[3]) * x + (m1[4] - m0[4]) * y + (m1[5] - m0[5])
                path += hypot(dx * width / 2, dy * height / 2)
            }
            reach = maxOf(reach, path)
        }
        val (taps, jitter) = MotionBlur.taps(reach)
        return MotionBlur.Plan(a, b, c, taps, jitter)
    }

    const val FRAGMENT = """
precision highp float;
varying vec2 vTexSamplingCoord;
uniform sampler2D uTexSampler;
uniform mat3 uA;   // inverse placement at the shutter start: canvas position -> layer position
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
    // Around the layer the canvas is clear.
    float inside = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
    vec4 s = texture2D(uTexSampler, clamp(uv, 0.0, 1.0));
    float w = inside * s.a;
    sum += vec4(s.rgb * w, w);
  }
  gl_FragColor = sum.a > 0.0 ? vec4(sum.rgb / sum.a, sum.a / uTaps) : vec4(0.0);
}
"""
}

/** Draws a layer at [pose] (row-major NDC matrix for a composition time) onto a clear [width] x [height] frame, blurred over [shutterUs]. */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
class LayerBlurFx(
    private val pose: (Long) -> DoubleArray,
    private val shutterUs: Long,
    private val width: Int,
    private val height: Int,
) : GlEffect {
    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram =
        LayerBlurProgram(pose, shutterUs, width, height, useHdr)
}

@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
private class LayerBlurProgram(
    private val pose: (Long) -> DoubleArray,
    private val shutterUs: Long,
    private val width: Int,
    private val height: Int,
    useHdr: Boolean,
) : BaseGlShaderProgram(useHdr, 1) {
    private val program = GlProgram(ShaderLib.VERTEX, LayerBlur.FRAGMENT).also {
        it.setBufferAttribute("aFramePosition", GlUtil.getNormalizedCoordinateBounds(), GlUtil.HOMOGENEOUS_COORDINATE_VECTOR_SIZE)
    }

    override fun configure(inputWidth: Int, inputHeight: Int): Size = Size(width, height)

    override fun drawFrame(inputTexId: Int, presentationTimeUs: Long) {
        val plan = LayerBlur.plan(pose, presentationTimeUs, shutterUs, width, height)
        program.use()
        program.setSamplerTexIdUniform("uTexSampler", inputTexId, 0)
        program.setFloatsUniform("uA", MotionBlur.columns(plan.a))
        program.setFloatsUniform("uB", MotionBlur.columns(plan.b))
        program.setFloatsUniform("uC", MotionBlur.columns(plan.c))
        program.setFloatUniform("uTaps", plan.taps.toFloat())
        program.setFloatUniform("uJitter", if (plan.jitter) 1f else 0f)
        program.bindAttributesAndUniforms()
        // One quad over the whole frame: every pixel is written, clear where the layer is not.
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        GlUtil.checkGlError()
    }

    override fun release() {
        super.release()
        program.delete()
    }
}
