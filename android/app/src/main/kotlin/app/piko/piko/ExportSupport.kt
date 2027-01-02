package app.piko.piko

import android.media.MediaCodecInfo
import android.media.MediaCodecList

/** What this phone's encoders can actually produce, so unsupported options are never offered. */
object ExportSupport {
    private fun encoders(mime: String): List<MediaCodecInfo> =
        MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos
            .filter { it.isEncoder && it.supportedTypes.any { t -> t.equals(mime, ignoreCase = true) } }

    /** Null when [options] can be encoded at [width] x [height]; otherwise a plain-language reason. */
    fun problem(options: ExportOptions, width: Int, height: Int, fps: Int): String? {
        val list = encoders(options.mime)
        val name = if (options.codec == "h265") "H.265" else "H.264"
        if (list.isEmpty()) return "This phone has no $name encoder. Choose H.264."
        val bitrate = options.bitrate(width, height)
        val ok = list.any { info ->
            val caps = info.getCapabilitiesForType(options.mime).videoCapabilities
            caps.isSizeSupported(width, height) && caps.areSizeAndRateSupported(width, height, fps.toDouble()) &&
                bitrate <= caps.bitrateRange.upper
        }
        if (ok) return null
        val sizeOk = list.any { it.getCapabilitiesForType(options.mime).videoCapabilities.isSizeSupported(width, height) }
        return when {
            !sizeOk -> "This phone cannot encode $name at ${width}x$height. Choose a lower resolution."
            else -> "This phone cannot encode $name at ${width}x$height with ${bitrate / 1_000_000} Mbps at $fps fps. Lower the frame rate or bitrate."
        }
    }

    /**
     * [options], or the same at the next lower quality preset [accepts] takes (higher, then balanced, then
     * smaller), for renders the user did not set up themselves, such as a group. Unchanged with an explicit
     * bitrate, or when nothing lower is accepted either.
     */
    fun fitQuality(options: ExportOptions, accepts: (ExportOptions) -> Boolean): ExportOptions {
        if (options.bitrateMbps != null || accepts(options)) return options
        val order = listOf("higher", "balanced", "smaller")
        return order.drop(order.indexOf(options.quality) + 1).map { options.copy(quality = it) }
            .firstOrNull(accepts) ?: options
    }

    /** codec -> resolutions the phone can encode for a frame of [baseWidth] x [baseHeight] at [fps]. */
    fun resolutions(baseWidth: Int, baseHeight: Int, fps: Int): Map<String, List<Int>> =
        listOf("h264", "h265").associateWith { codec ->
            ExportOptions.RESOLUTIONS.filter {
                val o = ExportOptions(resolution = it, codec = codec)
                problem(o, o.width(baseWidth), o.height(baseHeight), fps) == null
            }
        }
}
