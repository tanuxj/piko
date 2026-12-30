package app.piko.piko

/** Timeline-level captions become title specs, sorted, clipped to the video and never overlapping. */
object CaptionPlan {
    fun read(value: Any?, videoDurationUs: Long): List<TitleSpec> {
        if (value == null) return emptyList()
        @Suppress("UNCHECKED_CAST")
        val track = value as? Map<String, Any?> ?: throw IllegalArgumentException("Invalid captions.")
        @Suppress("UNCHECKED_CAST")
        val style = track["style"] as? Map<String, Any?> ?: throw IllegalArgumentException("Invalid caption style.")
        @Suppress("UNCHECKED_CAST")
        val cues = track["captions"] as? List<Map<String, Any?>> ?: throw IllegalArgumentException("Invalid captions.")
        require(cues.size <= 2000) { "Too many captions." }
        val size = (style["size"] as Number).toFloat()
        val y = (style["y"] as Number).toFloat()
        val color = style["color"] as String
        val bold = style["bold"] as Boolean
        val background = style["background"] as Boolean
        var previousEnd = 0L
        val specs = mutableListOf<TitleSpec>()
        for (cue in cues.sortedBy { (it["startMs"] as Number).toLong() }) {
            val startMs = (cue["startMs"] as Number).toLong()
            val endMs = (cue["endMs"] as Number).toLong()
            val text = cue["text"] as String
            require(startMs >= 0 && endMs - startMs >= 100 && text.isNotBlank()) { "Invalid caption timing or text." }
            val startUs = startMs * 1000
            require(startUs >= previousEnd) { "Captions must not overlap." }
            val endUs = minOf(endMs * 1000, videoDurationUs)
            previousEnd = endMs * 1000
            if (endUs <= startUs) continue // beyond the video: kept in the project, not rendered
            specs.add(TitleSpec(TitleWindow(startUs, endUs), text, size, 0f, y, color, bold, background))
        }
        return specs
    }
}
