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
import kotlin.math.PI
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * A free mask shape drawn point by point. The outline lives in the mask box (-1..1 across it, y up); it is
 * turned once into a grid of signed distances that the GPU reads, so the box can still move, grow and turn
 * every frame (keyframes) at the cost of a few texture reads.
 */
object PenMask {
    const val MAX_POINTS = 16

    /** Grid cells across. */
    const val N = 256

    /** The grid covers -R..R of the mask box. Points stay inside -1..1. */
    const val R = 1.1f

    /** Stored distances run -D..D box units, 16 bits across two bytes. */
    const val D = 4f

    /**
     * The closed outline: the points joined by straight edges, or a smooth curve through every point (uniform
     * Catmull-Rom, [perEdge] samples an edge). Same as penOutline in Dart.
     */
    fun outline(points: List<Float>, smooth: Boolean, perEdge: Int = 12): FloatArray {
        val n = points.size / 2
        if (!smooth || n < 3) return points.toFloatArray()
        val out = FloatArray(n * perEdge * 2)
        var o = 0
        for (i in 0 until n) {
            val a = (i - 1 + n) % n
            val c = (i + 1) % n
            val d = (i + 2) % n
            for (k in 0 until perEdge) {
                val t = k.toFloat() / perEdge
                val t2 = t * t
                val t3 = t2 * t
                for (axis in 0..1) {
                    val p0 = points[a * 2 + axis]
                    val p1 = points[i * 2 + axis]
                    val p2 = points[c * 2 + axis]
                    val p3 = points[d * 2 + axis]
                    out[o++] = .5f * (2 * p1 + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 +
                        (-p0 + 3 * p1 - 3 * p2 + p3) * t3)
                }
            }
        }
        return out
    }

    /** Signed distance (negative inside, even-odd) from [x], [y] to the closed [outline]. */
    fun distance(outline: FloatArray, x: Float, y: Float): Float {
        val m = outline.size / 2
        var best = Float.MAX_VALUE
        var inside = false
        var l = m - 1
        for (k in 0 until m) {
            val ax = outline[l * 2]
            val ay = outline[l * 2 + 1]
            val ex = outline[k * 2] - ax
            val ey = outline[k * 2 + 1] - ay
            val wx = x - ax
            val wy = y - ay
            val len2 = ex * ex + ey * ey
            val h = if (len2 > 0f) ((wx * ex + wy * ey) / len2).coerceIn(0f, 1f) else 0f
            val dx = wx - ex * h
            val dy = wy - ey * h
            val d2 = dx * dx + dy * dy
            if (d2 < best) best = d2
            if ((ay > y) != (ay + ey > y) && x < ax + (y - ay) * ex / ey) inside = !inside
            l = k
        }
        val d = sqrt(best)
        return if (inside) -d else d
    }

    /** The distance grid, [n] x [n] cell centres over -R..R; row 0 is the bottom of the box. */
    fun field(outline: FloatArray, n: Int = N): FloatArray {
        val cell = 2 * R / n
        val out = FloatArray(n * n)
        for (j in 0 until n) {
            val y = -R + (j + .5f) * cell
            for (i in 0 until n) out[j * n + i] = distance(outline, -R + (i + .5f) * cell, y)
        }
        return out
    }

    /** RGBA bytes for the GPU: red holds the high byte of the distance, green the low byte. */
    fun pack(field: FloatArray): ByteArray {
        val out = ByteArray(field.size * 4)
        for (i in field.indices) {
            val v = ((field[i].coerceIn(-D, D) / D * .5f + .5f) * 65535f).roundToInt()
            out[i * 4] = (v shr 8).toByte()
            out[i * 4 + 1] = (v and 0xFF).toByte()
            out[i * 4 + 3] = -1
        }
        return out
    }

    /** The shader's reading of two packed bytes. */
    fun decode(hi: Int, lo: Int): Float = ((hi * 256 + lo) / 65535f * 2f - 1f) * D

