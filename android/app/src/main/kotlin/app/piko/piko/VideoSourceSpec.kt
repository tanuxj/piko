package app.piko.piko

/** A frozen image uses a selected virtual source range, but has no encoded audio. */
data class VideoSourceSpec(val image: Boolean, val sourceInMs: Long, val sourceOutMs: Long,
    val sourceDurationMs: Long, val speed: ClipSpeed) {
    val selectedDurationMs: Long get() = sourceOutMs - sourceInMs
    val itemDurationUs: Long get() = (if (image) selectedDurationMs else sourceDurationMs) * 1000
    companion object {
        fun fromMap(clip: Map<String, Any?>): VideoSourceSpec {
            val kind = clip["kind"] ?: "video"
            require(kind == "video" || kind == "image") { "Unsupported visual source." }
            fun time(key: String): Long {
                val value = clip[key]
                require(value is Number && value.toDouble().isFinite() && value.toDouble() == value.toLong().toDouble())
                return value.toLong()
            }
            val start = time("sourceInMs")
            val end = time("sourceOutMs")
            val duration = time("sourceDurationMs")
            val speed = ClipSpeed.fromClip(clip)
            require(start >= 0 && end > start && end <= duration)
            val image = kind == "image"
            require(!image || (speed == ClipSpeed.NORMAL && clip["speedCurve"] == null && duration <= 10000)) { "Invalid held-frame timing." }
            return VideoSourceSpec(image, start, end, duration, speed)
        }
    }
}
