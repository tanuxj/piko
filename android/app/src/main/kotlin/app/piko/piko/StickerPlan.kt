package app.piko.piko

/**
 * Stickers (emoji, symbols, word labels) become title specs. Stickers may overlap in time, but one text
 * layer shows a single item at a time, so they are dealt into rows whose windows never overlap.
 */
object StickerPlan {
    const val MAX = 30
    private val ANIMS = setOf("none", "pop", "bounce", "fade", "slideUp")

    /** One list of specs per row, each sorted and free of overlaps. */
    fun read(value: Any?, videoDurationUs: Long): List<List<TitleSpec>> {
        if (value == null) return emptyList()
        require(value is List<*>) { "Invalid stickers." }
        require(value.size <= MAX) { "Too many stickers." }
        val specs = ArrayList<TitleSpec>()
        val ids = HashSet<String>()
        for (item in value) {
            @Suppress("UNCHECKED_CAST")
            val m = item as? Map<String, Any?> ?: throw IllegalArgumentException("Invalid sticker.")
            require(ids.add(m["id"] as? String ?: throw IllegalArgumentException("Invalid sticker."))) { "Duplicate sticker." }
            val glyph = m["glyph"] as? String ?: throw IllegalArgumentException("Invalid sticker.")
            require(glyph.isNotBlank() && glyph.length <= 16 && !glyph.contains('\n')) { "Invalid sticker." }
            val startMs = (m["startMs"] as? Number)?.toLong() ?: throw IllegalArgumentException("Invalid sticker.")
            val endMs = (m["endMs"] as? Number)?.toLong() ?: throw IllegalArgumentException("Invalid sticker.")
            require(startMs >= 0 && endMs - startMs >= 200) { "Invalid sticker timing." }
            val a = startMs * 1000
            val b = minOf(endMs * 1000, videoDurationUs)
            if (b <= a) continue // beyond the end of the video: kept in the project, not drawn
            val x = (m["x"] as Number).toFloat()
            val y = (m["y"] as Number).toFloat()
            val size = (m["size"] as Number).toFloat()
            val rotation = ((m["rotation"] as? Number)?.toFloat() ?: 0f)
            val color = ((m["color"] as? Number)?.toLong() ?: 0xFFFFFFFFL)
            val anim = m["anim"] as? String ?: "pop"
            require(anim in ANIMS) { "Invalid sticker animation." }
            val label = m["label"] as? Boolean ?: false
            val inName = when (anim) { "pop" -> "scale"; else -> anim }
            val look = TitleLook(
                colorArgb = color, animIn = inName, animOut = if (anim == "none") "none" else "fade",
                animInMs = 350, animOutMs = 250, easing = if (anim == "pop") "overshoot" else "easeOut",
                weight = if (label) 900 else null, strokeWidth = if (label) 6f else 0f,
            )
            val keys = PropTracks.forItem(m["keys"])
            specs.add(TitleSpec(TitleWindow(a, b), glyph, size, x, y, "white", label, false, look, emptyList(), rotation, centered = true,
                keys = keys, keyMs = if (keys.isEmpty) null else { t -> (t - a) / 1000.0 }))
        }
        val rows = ArrayList<MutableList<TitleSpec>>()
        for (spec in specs.sortedBy { it.window.startUs }) {
            val row = rows.firstOrNull { it.last().window.endUs <= spec.window.startUs }
            if (row == null) rows.add(mutableListOf(spec)) else row.add(spec)
        }
        return rows
    }
}
