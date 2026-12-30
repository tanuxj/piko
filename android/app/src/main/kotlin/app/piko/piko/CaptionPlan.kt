package app.piko.piko

/**
 * Timeline-level captions become title specs, sorted, clipped to the video and never overlapping.
 * With a word effect (karaoke, spotlight, build up, word pop) one caption becomes one spec per word,
 * each showing for as long as that word is current.
 */
object CaptionPlan {
    val MODES = setOf("line", "karaoke", "spotlight", "build", "pop")
    private const val DEFAULT_HIGHLIGHT = 0xFFFFDA69L

    /** One word and when it starts, in timeline ms. */
    class Word(val text: String, val startMs: Long)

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
        val mode = style["mode"] as? String ?: "line"
        require(mode in MODES) { "Invalid caption effect." }
        val highlight = ((style["highlight"] as? Number)?.toLong() ?: DEFAULT_HIGHLIGHT).toInt()
        val look = TitleLook.fromMap(style["look"])
        // Each word is its own spec, so an entrance animation would restart on every word.
        val wordLook = if (mode == "karaoke" || mode == "spotlight" || mode == "build") look.copy(animIn = "none", animOut = "none") else look
        var previousEnd = 0L
        val specs = mutableListOf<TitleSpec>()
        for (cue in cues.sortedBy { (it["startMs"] as Number).toLong() }) {
            val startMs = (cue["startMs"] as Number).toLong()
            val endMs = (cue["endMs"] as Number).toLong()
            val text = cue["text"] as String
            require(startMs >= 0 && endMs - startMs >= 100 && text.isNotBlank()) { "Invalid caption timing or text." }
            val startUs = startMs * 1000
            require(startUs >= previousEnd) { "Captions must not overlap." }
            previousEnd = endMs * 1000
            val words = if (mode == "line") emptyList() else wordsOf(cue, text, startMs, endMs)
            if (mode == "line" || words.size < 2) {
                val endUs = minOf(endMs * 1000, videoDurationUs)
                if (endUs <= startUs) continue // beyond the video: kept in the project, not rendered
                specs.add(TitleSpec(TitleWindow(startUs, endUs), text, size, 0f, y, color, bold, background, look))
                continue
            }
            for ((i, word) in words.withIndex()) {
                val from = if (i == 0) startMs else word.startMs
                val to = if (i + 1 < words.size) words[i + 1].startMs else endMs
                val a = from * 1000
                val b = minOf(to * 1000, videoDurationUs)
                if (b <= a) continue
                val marks = when (mode) {
                    "karaoke" -> listOf(WordMark(0, i + 1, highlight))
                    "spotlight" -> listOf(WordMark(i, i + 1, highlight))
                    "build" -> if (i + 1 < words.size) listOf(WordMark(i + 1, words.size, 0)) else emptyList()
                    else -> emptyList()
                }
                val shown = if (mode == "pop") word.text else text
                specs.add(TitleSpec(TitleWindow(a, b), shown, size, 0f, y, color, bold, background, wordLook, marks))
            }
        }
        return specs
    }

    /**
     * The second line of bilingual captions: one spec per caption that has a translation, in the translation colour,
     * a little smaller, placed under the caption (above it when the caption sits at the bottom edge).
     * [canvasWidth]/[canvasHeight] are the rendered canvas in pixels and [scale] the text scale (see PreviewCanvas).
     */
    fun readTranslations(value: Any?, videoDurationUs: Long, canvasWidth: Int, canvasHeight: Int, scale: Float): List<TitleSpec> {
        if (value == null) return emptyList()
        @Suppress("UNCHECKED_CAST")
        val track = value as? Map<String, Any?> ?: throw IllegalArgumentException("Invalid captions.")
        @Suppress("UNCHECKED_CAST")
        val style = track["style"] as? Map<String, Any?> ?: throw IllegalArgumentException("Invalid caption style.")
        @Suppress("UNCHECKED_CAST")
        val cues = track["captions"] as? List<Map<String, Any?>> ?: throw IllegalArgumentException("Invalid captions.")
        val size = (style["size"] as Number).toFloat()
        val y = (style["y"] as Number).toFloat()
        val bold = style["bold"] as Boolean
        val background = style["background"] as Boolean
        val mode = style["mode"] as? String ?: "line"
        require(mode in MODES) { "Invalid caption effect." }
        val colour = ((style["translationColor"] as? Number)?.toLong() ?: DEFAULT_HIGHLIGHT)
        val baseLook = TitleLook.fromMap(style["look"])
        val look = (if (mode == "line") baseLook else baseLook.copy(animIn = "none", animOut = "none")).copy(colorArgb = colour)
        val secondSize = (size * 0.78f).coerceAtLeast(24f)
        var previousEnd = 0L
        val specs = mutableListOf<TitleSpec>()
        for (cue in cues.sortedBy { (it["startMs"] as Number).toLong() }) {
            val text = (cue["translation"] as? String)?.takeIf { it.isNotBlank() } ?: continue
            val startMs = (cue["startMs"] as Number).toLong()
            val endMs = (cue["endMs"] as Number).toLong()
            require(startMs >= 0 && endMs - startMs >= 100 && text.length <= 120) { "Invalid caption translation." }
            require(startMs * 1000 >= previousEnd) { "Captions must not overlap." }
            previousEnd = endMs * 1000
            val a = startMs * 1000
            val b = minOf(endMs * 1000, videoDurationUs)
            if (b <= a) continue
            val first = cue["text"] as String
            val ty = secondLineY(y, size * scale, linesOf(first, size * scale, canvasWidth), secondSize * scale,
                linesOf(text, secondSize * scale, canvasWidth), canvasHeight)
            specs.add(TitleSpec(TitleWindow(a, b), text, secondSize, 0f, ty, "white", bold, background, look))
        }
        return specs
    }

    /** How many lines [text] takes: its own line breaks plus an estimate of wrapping at 88% of the width. */
    fun linesOf(text: String, sizePx: Float, canvasWidth: Int): Int {
        val perLine = ((canvasWidth * 0.88f) / (sizePx * 0.5f)).toInt().coerceAtLeast(4)
        return text.split('\n').sumOf { ((it.length + perLine - 1) / perLine).coerceAtLeast(1) }.coerceIn(1, 6)
    }

    /**
     * Title positions hug the frame edge (see PikoTitleOverlay), so a vertical position [y] puts the centre of a text
     * of height h at y * (0.45 H - h / 2) pixels from the middle. This finds the position that puts the second line
     * just below the first, or just above it when there is no room below.
     */
    fun secondLineY(y: Float, sizePx: Float, lines: Int, secondPx: Float, secondLines: Int, canvasHeight: Int): Float {
        val h1 = lines * sizePx * 1.3f
        val h2 = secondLines * secondPx * 1.3f
        val gap = sizePx * 0.08f
        val half = 0.45f * canvasHeight
        val centre = y * (half - h1 / 2)
        val below = (centre + (h1 + h2) / 2 + gap) / (half - h2 / 2)
        if (below <= 0.95f) return below.coerceIn(-0.95f, 0.95f)
        return ((centre - (h1 + h2) / 2 - gap) / (half - h2 / 2)).coerceIn(-0.95f, 0.95f)
    }

    /**
     * The words of a caption with their start times: the recognised ones when the caption has them,
     * otherwise the text spread over the caption in proportion to word length.
     */
    fun wordsOf(cue: Map<String, Any?>, text: String, startMs: Long, endMs: Long): List<Word> {
        val parts = text.split(Regex("\\s+")).filter { it.isNotEmpty() }
        @Suppress("UNCHECKED_CAST")
        val given = cue["words"] as? List<List<Any?>>
        val raw = if (given != null) {
            require(given.size == parts.size) { "Caption words do not match its text." }
            given.mapIndexed { i, w ->
                require(w.size == 3) { "Invalid caption word." }
                Word(parts[i], (w[1] as Number).toLong())
            }
        } else {
            val total = parts.sumOf { it.length + 1 }
            var at = 0
            parts.map { p ->
                val start = startMs + (endMs - startMs) * at / total
                at += p.length + 1
                Word(p, start)
            }
        }
        // Starts must rise and stay inside the caption.
        var last = startMs - 1
        return raw.map { w ->
            val s = w.startMs.coerceIn(maxOf(startMs, last + 1), maxOf(startMs, endMs - 1))
            last = s
            Word(w.text, s)
        }
    }
}
