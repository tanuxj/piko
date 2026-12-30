package app.piko.piko

/** Fit both requested ramps to the audible clip without changing stored edits. */
data class AudioFadeTimes(val fadeInMs: Long, val fadeOutMs: Long) {
    companion object {
        const val MAX_DURATION_MS = 10_000L

        fun requestedMs(values: Map<String, Any?>, key: String): Long {
            if (!values.containsKey(key)) return 0L
            val value = requireNotNull(values[key] as? Number) { "Invalid audio fade." }.toDouble()
            require(value.isFinite() && value >= 0 && value <= MAX_DURATION_MS && value == value.toLong().toDouble()) {
                "Audio fade must be a whole number of milliseconds from 0 to 10000."
            }
            return value.toLong()
        }

        fun fit(audibleMs: Long, fadeInMs: Long, fadeOutMs: Long): AudioFadeTimes {
            require(audibleMs >= 0)
            require(fadeInMs in 0..MAX_DURATION_MS && fadeOutMs in 0..MAX_DURATION_MS)
            val total = fadeInMs + fadeOutMs
            if (total <= audibleMs) return AudioFadeTimes(fadeInMs, fadeOutMs)
            // This branch has audibleMs < total <= 20000, so multiplication is bounded.
            val fadeIn = audibleMs * fadeInMs / total
            return AudioFadeTimes(fadeIn, audibleMs - fadeIn)
        }
    }
}
