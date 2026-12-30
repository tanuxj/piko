package app.piko.piko

import androidx.media3.common.ColorInfo
import androidx.media3.common.Format
import androidx.media3.common.video.HardwareBufferFrame
import androidx.media3.common.util.UnstableApi

@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
object FrameColorHints {
    /** Media3 1.11.1's external-texture copier compares even unspecified bit depths.
     * Only erase equivalent 8-bit SDR hints; never relabel a different color space. */
    fun normalized(color: ColorInfo?): ColorInfo? {
        if (color == null) return null
        val target = ColorInfo.SDR_BT709_LIMITED
        return if (color.colorSpace == target.colorSpace && color.colorRange == target.colorRange &&
            color.colorTransfer == target.colorTransfer && color.hdrStaticInfo == null &&
            color.lumaBitdepth in listOf(-1, 8) && color.chromaBitdepth in listOf(-1, 8)) target else color
    }
}

/** A read-only format view; ownership and release callbacks remain on the original frame. */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
class NormalizedColorFrame(val original: HardwareBufferFrame, private val normalizedFormat: Format) : HardwareBufferFrame by original {
    override fun getFormat(): Format = normalizedFormat
    override fun buildUpon(): HardwareBufferFrame.Builder {
        val builder = original.buildUpon()
        return object : HardwareBufferFrame.Builder {
            override fun setMetadata(metadata: Map<String, Any>): HardwareBufferFrame.Builder {
                builder.setMetadata(metadata)
                return this
            }
            override fun setContentTimeUs(timeUs: Long): HardwareBufferFrame.Builder {
                builder.setContentTimeUs(timeUs)
                return this
            }
            override fun build(): HardwareBufferFrame = NormalizedColorFrame(builder.build(), normalizedFormat)
        }
    }
}
