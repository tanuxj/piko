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
import java.nio.ByteOrder
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/** One analysed preview frame. Every plane is 0..255 density, row 0 = TOP of the plot (highest level / +Cr). */
class ScopeFrame(
    val hist: ByteArray, val wave: ByteArray, val parade: ByteArray, val vector: ByteArray,
    val width: Int, val height: Int,
) {
    fun toMap(seq: Long): Map<String, Any> = mapOf(
        "seq" to seq, "w" to width, "h" to height,
        "hist" to hist, "wave" to wave, "parade" to parade, "vector" to vector,
        "histBins" to Scopes.BINS, "waveCols" to Scopes.WAVE_COLS, "waveRows" to Scopes.WAVE_ROWS,
        "paradeCols" to Scopes.PARADE_COLS, "vectorSize" to Scopes.VECTOR,
    )
}

/** Histogram, luma waveform, RGB parade and vectorscope from a small RGBA readback. */
object Scopes {
    const val BINS = 64
    const val WAVE_COLS = 64
    const val WAVE_ROWS = 48
    const val PARADE_COLS = 32
    const val VECTOR = 64

    /** [rgba] is tightly packed 8-bit RGBA; [bottomUp] is true for a glReadPixels buffer (first row is the bottom). */
    fun analyse(rgba: ByteArray, w: Int, h: Int, bottomUp: Boolean): ScopeFrame {
        require(w > 0 && h > 0 && rgba.size >= w * h * 4) { "Bad scope frame" }
        val hist = IntArray(4 * BINS)
        val wave = IntArray(WAVE_COLS * WAVE_ROWS)
        val parade = IntArray(3 * PARADE_COLS * WAVE_ROWS)
        val vec = IntArray(VECTOR * VECTOR)
        for (row in 0 until h) {
            val srcRow = if (bottomUp) h - 1 - row else row
            for (x in 0 until w) {
                val i = (srcRow * w + x) * 4
                val r = rgba[i].toInt() and 255
                val g = rgba[i + 1].toInt() and 255
                val b = rgba[i + 2].toInt() and 255
                val y = (0.2126f * r + 0.7152f * g + 0.0722f * b)
                hist[(y * (BINS - 1) / 255f + 0.5f).toInt()]++
                hist[BINS + r * (BINS - 1) / 255]++
                hist[2 * BINS + g * (BINS - 1) / 255]++
                hist[3 * BINS + b * (BINS - 1) / 255]++
                val wc = x * WAVE_COLS / w
                wave[level(y) * WAVE_COLS + wc]++
                val pc = x * PARADE_COLS / w
                parade[level(r.toFloat()) * PARADE_COLS + pc]++
                parade[(WAVE_ROWS + level(g.toFloat())) * PARADE_COLS + pc]++
                parade[(2 * WAVE_ROWS + level(b.toFloat())) * PARADE_COLS + pc]++
                // BT.709 chroma, each in -0.5..0.5; Cb to the right, Cr up.
                val cb = (b - y) / 255f / 1.8556f
                val cr = (r - y) / 255f / 1.5748f
                val vx = ((cb + 0.5f) * (VECTOR - 1) + 0.5f).toInt().coerceIn(0, VECTOR - 1)
                val vy = ((0.5f - cr) * (VECTOR - 1) + 0.5f).toInt().coerceIn(0, VECTOR - 1)
                vec[vy * VECTOR + vx]++
            }
        }
        return ScopeFrame(norm(hist, 4, perPlane = true), norm(wave), norm(parade), norm(vec), w, h)
    }

    /** Level 0..255 → plot row, with row 0 at the top. */
    private fun level(v: Float): Int = ((255f - v.coerceIn(0f, 255f)) * (WAVE_ROWS - 1) / 255f + 0.5f).toInt()

    /** sqrt-scaled so thin traces stay visible next to bright ones. [perPlane] scales each histogram on its own. */
    private fun norm(a: IntArray, planes: Int = 1, perPlane: Boolean = false): ByteArray {
        val out = ByteArray(a.size)
        val groups = if (perPlane) planes else 1
        val size = a.size / groups
        for (g in 0 until groups) {
            var peak = 1
            for (i in 0 until size) peak = max(peak, a[g * size + i])
            val k = 255f / sqrt(peak.toFloat())
            for (i in 0 until size) {
                val v = a[g * size + i]
                out[g * size + i] = (if (v == 0) 0 else max(24f, min(255f, sqrt(v.toFloat()) * k))).toInt().toByte()
            }
        }
        return out
    }
}

/** The latest analysed frame, written on the GL thread and read by the method channel. */
object ScopeBus {
    @Volatile private var frame: ScopeFrame? = null
    @Volatile private var lastPoll = 0L
    private var seq = 0L

