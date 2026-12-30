package app.piko.piko

import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

/** How one video lane is drawn: alpha, zoom, and offset in NDC (2.0 is one full frame). */
data class LaneState(val alpha: Float = 1f, val scale: Float = 1f, val dx: Float = 0f, val dy: Float = 0f, val rotation: Float = 0f)

object TransitionFx {
    val KINDS = setOf("dissolve", "dipBlack", "swipe", "push", "zoom", "whipPan", "filmBurn", "glitch", "matchCut",
        "smoothDissolve", "fadeWhite", "dipColor", "flash", "zoomOut", "spin", "shake") + TransitionShaders.CODES.keys
    val EASINGS = setOf("auto", "linear", "easeIn", "easeOut", "easeInOut")
    /** Kinds that draw a flash/dip colour over the join. */
    val FLASH_KINDS = setOf("filmBurn", "glitch", "fadeWhite", "dipColor", "flash")
    val DIRECTIONS = setOf("left", "right", "up", "down")

    /** Channels a flash overlay can draw. */
    const val FLASH_BURN = 0
    const val FLASH_MAGENTA = 1
    const val FLASH_CYAN = 2
    /** One configurable colour (dip to colour, fade to white, exposure flash). */
    const val FLASH_COLOR = 3
    const val GLITCH_STEPS = 8

    private fun smooth(t: Float): Float = if (t < .5f) 4 * t * t * t else 1 - Math.pow((-2 * t + 2).toDouble(), 3.0).toFloat() / 2
    private fun whip(t: Float): Float = if (t < .5f) 16 * t * t * t * t * t else 1 - Math.pow((-2 * t + 2).toDouble(), 5.0).toFloat() / 2

    /** Reshapes join progress; "auto" leaves each transition's own curve. */
    fun ease(name: String, p: Float): Float {
        val t = p.coerceIn(0f, 1f)
        return when (name) {
            "auto" -> t
            "linear" -> t
            "easeIn" -> t * t * t
            "easeOut" -> 1 - (1 - t) * (1 - t) * (1 - t)
            "easeInOut" -> t * t * (3 - 2 * t)
            else -> throw IllegalArgumentException("Invalid easing.")
        }
    }

    private fun vector(dir: String): Pair<Float, Float> = when (dir) {
        "left" -> -1f to 0f
        "right" -> 1f to 0f
        "up" -> 0f to 1f
        "down" -> 0f to -1f
        else -> throw IllegalArgumentException("Invalid transition direction.")
    }

    /** Cheap deterministic jitter in -1..1 for a glitch step. */
    fun jitter(step: Int, salt: Int): Float {
        var h = step * 374761393 + salt * 668265263
        h = (h xor (h ushr 13)) * 1274126177
        h = h xor (h ushr 16)
        return ((h and 0xFFFF) / 32767.5f) - 1f
    }

