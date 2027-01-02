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
import java.nio.ByteBuffer

/**
 * A keyed "Grade amount": the clip's grade, baked to the same 3D table as the fixed path, blended
 * with the ungraded picture by an amount read every frame (0 = ungraded, 1 = the full grade).
 */
object GradeMix {
    const val PROP = "grade.mix"

    /**
     * The table as an RGBA texture, [size]² wide and [size] high: blue picks a square slice along
     * x, red runs across the slice and green down it. So pixel (r + b·size, g) holds cube[r][g][b].
     */
    fun texture(cube: Array<Array<IntArray>>): ByteArray {
        val n = cube.size
        val out = ByteArray(n * n * n * 4)
        for (g in 0 until n) for (b in 0 until n) for (r in 0 until n) {
            val argb = cube[r][g][b]
            val at = ((g * n * n) + b * n + r) * 4
            out[at] = (argb shr 16 and 0xFF).toByte()
            out[at + 1] = (argb shr 8 and 0xFF).toByte()
            out[at + 2] = (argb and 0xFF).toByte()
            out[at + 3] = 0xFF.toByte()
        }
        return out
    }

    /** Uploads [cube] as a table texture (see [texture]) and returns its id; the caller deletes it. */
    fun upload(cube: Array<Array<IntArray>>): Int {
        val size = cube.size
        val id = IntArray(1)
        GLES20.glGenTextures(1, id, 0)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, id[0])
        // Linear within a slice; the shader blends the two nearest slices itself.
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
        val bytes = texture(cube)
        val buffer = ByteBuffer.allocateDirect(bytes.size).put(bytes)
        buffer.flip()
        GLES20.glPixelStorei(GLES20.GL_UNPACK_ALIGNMENT, 1)
        GLES20.glTexImage2D(GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA, size * size, size, 0,
            GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, buffer)
        GlUtil.checkGlError()
        return id[0]
    }

    /** The amount at [ms] of the clip's source, kept in 0..1 even when an easing overshoots. */
    fun amount(anim: PropTracks, ms: Double): Float = anim.at(PROP, ms, 1f).coerceIn(0f, 1f)

    const val FRAGMENT = """
precision highp float;
varying vec2 vTexSamplingCoord;
uniform sampler2D uTexSampler;
uniform sampler2D uLut;
uniform float uSize;
uniform float uAmount;
vec3 graded(vec3 c) {
  float n = uSize;
  vec3 k = clamp(c, 0.0, 1.0) * (n - 1.0);
  float b0 = floor(k.b);
  float b1 = min(b0 + 1.0, n - 1.0);
  float x = k.r + 0.5;
  float y = (k.g + 0.5) / n;
  vec3 s0 = texture2D(uLut, vec2((x + b0 * n) / (n * n), y)).rgb;
  vec3 s1 = texture2D(uLut, vec2((x + b1 * n) / (n * n), y)).rgb;
  return mix(s0, s1, k.b - b0);
}
void main() {
  vec4 c = texture2D(uTexSampler, vTexSamplingCoord);
  gl_FragColor = vec4(mix(c.rgb, graded(c.rgb), uAmount), c.a);
}
"""
}

@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
class GradeMixFx(private val cube: Array<Array<IntArray>>, private val amount: (Long) -> Float) : GlEffect {
    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram = GradeMixProgram(cube, amount, useHdr)
}

@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
private class GradeMixProgram(cube: Array<Array<IntArray>>, private val amount: (Long) -> Float, useHdr: Boolean) :
    BaseGlShaderProgram(useHdr, 1) {
    private val size = cube.size
    private val program = GlProgram(ShaderLib.VERTEX, GradeMix.FRAGMENT).also {
        it.setBufferAttribute("aFramePosition", GlUtil.getNormalizedCoordinateBounds(), GlUtil.HOMOGENEOUS_COORDINATE_VECTOR_SIZE)
    }
    private val texture = intArrayOf(GradeMix.upload(cube))

    override fun configure(inputWidth: Int, inputHeight: Int): Size = Size(inputWidth, inputHeight)

    override fun drawFrame(inputTexId: Int, presentationTimeUs: Long) {
        program.use()
        program.setSamplerTexIdUniform("uTexSampler", inputTexId, 0)
        program.setSamplerTexIdUniform("uLut", texture[0], 1)
        program.setFloatUniform("uSize", size.toFloat())
        program.setFloatUniform("uAmount", amount(presentationTimeUs))
        program.bindAttributesAndUniforms()
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        GlUtil.checkGlError()
    }

    override fun release() {
        super.release()
        program.delete()
        GLES20.glDeleteTextures(1, texture, 0)
    }
}
