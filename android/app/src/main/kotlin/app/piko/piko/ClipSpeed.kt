package app.piko.piko

enum class ClipSpeed(val halves: Long, val multiplier: Float) : ClipTime {
    HALF(1, .5f), NORMAL(2, 1f), ONE_AND_HALF(3, 1.5f), TWICE(4, 2f);

    override val isIdentity: Boolean get() = this == NORMAL
    override fun timelineUs(sourceOffsetUs: Long): Long = sourceOffsetUs * 2 / halves
    override fun sourceUs(localTimelineUs: Double): Double = localTimelineUs * halves / 2

    companion object {
        fun fromValue(value: Any?): ClipSpeed {
            require(value is Number && value.toDouble().isFinite()) { "Invalid clip speed." }
            return requireNotNull(entries.firstOrNull { it.multiplier.toDouble() == value.toDouble() }) { "Unsupported clip speed." }
        }
        fun fromClip(clip: Map<String, Any?>): ClipSpeed =
            if (clip.containsKey("speed")) fromValue(clip["speed"]) else NORMAL

        fun durationUs(clip: Map<String, Any?>): Long {
            fun time(key: String): Long {
                val value = clip[key]
                require(value is Number && value.toDouble().isFinite() && value.toDouble() == value.toLong().toDouble())
                return value.toLong()
            }
            val start = time("sourceInMs")
            val end = time("sourceOutMs")
            require(start >= 0 && end > start)
            return ClipTime.fromClip(clip).timelineUs((end - start) * 1000)
        }
    }
}