    private val cache = object : LinkedHashMap<Pair<List<Float>, Boolean>, ByteArray>(4, .75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<Pair<List<Float>, Boolean>, ByteArray>) = size > 4
    }

    /** The packed grid for [mask], kept for the last few shapes so rebuilding the preview is free. */
    fun texture(mask: ClipMask): ByteArray = synchronized(cache) {
        cache.getOrPut(mask.points to mask.smooth) { pack(field(outline(mask.points, mask.smooth))) }
    }

    const val FRAGMENT = """
precision highp float;
varying vec2 vTexSamplingCoord;
uniform sampler2D uTexSampler;
uniform sampler2D uField;
uniform vec4 uA;   // centre x, y, width, height
uniform vec4 uB;   // angle (radians), feather, flags (1 invert + 2 premultiply), strength
uniform vec2 uRes;
const float N = ${N}.0;
const float R = ${R};
const float D = ${D};
vec2 rot(vec2 p, float a) { float s = sin(a), k = cos(a); return vec2(k * p.x - s * p.y, s * p.x + k * p.y); }
float cellAt(vec2 ij) {
  vec4 t = texture2D(uField, (ij + 0.5) / N);
  return ((floor(t.r * 255.0 + 0.5) * 256.0 + floor(t.g * 255.0 + 0.5)) / 65535.0 * 2.0 - 1.0) * D;
}
// Reads the grid cell centres and blends them here, so the 16-bit value survives any texture filtering.
float field(vec2 q) {
  vec2 c = clamp(q, vec2(-R), vec2(R));
  vec2 tc = (c / R * 0.5 + 0.5) * N - 0.5;
  vec2 i = floor(tc);
  vec2 f = tc - i;
  vec2 lo = clamp(i, vec2(0.0), vec2(N - 1.0));
  vec2 hi = clamp(i + 1.0, vec2(0.0), vec2(N - 1.0));
  float a = mix(cellAt(lo), cellAt(vec2(hi.x, lo.y)), f.x);
  float b = mix(cellAt(vec2(lo.x, hi.y)), cellAt(hi), f.x);
  return mix(a, b, f.y) + length(q - c);
}
void main() {
  vec2 uv = vTexSamplingCoord;
  vec4 c = texture2D(uTexSampler, uv);
  float ax = uRes.x / uRes.y;
  vec2 p = rot((uv - uA.xy) * vec2(ax, 1.0), -uB.x);
  vec2 ext = uA.zw * 0.5 * vec2(ax, 1.0);
  float d = field(p / ext) * min(ext.x, ext.y);
  float fe = max(uB.y * 0.25, 0.0015);
  float m = 1.0 - smoothstep(-fe, fe, d);
  if (mod(uB.z, 2.0) > 0.5) m = 1.0 - m;
  m = mix(1.0, m, clamp(uB.w, 0.0, 1.0));
  gl_FragColor = vec4(uB.z > 1.5 ? c.rgb * m : c.rgb, c.a * m);
}
"""
}

/** Shows a clip only inside (or outside) a pen mask. Box keyframes use the same ids as the other shapes. */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
class PenMaskFx(
    private val mask: ClipMask,
    private val anim: PropTracks,
    private val clock: ClipClock,
    private val premultiply: Boolean,
) : GlEffect {
    init { require(mask.shape == "pen") { "Not a pen mask." } }

    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram =
        PenMaskProgram(PenMask.texture(mask), mask, anim, clock, premultiply, useHdr)
}

@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
private class PenMaskProgram(
    bytes: ByteArray,
    private val mask: ClipMask,
    private val anim: PropTracks,
    private val clock: ClipClock,
    private val premultiply: Boolean,
    useHdr: Boolean,
) : BaseGlShaderProgram(useHdr, 1) {
    private val program = GlProgram(ShaderLib.VERTEX, PenMask.FRAGMENT).also {
        it.setBufferAttribute("aFramePosition", GlUtil.getNormalizedCoordinateBounds(), GlUtil.HOMOGENEOUS_COORDINATE_VECTOR_SIZE)
    }
    private val texture = IntArray(1)
    private var width = 1
    private var height = 1

    init {
        GLES20.glGenTextures(1, texture, 0)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, texture[0])
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_NEAREST)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_NEAREST)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
        val buffer = ByteBuffer.allocateDirect(bytes.size).put(bytes)
        buffer.flip()
        GLES20.glPixelStorei(GLES20.GL_UNPACK_ALIGNMENT, 1)
        GLES20.glTexImage2D(GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA, PenMask.N, PenMask.N, 0,
            GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, buffer)
        GlUtil.checkGlError()
    }

    override fun configure(inputWidth: Int, inputHeight: Int): Size {
        width = inputWidth; height = inputHeight
        return Size(inputWidth, inputHeight)
    }

    override fun drawFrame(inputTexId: Int, presentationTimeUs: Long) {
        val ms = clock.sourceMs(presentationTimeUs)
        program.use()
        program.setSamplerTexIdUniform("uTexSampler", inputTexId, 0)
        program.setSamplerTexIdUniform("uField", texture[0], 1)
        program.setFloatsUniform("uA", floatArrayOf(anim.at("mask.x", ms, mask.x), anim.at("mask.y", ms, mask.y),
            anim.at("mask.w", ms, mask.w), anim.at("mask.h", ms, mask.h)))
        program.setFloatsUniform("uB", floatArrayOf((anim.at("mask.rot", ms, mask.rotation) * PI / 180).toFloat(),
            anim.at("mask.feather", ms, mask.feather), (if (mask.invert) 1f else 0f) + (if (premultiply) 2f else 0f),
            mask.strength))
        program.setFloatsUniform("uRes", floatArrayOf(width.toFloat(), height.toFloat()))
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
