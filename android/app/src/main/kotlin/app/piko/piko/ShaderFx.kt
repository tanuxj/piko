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

/** One effect in a clip's stack. [amount] and [p2] are 0..1; amount 0 is always neutral. */
data class EffectInstance(val id: String, val enabled: Boolean = true, val amount: Float = .5f, val p2: Float = .5f) {
    init {
        require(id in ShaderLib.DEFS) { "Unknown effect: $id" }
        require(amount.isFinite() && amount in 0f..1f && p2.isFinite() && p2 in 0f..1f) { "Invalid effect settings." }
    }
    val active: Boolean get() = enabled && amount > 0f

    companion object {
        const val MAX = 8
        @Suppress("UNCHECKED_CAST")
        fun listFromJson(raw: Any?): List<EffectInstance> {
            val list = (raw as? List<Map<String, Any?>>) ?: return emptyList()
            require(list.size <= MAX) { "Too many effects." }
            return list.map {
                EffectInstance(it["id"] as String, it["on"] as? Boolean ?: true,
                    (it["a"] as? Number)?.toFloat() ?: .5f, (it["b"] as? Number)?.toFloat() ?: .5f)
            }
        }
    }
}

/** GPU effect running one fragment shader from [ShaderLib]. Time comes from the frame timestamp, so preview and export agree. */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
class ShaderFx(private val id: String, private val amount: (Long) -> Float, private val p2: (Long) -> Float) : GlEffect {
    /** A stack entry whose two settings may be animated by [anim] (tracks "fx<index>.a" and "fx<index>.b"). */
    constructor(effect: EffectInstance, index: Int, anim: PropTracks, clock: ClipClock) : this(effect.id,
        { t -> if (anim.has("fx$index.a")) anim.at("fx$index.a", clock.sourceMs(t), effect.amount) else effect.amount },
        { t -> if (anim.has("fx$index.b")) anim.at("fx$index.b", clock.sourceMs(t), effect.p2) else effect.p2 })

    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram = ShaderFxProgram(id, amount, p2, useHdr)
}

@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
private class ShaderFxProgram(id: String, private val amount: (Long) -> Float, private val p2: (Long) -> Float, useHdr: Boolean) : BaseGlShaderProgram(useHdr, 1) {
    private val program = GlProgram(ShaderLib.VERTEX, ShaderLib.fragment(id)).also {
        it.setBufferAttribute("aFramePosition", GlUtil.getNormalizedCoordinateBounds(), GlUtil.HOMOGENEOUS_COORDINATE_VECTOR_SIZE)
    }
    private var width = 1
    private var height = 1

    override fun configure(inputWidth: Int, inputHeight: Int): Size {
        width = inputWidth; height = inputHeight
        return Size(inputWidth, inputHeight)
    }

    override fun drawFrame(inputTexId: Int, presentationTimeUs: Long) {
        program.use()
        program.setSamplerTexIdUniform("uTexSampler", inputTexId, 0)
        program.setFloatUniform("uAmount", amount(presentationTimeUs))
        program.setFloatUniform("uP2", p2(presentationTimeUs))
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