    /**
     * State of one lane during a join. [p] is 0..1 through the overlap;
     * [incoming] says whether this lane is the clip arriving; [top] whether it is
     * drawn above the other lane (the only one allowed to be translucent, which
     * avoids the dark dip from alpha-over of two half-visible layers).
     */
    fun state(kind: String, dir: String, incoming: Boolean, top: Boolean, p: Float, intensity: Float = 1f): LaneState {
        require(intensity.isFinite() && intensity in 0f..1f) { "Invalid transition intensity." }
        val t = p.coerceIn(0f, 1f)
        val k = intensity
        val fade = if (!top) 1f else if (incoming) t else 1 - t
        val (vx, vy) = vector(dir)
        return when (kind) {
            "dissolve" -> LaneState(alpha = fade)
            "dipBlack" -> LaneState(alpha = if (incoming) (2 * t - 1).coerceIn(0f, 1f) else (1 - 2 * t).coerceIn(0f, 1f))
            "swipe" -> if (!top) LaneState() else slide(smooth(t), incoming, vx, vy)
            "push" -> slide(smooth(t), incoming, vx, vy)
            "whipPan" -> slide(whip(t), incoming, vx, vy)
            "zoom" -> {
                val e = smooth(t)
                LaneState(alpha = fade, scale = if (incoming) 1f + .4f * k * (1 - e) else 1f + .5f * k * e)
            }
            "filmBurn" -> LaneState(alpha = fade, scale = if (incoming) 1f else 1f + .08f * smooth(t))
            "glitch" -> {
                val step = min(GLITCH_STEPS - 1, floor(t * GLITCH_STEPS).toInt())
                val salt = if (incoming) 7 else 3
                // The shake dies away so the join ends at rest, with no pop.
                val calm = 1 - Math.abs(2 * t - 1)
                val dx = jitter(step, salt) * .10f * k * calm
                val dy = jitter(step, salt + 11) * .02f * calm
                val showIncoming = t >= .5f
                // Hard cut at the middle, with the top lane switching on or off.
                val alpha = if (!top) 1f else if (incoming == showIncoming) 1f else 0f
                LaneState(alpha = alpha, scale = 1f + .06f * calm, dx = dx, dy = dy)
            }
            "matchCut" -> {
                val e = smooth(t)
                val showIncoming = t >= .5f
                val alpha = if (!top) 1f else if (incoming == showIncoming) 1f else 0f
                LaneState(alpha = alpha, scale = if (incoming) 1f + .2f * k * (1 - e) else 1f + .15f * k * e)
            }
            "smoothDissolve" -> LaneState(alpha = if (!top) 1f else if (incoming) smooth(t) else 1 - smooth(t))
            "fadeWhite", "dipColor" ->
                LaneState(alpha = if (incoming) (2 * t - 1).coerceIn(0f, 1f) else (1 - 2 * t).coerceIn(0f, 1f))
            "flash" -> {
                val showIncoming = t >= .5f
                LaneState(alpha = if (!top) 1f else if (incoming == showIncoming) 1f else 0f)
            }
            "zoomOut" -> {
                val e = smooth(t)
                LaneState(alpha = fade, scale = if (incoming) 1f - .4f * k * (1 - e) else 1f - .4f * k * e)
            }
            "spin" -> {
                val e = smooth(t)
                val turn = 90f * k
                LaneState(alpha = fade, scale = if (incoming) 1f + .5f * k * (1 - e) else 1f + .5f * k * e,
                    rotation = if (incoming) -turn * (1 - e) else turn * e)
            }
            "shake" -> {
                val calm = 1 - Math.abs(2 * t - 1)
                val phase = t * 40f
                LaneState(alpha = fade, scale = 1f + .08f * k * calm,
                    dx = Math.sin(phase.toDouble()).toFloat() * .07f * k * calm,
                    dy = Math.sin(phase * 1.31 + 1.0).toFloat() * .05f * k * calm)
            }
            // Mask wipes cut the top lane in a shader, so both lanes stay fully opaque here.
            in TransitionShaders.MASKED -> LaneState()
            // Effect transitions blend the lanes while a shader distorts both.
            "blur", "rgbSplit", "ripple", "swirl", "lightLeak" -> LaneState(alpha = fade)
            else -> throw IllegalArgumentException("Invalid transition kind.")
        }
    }

    /**
     * Media3 only accepts anchors in -1..1, but a frame sliding fully off screen
     * needs its centre up to 2 away. The centre ends up at
     * `background - overlay * scale`, so split the offset between both anchors.
     * Returns (backgroundAnchor, overlayAnchor) for one axis.
     */
    fun anchors(offset: Float, scale: Float = 1f): Pair<Float, Float> {
        require(offset.isFinite() && scale.isFinite() && scale >= 1f)
        val d = offset.coerceIn(-2f, 2f)
        val background = d.coerceIn(-1f, 1f)
        return background to ((background - d) / scale).coerceIn(-1f, 1f)
    }

    private fun slide(e: Float, incoming: Boolean, vx: Float, vy: Float): LaneState =
        if (incoming) LaneState(dx = -vx * (1 - e) * 2f, dy = -vy * (1 - e) * 2f) else LaneState(dx = vx * e * 2f, dy = vy * e * 2f)

    /** Strength 0..1 of a coloured flash on [channel] at progress [p]; kinds without a flash return 0. */
    fun flash(kind: String, channel: Int, p: Float, intensity: Float = 1f): Float {
        val t = p.coerceIn(0f, 1f)
        val env = 1 - Math.abs(2 * t - 1)
        if (channel == FLASH_COLOR) return when (kind) {
            "fadeWhite", "dipColor" -> env.coerceIn(0f, 1f)
            "flash" -> (.95f * intensity * env * env).coerceIn(0f, 1f)
            else -> 0f
        }
        return (when (kind) {
            "filmBurn" -> if (channel == FLASH_BURN) .9f * intensity * (1 - Math.abs(2 * t - 1)) else 0f
            "glitch" -> {
                val step = min(GLITCH_STEPS - 1, floor(t * GLITCH_STEPS).toInt())
                val envelope = 1 - Math.abs(2 * t - 1)
                when {
                    channel == FLASH_MAGENTA && step % 2 == 0 -> .35f * max(.4f, envelope)
                    channel == FLASH_CYAN && step % 2 == 1 -> .35f * max(.4f, envelope)
                    else -> 0f
                }
            }
            else -> 0f
        }).coerceIn(0f, 1f)
    }
}
