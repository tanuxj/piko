package app.piko.piko

import kotlin.math.min
import kotlin.math.max

/** Validated, canvas-relative placement shared by preview and export. */
data class VideoOverlaySpec(val path: String, val sourceInMs: Long, val sourceOutMs: Long,
    val sourceDurationMs: Long, val startMs: Long, val x: Float, val y: Float,
    val width: Float, val height: Float, val opacity: Float, val volume: Float,
    val visibleUs: Long, val animation: OverlayAnimation = OverlayAnimation(),
    val mask: ClipMask? = null, val key: ChromaKey? = null,
    val id: String = "overlay", val track: Int = 0,
    /** A photo or PNG: shown for [visibleUs] with no sound, instead of playing a video. */
    val image: Boolean = false,
    /** Keyframes in source ms: x/y are the layer's centre (-1..1), scale times its size, rotation, opacity. */
    val keys: PropTracks = PropTracks.NONE,
    /** Background removal settings as sent ("matte" is resolved by the bridge); null when off. */
    val cutout: Map<*, *>? = null,
    /** Motion blur, 0..1 (see [LayerBlur]); 0 leaves the placing to the compositor. */
    val blur: Float = 0f) {
    val startUs get() = startMs * 1000
    val endUs get() = startUs + visibleUs

    /** Composition time to this layer's source ms (layers play at normal speed), for mask keys. */
    val clock: ClipClock get() = ClipClock(startUs, sourceInMs, ClipSpeed.NORMAL)
    fun pose(timeUs: Long, positioning: Boolean = false): OverlayPose {
        if (keys.isEmpty) return animation.sample(timeUs, startUs, visibleUs,
            x.toDouble(),y.toDouble(),width.toDouble(),height.toDouble(),opacity.toDouble(),positioning)
        val ms = sourceInMs + (timeUs - startUs) / 1000.0
        val scale = keys.at("scale", ms, 1f).coerceAtLeast(.01f).toDouble()
        val w = width * scale; val h = height * scale
        val cx = keys.at("x", ms, 2f * (x + width / 2) - 1f).toDouble()
        val cy = keys.at("y", ms, 2f * (y + height / 2) - 1f).toDouble()
        return animation.sample(timeUs, startUs, visibleUs, (cx + 1) / 2 - w / 2, (cy + 1) / 2 - h / 2, w, h,
            keys.at("opacity", ms, opacity).coerceIn(0f, 1f).toDouble(), positioning)
            .copy(rotation = keys.at("rotation", ms, 0f).toDouble())
    }
    fun alpha(timeUs: Long): Float = pose(timeUs).alpha.toFloat()

    /** True when the layer places itself, blurred, on a canvas-sized frame (see [LayerBlur]). */
    val blurred get() = MotionBlur.shutterUs(blur.toDouble()) > 0

    /**
     * The layer's placement at [timeUs] as a [LayerBlur] matrix. Times outside the layer are read at its first or
     * last frame, so a shutter at either end doesn't reach for a pose the layer never shows.
     */
    fun matrix(timeUs: Long, aspect: Double, positioning: Boolean = false): DoubleArray =
        LayerBlur.pose(pose(timeUs.coerceIn(startUs, maxOf(startUs, endUs - 1)), positioning), aspect)
    companion object {
        fun read(value: Any?, canvasWidth: Int, canvasHeight: Int, durationUs: Long): VideoOverlaySpec? {
            if (value == null) return null
            require(value is Map<*, *>) { "Invalid video overlay." }
            fun number(key: String): Double = (value[key] as? Number)?.toDouble()?.also {
                require(it.isFinite()) { "Invalid overlay $key." }
            } ?: throw IllegalArgumentException("Missing overlay $key.")
            fun integer(key: String): Long = number(key).also {
                require(it >= 0 && it <= Int.MAX_VALUE && it == it.toLong().toDouble())
            }.toLong()
            val sourceIn = integer("sourceInMs")
            val sourceOut = integer("sourceOutMs")
            val sourceDuration = integer("sourceDurationMs")
            val start = integer("startMs")
            val sw = integer("sourceWidth")
            val sh = integer("sourceHeight")
            require(sw > 0 && sh > 0 && sourceOut > sourceIn && sourceOut <= sourceDuration)
            val x = number("x"); val y = number("y"); val w = number("width")
            val h = w * canvasWidth / canvasHeight * sh / sw
            val opacity = number("opacity"); val volume = number("volume")
            require(w > 0 && x >= 0 && y >= 0 && x+w <= 1.0000001 && y+h <= 1.0000001)
            require(opacity in 0.0..1.0 && volume in 0.0..1.0)
            val path = value["path"] as? String ?: throw IllegalArgumentException("Missing overlay source.")
            require(path.isNotEmpty())
            return VideoOverlaySpec(path, sourceIn, sourceOut, sourceDuration, start,
                x.toFloat(), y.toFloat(), w.toFloat(), h.toFloat(), opacity.toFloat(), volume.toFloat(),
                min((sourceOut-sourceIn)*1000, max(0, durationUs-start*1000)), OverlayAnimation.read(value["animation"]),
                ClipMask.fromMap(value["mask"]), ChromaKey.fromMap(value["key"]),
                (value["id"] as? String)?.takeIf { it.isNotEmpty() } ?: "overlay",
                (value["track"] as? Number)?.toInt()?.also { require(it in 0 until OverlayPlan.MAX_TRACKS) { "Invalid overlay track." } } ?: 0,
                image = when (value["kind"] as? String ?: "video") { "image" -> true; "video" -> false; else -> throw IllegalArgumentException("Invalid overlay source.") },
                keys = PropTracks.forItem(value["keys"], PropTracks.MASK_PROPS),
                cutout = value["cutout"] as? Map<*, *>,
                blur = ((value["blur"] as? Number)?.toDouble() ?: 0.0).also {
                    require(it.isFinite() && it in 0.0..1.0) { "Invalid overlay blur." }
                }.toFloat())
        }
    }
}

/** Several video layers: which sequence each rides on and how they are drawn, top first. */
object OverlayPlan {
    const val MAX_TRACKS = 4

    fun readAll(value: Any?, canvasWidth: Int, canvasHeight: Int, durationUs: Long): List<VideoOverlaySpec> {
        if (value == null) return emptyList()
        require(value is List<*>) { "Invalid video overlays." }
        return value.mapNotNull { VideoOverlaySpec.read(it, canvasWidth, canvasHeight, durationUs) }.also { layers ->
            require(layers.map { it.id }.toSet().size == layers.size) { "Duplicate video overlay identity." }
        }
    }

    /**
     * One list per sequence. A higher track comes first, because the first
     * input is drawn on top. Clips on one sequence never overlap; if two on the
     * same track do, the later one moves to an extra sequence instead of failing.
     */
    fun rows(layers: List<VideoOverlaySpec>): List<List<VideoOverlaySpec>> {
        val rows = mutableListOf<MutableList<VideoOverlaySpec>>()
        for (track in layers.map { it.track }.distinct().sortedDescending()) {
            val own = mutableListOf<MutableList<VideoOverlaySpec>>()
            for (layer in layers.filter { it.track == track }.sortedBy { it.startUs }) {
                val row = own.firstOrNull { it.last().endUs <= layer.startUs }
                if (row == null) own.add(mutableListOf(layer)) else row.add(layer)
            }
            rows.addAll(own)
        }
        return rows
    }
}
