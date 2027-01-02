package app.piko.piko

/**
 * Text items: titles on their own timeline row, over any clips. Each one's title is timed from the
 * item's start (keys in ms since then). Items may overlap in time, but one text layer shows a single
 * item at a time, so they are dealt into rows whose windows never overlap: the same rule the timeline
 * uses for its lanes.
 */
object TextPlan {
    const val MAX = 50
    private const val MIN_MS = 300L

    /** A title map (clip title or text item) drawn in [window]; [keyMs] turns composition time into its keys' time. */
    fun spec(title: Map<String, Any?>, window: TitleWindow, keyMs: (Long) -> Double): TitleSpec {
        val text = title["text"] as? String ?: throw IllegalArgumentException("Invalid text.")
        return TitleSpec(window, text, (title["size"] as Number).toFloat(),
            (title["x"] as Number).toFloat(), (title["y"] as Number).toFloat(),
            title["color"] as String, title["bold"] as Boolean, title["background"] as Boolean,
            TitleLook.fromMap(title["look"]),
            keys = PropTracks.forItem(title["keys"]), keyMs = keyMs,
            runs = TextRun.listFrom(title["runs"], text.length))
    }

    /** One list of specs per row, each sorted and free of overlaps. Items past the video's end are not drawn. */
    fun read(value: Any?, videoDurationUs: Long): List<List<TitleSpec>> {
        if (value == null) return emptyList()
        require(value is List<*>) { "Invalid text items." }
        require(value.size <= MAX) { "Too many text items." }
        val placed = ArrayList<Pair<String, TitleSpec>>()
        val ids = HashSet<String>()
        for (item in value) {
            @Suppress("UNCHECKED_CAST")
            val m = item as? Map<String, Any?> ?: throw IllegalArgumentException("Invalid text item.")
            val id = m["id"] as? String ?: throw IllegalArgumentException("Invalid text item.")
            require(ids.add(id)) { "Duplicate text item." }
            val startMs = (m["start"] as? Number)?.toLong() ?: throw IllegalArgumentException("Invalid text item.")
            @Suppress("UNCHECKED_CAST")
            val title = m["title"] as? Map<String, Any?> ?: throw IllegalArgumentException("Invalid text item.")
            val inMs = (title["sourceInMs"] as? Number)?.toLong()
            val outMs = (title["sourceOutMs"] as? Number)?.toLong()
            require(startMs >= 0 && inMs == 0L && outMs != null && outMs >= MIN_MS) { "Invalid text item timing." }
            val a = startMs * 1000
            val b = minOf((startMs + outMs) * 1000, videoDurationUs)
            if (b <= a) continue // beyond the end of the video: kept in the project, not drawn
            placed.add(id to spec(title, TitleWindow(a, b)) { t -> (t - a) / 1000.0 })
        }
        val rows = ArrayList<MutableList<TitleSpec>>()
        // Start time, then id: the order the timeline deals its lanes in.
        for ((_, spec) in placed.sortedWith(compareBy({ it.second.window.startUs }, { it.first }))) {
            val row = rows.firstOrNull { it.last().window.endUs <= spec.window.startUs }
            if (row == null) rows.add(mutableListOf(spec)) else row.add(spec)
        }
        return rows
    }
}
