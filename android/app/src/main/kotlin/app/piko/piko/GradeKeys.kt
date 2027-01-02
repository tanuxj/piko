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

/**
 * Keyed grades: whole grades set at moments of the clip's source (`gradeKeys`), each baked to its own 3D
 * table. Between two keys the picture goes from one graded look to the next (the two tables' outputs are
 * blended, easing in and out); before the first key and after the last the grade holds. The clip's
 * "Grade amount" ([GradeMix.PROP]) still mixes the result with the ungraded picture.
 */
object GradeKeys {
    const val MAX = 8

    /** The keys in [value] (`[{ms, grade}, …]`, times rising), with LUT paths passed through [resolve]. */
    fun read(value: Any?, resolve: (String) -> String = { it }): List<Pair<Long, ClipGrade>> {
        val list = value as? List<*> ?: return emptyList()
        require(list.size <= MAX) { "Too many grade keys." }
        val out = list.map { item ->
            val m = item as? Map<*, *> ?: throw IllegalArgumentException("Invalid grade key.")
            val ms = (m["ms"] as? Number)?.toLong() ?: throw IllegalArgumentException("Invalid grade key.")
            @Suppress("UNCHECKED_CAST")
            ms to ClipGrade.fromMap(m["grade"] as? Map<String, Any?>, resolve)
        }
        require(out.all { it.first >= 0 } && out.zipWithNext().all { (a, b) -> b.first > a.first }) { "Invalid grade keys." }
        return out
    }

    /**
     * Which two keys (indices into [times], rising) frame [ms], and how far from the first to the second,
     * eased in and out (0..1). Before the first and after the last key both indices are that key.
     */
    fun segment(times: LongArray, ms: Double): Triple<Int, Int, Float> {
        require(times.isNotEmpty())
        if (ms <= times.first()) return Triple(0, 0, 0f)
        if (ms >= times.last()) return Triple(times.size - 1, times.size - 1, 0f)
        var i = 0
        while (i < times.size - 2 && ms >= times[i + 1]) i++
        val t = ((ms - times[i]) / (times[i + 1] - times[i]).toDouble()).toFloat().coerceIn(0f, 1f)
        return Triple(i, i + 1, t * t * (3 - 2 * t))
    }

    const val FRAGMENT = """
precision highp float;
varying vec2 vTexSamplingCoord;
uniform sampler2D uTexSampler;
uniform sampler2D uLutA;
uniform sampler2D uLutB;
uniform float uSize;
uniform float uMix;
uniform float uAmount;
vec3 graded(sampler2D lut, vec3 c) {
  float n = uSize;
  vec3 k = clamp(c, 0.0, 1.0) * (n - 1.0);
  float b0 = floor(k.b);
  float b1 = min(b0 + 1.0, n - 1.0);
  float x = k.r + 0.5;
  float y = (k.g + 0.5) / n;
  vec3 s0 = texture2D(lut, vec2((x + b0 * n) / (n * n), y)).rgb;
  vec3 s1 = texture2D(lut, vec2((x + b1 * n) / (n * n), y)).rgb;
  return mix(s0, s1, k.b - b0);
}
void main() {
  vec4 c = texture2D(uTexSampler, vTexSamplingCoord);
  vec3 g = mix(graded(uLutA, c.rgb), graded(uLutB, c.rgb), uMix);
  gl_FragColor = vec4(mix(c.rgb, g, uAmount), c.a);
}
"""
}

/** [cubes] are the keys' tables; [pick] gives the two keys and the blend at a frame time, [amount] the grade amount. */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
class GradeKeysFx(
    private val cubes: List<Array<Array<IntArray>>>,
    private val pick: (Long) -> Triple<Int, Int, Float>,
    private val amount: (Long) -> Float,
) : GlEffect {
    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram = GradeKeysProgram(cubes, pick, amount, useHdr)
}

@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
private class GradeKeysProgram(
    cubes: List<Array<Array<IntArray>>>,
    private val pick: (Long) -> Triple<Int, Int, Float>,
    private val amount: (Long) -> Float,
    useHdr: Boolean,
) : BaseGlShaderProgram(useHdr, 1) {
    private val size = cubes.first().size
    private val program = GlProgram(ShaderLib.VERTEX, GradeKeys.FRAGMENT).also {
        it.setBufferAttribute("aFramePosition", GlUtil.getNormalizedCoordinateBounds(), GlUtil.HOMOGENEOUS_COORDINATE_VECTOR_SIZE)
    }
    private val textures = cubes.map { GradeMix.upload(it) }.toIntArray()

    override fun configure(inputWidth: Int, inputHeight: Int): Size = Size(inputWidth, inputHeight)

    override fun drawFrame(inputTexId: Int, presentationTimeUs: Long) {
        val (a, b, f) = pick(presentationTimeUs)
        program.use()
        program.setSamplerTexIdUniform("uTexSampler", inputTexId, 0)
        program.setSamplerTexIdUniform("uLutA", textures[a], 1)
        program.setSamplerTexIdUniform("uLutB", textures[b], 2)
        program.setFloatUniform("uSize", size.toFloat())
        program.setFloatUniform("uMix", f)
        program.setFloatUniform("uAmount", amount(presentationTimeUs))
        program.bindAttributesAndUniforms()
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        GlUtil.checkGlError()
    }

    override fun release() {
        super.release()
        program.delete()
        GLES20.glDeleteTextures(textures.size, textures, 0)
    }
}