    /** The tap reads pixels only while Dart is asking, so scopes cost nothing when closed. */
    fun wanted(nowMs: Long): Boolean = nowMs - lastPoll < 1500
    fun publish(f: ScopeFrame) { synchronized(this) { frame = f; seq++ } }
    fun poll(nowMs: Long): Map<String, Any>? {
        lastPoll = nowMs
        return synchronized(this) { frame?.toMap(seq) }
    }
    fun clear() { synchronized(this) { frame = null } }
}

private const val SCOPE_PASS = """
vec4 fx(vec2 uv, vec4 c) { return c; }
"""

/** Pass-through preview effect that, when the scopes are open, reads a downsampled copy of each ~120 ms of output. */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
class ScopeTap : GlEffect {
    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram = ScopeTapProgram(useHdr)
}

@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
private class ScopeTapProgram(useHdr: Boolean) : BaseGlShaderProgram(useHdr, 1) {
    private val program = GlProgram(ShaderLib.VERTEX, ShaderLib.paramFragment(SCOPE_PASS)).also {
        it.setBufferAttribute("aFramePosition", GlUtil.getNormalizedCoordinateBounds(), GlUtil.HOMOGENEOUS_COORDINATE_VECTOR_SIZE)
    }
    private var width = 1
    private var height = 1
    private var tex = 0
    private var fbo = 0
    private var sw = 0
    private var sh = 0
    private var lastReadMs = 0L
    private var buffer: ByteBuffer? = null

    override fun configure(inputWidth: Int, inputHeight: Int): Size {
        width = inputWidth; height = inputHeight
        return Size(inputWidth, inputHeight)
    }

    private fun draw(inputTexId: Int, presentationTimeUs: Long) {
        program.use()
        program.setSamplerTexIdUniform("uTexSampler", inputTexId, 0)
        program.setFloatsUniform("uA", floatArrayOf(0f, 0f, 0f, 0f))
        program.setFloatsUniform("uB", floatArrayOf(0f, 0f, 0f, 0f))
        program.setFloatUniform("uTime", (presentationTimeUs % 3_600_000_000L) / 1_000_000f)
        program.setFloatsUniform("uRes", floatArrayOf(width.toFloat(), height.toFloat()))
        program.bindAttributesAndUniforms()
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        GlUtil.checkGlError()
    }

    override fun drawFrame(inputTexId: Int, presentationTimeUs: Long) {
        draw(inputTexId, presentationTimeUs)
        val now = System.currentTimeMillis()
        if (now - lastReadMs < 120 || !ScopeBus.wanted(now)) return
        lastReadMs = now
        try { tap(inputTexId, presentationTimeUs) } catch (_: Throwable) { /* scopes are optional; never break playback */ }
    }

    private fun tap(inputTexId: Int, presentationTimeUs: Long) {
        if (fbo == 0) {
            sw = 128
            sh = (128f * height / width).toInt().coerceIn(16, 256)
            val ids = IntArray(1)
            GLES20.glGenTextures(1, ids, 0); tex = ids[0]
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, tex)
            GLES20.glTexImage2D(GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA, sw, sh, 0, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, null)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
            GLES20.glGenFramebuffers(1, ids, 0); fbo = ids[0]
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, fbo)
            GLES20.glFramebufferTexture2D(GLES20.GL_FRAMEBUFFER, GLES20.GL_COLOR_ATTACHMENT0, GLES20.GL_TEXTURE_2D, tex, 0)
            buffer = ByteBuffer.allocateDirect(sw * sh * 4).order(ByteOrder.nativeOrder())
        }
        val prevFbo = IntArray(1); GLES20.glGetIntegerv(GLES20.GL_FRAMEBUFFER_BINDING, prevFbo, 0)
        val prevView = IntArray(4); GLES20.glGetIntegerv(GLES20.GL_VIEWPORT, prevView, 0)
        try {
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, fbo)
            GLES20.glViewport(0, 0, sw, sh)
            draw(inputTexId, presentationTimeUs)
            val buf = requireNotNull(buffer)
            buf.clear()
            GLES20.glReadPixels(0, 0, sw, sh, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, buf)
            GlUtil.checkGlError()
            val bytes = ByteArray(sw * sh * 4)
            buf.rewind(); buf.get(bytes)
            ScopeBus.publish(Scopes.analyse(bytes, sw, sh, bottomUp = true))
        } finally {
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, prevFbo[0])
            GLES20.glViewport(prevView[0], prevView[1], prevView[2], prevView[3])
        }
    }

    override fun release() {
        super.release()
        program.delete()
        if (fbo != 0) { GLES20.glDeleteFramebuffers(1, intArrayOf(fbo), 0); GLES20.glDeleteTextures(1, intArrayOf(tex), 0) }
        fbo = 0; tex = 0
    }
}
