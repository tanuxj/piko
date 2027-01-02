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
import kotlin.math.pow

/** Timing of the motion trail: how fast it fades, and when it starts over. */
object Trail {
    /** Longest step between frames that still continues the trail; a bigger jump is a seek or a gap. */
    const val MAX_STEP_US = 250_000L
    private const val FRAME_30_US = 1_000_000.0 / 30

    /** Share of the trail left after one 30 fps frame: 0 at amount 0 (no trail), 0.95 at amount 1. */
    fun keepPerFrame(amount: Float): Double = 0.95 * amount.coerceIn(0f, 1f)

    /** The same fade over [stepUs] of time, so a trail lasts as long at 24, 30 or 60 fps. */
    fun keep(amount: Float, stepUs: Long): Double {
        val k = keepPerFrame(amount)
        if (k <= 0.0 || stepUs <= 0) return 0.0
        return k.pow(stepUs / FRAME_30_US)
    }

    enum class Step { START, REPEAT, CONTINUE }

    /** What the frame at [timeUs] does after the frame at [lastUs] (null: none yet). */
    fun step(lastUs: Long?, timeUs: Long): Step = when {
        lastUs == null -> Step.START
        timeUs == lastUs -> Step.REPEAT
        timeUs < lastUs || timeUs - lastUs > MAX_STEP_US -> Step.START
        else -> Step.CONTINUE
    }
}

/**
 * Motion trail: each frame is laid over what came before, which fades with time. Still parts look the
 * same; moving parts leave soft copies ([p2] 0) or bright streaks ([p2] 1). A seek or a gap starts clean.
 */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
class TrailFx(private val amount: (Long) -> Float, private val p2: (Long) -> Float) : GlEffect {
    constructor(effect: EffectInstance, index: Int, anim: PropTracks, clock: ClipClock) : this(
        { t -> if (anim.has("fx$index.a")) anim.at("fx$index.a", clock.sourceMs(t), effect.amount) else effect.amount },
        { t -> if (anim.has("fx$index.b")) anim.at("fx$index.b", clock.sourceMs(t), effect.p2) else effect.p2 })

    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram = TrailProgram(amount, p2, useHdr)
}

@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
private class TrailProgram(private val amount: (Long) -> Float, private val p2: (Long) -> Float,
    private val useHdr: Boolean) : BaseGlShaderProgram(useHdr, 1) {
    private val program = GlProgram(ShaderLib.VERTEX, ShaderLib.fragment("trail")).also {
        it.setBufferAttribute("aFramePosition", GlUtil.getNormalizedCoordinateBounds(), GlUtil.HOMOGENEOUS_COORDINATE_VECTOR_SIZE)
    }
    private var width = 1
    private var height = 1
    /** The last frame drawn (the trail so far), or -1 before the first. */
    private var history = -1
    private var lastUs: Long? = null

    override fun configure(inputWidth: Int, inputHeight: Int): Size {
        if (history != -1 && (inputWidth != width || inputHeight != height)) {
            GlUtil.deleteTexture(history)
            history = -1
            lastUs = null
        }
        width = inputWidth; height = inputHeight
        return Size(inputWidth, inputHeight)
    }

    override fun drawFrame(inputTexId: Int, presentationTimeUs: Long) {
        if (history == -1) history = GlUtil.createTexture(width, height, useHdr)
        val step = Trail.step(lastUs, presentationTimeUs)
        val keep = if (step == Trail.Step.CONTINUE) Trail.keep(amount(presentationTimeUs), presentationTimeUs - lastUs!!) else 0.0
        program.use()
        program.setSamplerTexIdUniform("uTexSampler", inputTexId, 0)
        program.setSamplerTexIdUniform("uPrev", history, 1)
        program.setFloatUniform("uKeep", keep.toFloat())
        program.setFloatUniform("uReplay", if (step == Trail.Step.REPEAT) 1f else 0f)
        program.setFloatUniform("uAmount", amount(presentationTimeUs))
        program.setFloatUniform("uP2", p2(presentationTimeUs))
        program.setFloatUniform("uTime", (presentationTimeUs % 3_600_000_000L) / 1_000_000f)
        program.setFloatsUniform("uRes", floatArrayOf(width.toFloat(), height.toFloat()))
        program.bindAttributesAndUniforms()
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        GlUtil.checkGlError()
        if (step != Trail.Step.REPEAT) {
            // What was just drawn (still bound as the framebuffer) becomes the trail for the next frame.
            GLES20.glActiveTexture(GLES20.GL_TEXTURE1)
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, history)
            GLES20.glCopyTexSubImage2D(GLES20.GL_TEXTURE_2D, 0, 0, 0, 0, 0, width, height)
            GlUtil.checkGlError()
        }
        lastUs = presentationTimeUs
    }

    override fun release() {
        super.release()
        program.delete()
        if (history != -1) GlUtil.deleteTexture(history)
        history = -1
    }
}
