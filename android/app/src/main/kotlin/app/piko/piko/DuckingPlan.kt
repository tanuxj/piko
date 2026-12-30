package app.piko.piko

import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow

enum class DuckingStrength(val key: String, val reductionDb: Int) {
    LIGHT("light", 6), MEDIUM("medium", 12), STRONG("strong", 18);
    val gain: Float get() = 10.0.pow(-reductionDb / 20.0).toFloat()
}

data class DuckingSettings(val enabled: Boolean = false, val strength: DuckingStrength = DuckingStrength.MEDIUM) {
    companion object {
        fun fromMap(value: Any?): DuckingSettings {
            if (value == null) return DuckingSettings()
            require(value is Map<*, *> && value["enabled"] is Boolean) { "Invalid voice balance settings." }
            val strength = DuckingStrength.entries.firstOrNull { it.key == value["strength"] }
            requireNotNull(strength) { "Invalid voice balance strength." }
            return DuckingSettings(value["enabled"] as Boolean, strength)
        }
    }
}

/** Immutable composition-time automation. Nearby takes share one hold; gains never stack. */
class DuckingPlan private constructor(private val points: List<Point>) {
    private data class Point(val timeUs: Double, val gain: Float)
    val hasEffect: Boolean get() = points.isNotEmpty()

    fun gainAtUs(timeUs: Double): Float {
        if (points.isEmpty() || timeUs < points.first().timeUs || timeUs >= points.last().timeUs) return 1f
        var lo = 0
        var hi = points.lastIndex
        while (lo + 1 < hi) {
            val mid = (lo + hi) ushr 1
            if (points[mid].timeUs <= timeUs) lo = mid else hi = mid
        }
        val from = points[lo]
        val to = points[hi]
        return (from.gain + (to.gain - from.gain) * (timeUs - from.timeUs) / (to.timeUs - from.timeUs)).toFloat()
    }

    companion object {
        const val ATTACK_MS = 200L
        const val RELEASE_MS = 600L

        fun create(settings: DuckingSettings, voices: List<AudioClipSpec>, durationMs: Long): DuckingPlan {
            require(durationMs >= 0)
            if (!settings.enabled) return DuckingPlan(emptyList())
            val intervals = voices.filter { it.volume > 0 && it.audibleMs > 0 }.mapNotNull { voice ->
                // Moving a split take may expose source time outside its inherited envelope.
                val start = max(voice.startMs, voice.startMs + max(0, (voice.envelope?.sourceInMs ?: voice.sourceInMs) - voice.sourceInMs))
                val end = min(durationMs, min(voice.endMs, voice.startMs + (voice.envelope?.sourceOutMs ?: voice.sourceOutMs) - voice.sourceInMs))
                if (end > start) start to end else null
            }.sortedBy { it.first }
            val merged = mutableListOf<Pair<Long, Long>>()
            for ((start, end) in intervals) {
                val previous = merged.lastOrNull()
                if (previous != null && start - previous.second <= ATTACK_MS + RELEASE_MS) {
                    merged[merged.lastIndex] = previous.first to max(previous.second, end)
                } else merged.add(start to end)
            }
            val points = mutableListOf<Point>()
            for ((start, end) in merged) {
                val attackStart = max(0, start - ATTACK_MS)
                if (attackStart < start) points.add(Point(attackStart * 1000.0, 1f))
                points.add(Point(start * 1000.0, settings.strength.gain))
                points.add(Point(end * 1000.0, settings.strength.gain))
                points.add(Point((end + RELEASE_MS) * 1000.0, 1f))
            }
            return DuckingPlan(points.toList())
        }
    }
}
