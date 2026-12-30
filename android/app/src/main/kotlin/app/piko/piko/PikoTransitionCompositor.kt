package app.piko.piko

import androidx.media3.common.OverlaySettings
import androidx.media3.common.VideoCompositorSettings
import androidx.media3.common.util.Size
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.StaticOverlaySettings

/** Applies a lane's transition state: opacity, zoom and slide. */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
fun laneSettings(state: LaneState): OverlaySettings {
    val builder = StaticOverlaySettings.Builder().setAlphaScale(state.alpha.coerceIn(0f, 1f))
    if (state.scale != 1f) builder.setScale(state.scale, state.scale)
    if (state.rotation != 0f) builder.setRotationDegrees(state.rotation)
    // Offsets move the frame centre across the background; NDC y points up.
    if (state.dx != 0f || state.dy != 0f) {
        val scale = state.scale.coerceAtLeast(1f)
        val x = TransitionFx.anchors(state.dx, scale)
        val y = TransitionFx.anchors(state.dy, scale)
        builder.setBackgroundFrameAnchor(x.first, y.first).setOverlayFrameAnchor(x.second, y.second)
    }
    return builder.build()
}

@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
class PikoTransitionCompositor(private val timeline: TransitionTimeline, private val width: Int, private val height: Int) : VideoCompositorSettings {
    override fun getOutputSize(inputSizes: List<Size>): Size = Size(width, height)
    override fun getOverlaySettings(inputId: Int, presentationTimeUs: Long): OverlaySettings =
        laneSettings(if (timeline.hasDissolves) timeline.laneState(inputId, presentationTimeUs)
            else timeline.singleLaneState(presentationTimeUs))
}
