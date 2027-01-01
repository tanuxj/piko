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
import java.io.File
import java.nio.ByteBuffer

/** Background removal settings of a clip or layer (see the Dart ClipCutout). */
data class Cutout(
    val matte: File,
    val background: Int,
    val r: Float, val g: Float, val b: Float,
    val feather: Float,
    val invert: Boolean,
) {
    init {
        require(background in 0..2) { "Invalid background." }
        require(feather.isFinite() && feather in 0f..1f) { "Invalid edge softness." }
    }

    companion object {
        const val NONE = 0
        const val COLOR = 1
        const val BLUR = 2

        fun fromMap(raw: Any?, resolve: (String) -> File): Cutout? {
            val m = raw as? Map<*, *> ?: return null
            val path = m["matte"] as? String ?: return null
            val argb = (m["color"] as? Number)?.toLong() ?: 0xFF101014L
            return Cutout(
                matte = resolve(path),
                background = when (m["bg"]) { "color" -> COLOR; "blur" -> BLUR; else -> NONE },
                r = ((argb shr 16) and 0xFF) / 255f, g = ((argb shr 8) and 0xFF) / 255f, b = (argb and 0xFF) / 255f,
                feather = ((m["feather"] as? Number)?.toFloat() ?: .3f).coerceIn(0f, 1f),
                invert = m["invert"] == true,
            )
        }
    }
}

/**
 * Keeps the people (or, inverted, everything else) using a [Matte] made by [MatteMaker]; the rest
 * becomes transparent, a colour, or a blurred copy of the frame. [clock] maps frame time to source ms.
 */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
class MatteFx(private val cutout: Cutout, private val clock: ClipClock, private val premultiply: Boolean) : GlEffect {
    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram =
        MatteProgram(Matte.cached(cutout.matte), cutout, clock, premultiply, useHdr)

    companion object {
        /** Edge width in matte units for a [feather] of 0..1. */
        fun edge(feather: Float) = .02f + feather * .22f

        const val FRAGMENT = """
precision highp float;
varying vec2 vTexSamplingCoord;
uniform sampler2D uTexSampler;
uniform sampler2D uMatteA;
uniform sampler2D uMatteB;
uniform float uMix;
uniform vec4 uP;      // background (0 none, 1 colour, 2 blur), edge, invert, premultiply
uniform vec3 uColor;
uniform vec2 uRes;
float matte(vec2 uv) {
  vec2 m = vec2(uv.x, 1.0 - uv.y);
  return mix(texture2D(uMatteA, m).r, texture2D(uMatteB, m).r, uMix);
}
// A disc of samples on a golden-angle spiral, turned per pixel so no pattern shows.
vec3 blurred(vec2 uv) {
  vec2 r = vec2(0.05 * uRes.y / uRes.x, 0.05);
  float turn = fract(sin(dot(floor(uv * uRes), vec2(12.9898, 78.233))) * 43758.5453) * 6.2832;
  vec3 s = vec3(0.0);
  for (int i = 0; i < 28; i++) {
    float f = (float(i) + 0.5) / 28.0;
    float a = float(i) * 2.39996 + turn;
    s += texture2D(uTexSampler, uv + vec2(cos(a), sin(a)) * sqrt(f) * r).rgb;
  }
  return s / 28.0;
}
void main() {
  vec2 uv = vTexSamplingCoord;
  vec4 c = texture2D(uTexSampler, uv);
  float a = smoothstep(0.5 - uP.y, 0.5 + uP.y, matte(uv));
  if (uP.z > 0.5) a = 1.0 - a;
  if (uP.x < 0.5) {
    gl_FragColor = vec4(uP.w > 0.5 ? c.rgb * a : c.rgb, c.a * a);
  } else {
    vec3 bg = uP.x < 1.5 ? uColor : blurred(uv);
    gl_FragColor = vec4(mix(bg, c.rgb, a), c.a);
  }
}
"""
    }
}

@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
private class MatteProgram(
    private val matte: Matte,
    private val cutout: Cutout,
    private val clock: ClipClock,
    private val premultiply: Boolean,
    useHdr: Boolean,
) : BaseGlShaderProgram(useHdr, 1) {
    private val program = GlProgram(ShaderLib.VERTEX, MatteFx.FRAGMENT).also {
        it.setBufferAttribute("aFramePosition", GlUtil.getNormalizedCoordinateBounds(), GlUtil.HOMOGENEOUS_COORDINATE_VECTOR_SIZE)
    }
    private val textures = IntArray(2)
    private val held = intArrayOf(-1, -1)
    private val upload = ByteBuffer.allocateDirect(matte.width * matte.height)
    private var width = 1
    private var height = 1

    init {
        GLES20.glGenTextures(2, textures, 0)
        for (t in textures) {
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, t)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
        }
        GlUtil.checkGlError()
    }

    override fun configure(inputWidth: Int, inputHeight: Int): Size {
        width = inputWidth; height = inputHeight
        return Size(inputWidth, inputHeight)
    }

    /** The texture slot holding mask [index], uploading it into a slot not in [keep] when needed. */
    private fun slotFor(index: Int, keep: Int): Int {
        held.indexOf(index).takeIf { it >= 0 }?.let { return it }
        val slot = if (held[0] == keep) 1 else 0
        upload.clear()
        upload.put(matte.mask(index))
        upload.flip()
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, textures[slot])
        GLES20.glPixelStorei(GLES20.GL_UNPACK_ALIGNMENT, 1)
        GLES20.glTexImage2D(GLES20.GL_TEXTURE_2D, 0, GLES20.GL_LUMINANCE, matte.width, matte.height, 0,
            GLES20.GL_LUMINANCE, GLES20.GL_UNSIGNED_BYTE, upload)
        GlUtil.checkGlError()
        held[slot] = index
        return slot
    }

    override fun drawFrame(inputTexId: Int, presentationTimeUs: Long) {
        val (i, j, f) = matte.around(clock.sourceMs(presentationTimeUs))
        val a = slotFor(i, j)
        val b = if (j == i) a else slotFor(j, i)
        program.use()
        program.setSamplerTexIdUniform("uTexSampler", inputTexId, 0)
        program.setSamplerTexIdUniform("uMatteA", textures[a], 1)
        program.setSamplerTexIdUniform("uMatteB", textures[b], 2)
        program.setFloatUniform("uMix", f)
        program.setFloatsUniform("uP", floatArrayOf(cutout.background.toFloat(), MatteFx.edge(cutout.feather),
            if (cutout.invert) 1f else 0f, if (premultiply) 1f else 0f))
        program.setFloatsUniform("uColor", floatArrayOf(cutout.r, cutout.g, cutout.b))
        program.setFloatsUniform("uRes", floatArrayOf(width.toFloat(), height.toFloat()))
        program.bindAttributesAndUniforms()
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        GlUtil.checkGlError()
    }

    override fun release() {
        super.release()
        program.delete()
        GLES20.glDeleteTextures(2, textures, 0)
    }
}
