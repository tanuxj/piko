package app.piko.piko

import android.util.Pair
import androidx.media3.common.OverlaySettings
import androidx.media3.common.VideoCompositorSettings
import androidx.media3.common.util.Size
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.StaticOverlaySettings

/**
 * Inputs 0 until rows.size are the video layers (top first); the main
 * sequence lanes follow. [positioningId] shows that layer at full strength
 * while the user is placing it.
 */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
class PikoOverlayCompositor(private val rows: List<List<VideoOverlaySpec>>, private val timeline: TransitionTimeline,
    private val width: Int, private val height: Int, private val positioningId: String? = null) : VideoCompositorSettings {
    private var inputSizes: List<Size> = emptyList()
    override fun getOutputSize(inputSizes: List<Size>): Size {
        this.inputSizes = inputSizes
        return Size(width, height)
    }
    override fun getOverlaySettings(inputId: Int, presentationTimeUs: Long): OverlaySettings {
        if (inputId >= rows.size) {
            if (timeline.hasDissolves) return laneSettings(timeline.laneState(inputId - rows.size, presentationTimeUs))
            return laneSettings(timeline.singleLaneState(presentationTimeUs))
        }
        val layer = rows[inputId].firstOrNull { presentationTimeUs >= it.startUs && presentationTimeUs < it.endUs }
            ?: return StaticOverlaySettings.Builder().setAlphaScale(0f).build()
        val pose = layer.pose(presentationTimeUs, layer.id == positioningId)
        // A blurred layer has already placed itself on a canvas-sized frame: lay that over 1:1.
        if (layer.blurred) return canvasSettings(inputId, pose.alpha.toFloat())
        val settings = StaticOverlaySettings.Builder().setAlphaScale(pose.alpha.toFloat())
            .setBackgroundFrameAnchor(pose.backgroundX.toFloat(), pose.backgroundY.toFloat())
            .setOverlayFrameAnchor(pose.anchorX.toFloat(), pose.anchorY.toFloat())
            .setRotationDegrees(-pose.rotation.toFloat()).build()
        return object : OverlaySettings {
            // Java default interface methods are not forwarded by Kotlin's
            // `by` delegation. Keep alpha/anchors explicit as well as scale.
            override fun getAlphaScale(): Float = settings.alphaScale
            override fun getBackgroundFrameAnchor(): Pair<Float, Float> = settings.backgroundFrameAnchor
            override fun getOverlayFrameAnchor(): Pair<Float, Float> = settings.overlayFrameAnchor
            override fun getRotationDegrees(): Float = settings.rotationDegrees
            override fun getHdrLuminanceMultiplier(): Float = settings.hdrLuminanceMultiplier
            // Media3 creates settings BEFORE reporting this packet's sizes. A gap
            // texture can be 1x1, so resolving scale at settings creation would
            // magnify the first real frame after a seek across the whole canvas.
            // GL reads this getter after getOutputSize, on the same GL thread.
            override fun getScale(): Pair<Float, Float> {
                val size = inputSizes.getOrNull(inputId) ?: Size(width, height)
                return Pair.create((pose.width * width / size.width).toFloat(), (pose.height * height / size.height).toFloat())
            }
        }
    }

    /** A frame the size of the canvas, laid over it 1:1 at [alpha] (a layer that placed itself). */
    private fun canvasSettings(inputId: Int, alpha: Float): OverlaySettings {
        val settings = StaticOverlaySettings.Builder().setAlphaScale(alpha).build()
        return object : OverlaySettings {
            override fun getAlphaScale(): Float = settings.alphaScale
            override fun getBackgroundFrameAnchor(): Pair<Float, Float> = settings.backgroundFrameAnchor
            override fun getOverlayFrameAnchor(): Pair<Float, Float> = settings.overlayFrameAnchor
            override fun getRotationDegrees(): Float = settings.rotationDegrees
            override fun getHdrLuminanceMultiplier(): Float = settings.hdrLuminanceMultiplier
            // Read after the sizes are known (see above); the frame is canvas-sized, so this is normally 1:1.
            override fun getScale(): Pair<Float, Float> {
                val size = inputSizes.getOrNull(inputId) ?: Size(width, height)
                return Pair.create(width.toFloat() / size.width, height.toFloat() / size.height)
            }
        }
    }
}
