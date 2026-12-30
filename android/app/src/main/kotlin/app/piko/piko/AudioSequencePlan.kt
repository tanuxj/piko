package app.piko.piko

import kotlin.math.min

private fun audioInteger(map: Map<*, *>, key: String, default: Long? = null): Long {
    val value = map[key] ?: return requireNotNull(default) { "Missing audio $key." }
    require(value is Number && value.toDouble().isFinite() && value.toDouble() == value.toLong().toDouble()) {
        "Invalid audio $key."
    }
    return value.toLong()
}

data class AudioGainEnvelope(val sourceInMs: Long, val sourceOutMs: Long,
    val fadeInMs: Long, val fadeOutMs: Long) {
    fun validate(durationMs: Long) {
        require(sourceInMs >= 0 && sourceOutMs > sourceInMs && sourceOutMs <= durationMs &&
            fadeInMs in 0..10000 && fadeOutMs in 0..10000 && fadeInMs+fadeOutMs <= sourceOutMs-sourceInMs) {
            "Invalid split audio envelope."
        }
    }
    fun gainAtSourceUs(timeUs: Double): Float {
        val time = timeUs/1000
        val fadeIn = if (fadeInMs == 0L) (if(time < sourceInMs) 0.0 else 1.0) else (time-sourceInMs)/fadeInMs
        val fadeOut = if (fadeOutMs == 0L) (if(time >= sourceOutMs) 0.0 else 1.0) else (sourceOutMs-time)/fadeOutMs
        return min(fadeIn,fadeOut).coerceIn(0.0,1.0).toFloat()
    }
    companion object {
        fun fromMap(value: Any?, durationMs: Long): AudioGainEnvelope? {
            if (value == null) return null
            require(value is Map<*, *>)
            return AudioGainEnvelope(audioInteger(value,"sourceInMs"),audioInteger(value,"sourceOutMs"),
                audioInteger(value,"fadeInMs"),audioInteger(value,"fadeOutMs")).also { it.validate(durationMs) }
        }
    }
}

data class AudioClipSpec(val id: String, val path: String, val sourceInMs: Long,
    val sourceOutMs: Long, val sourceDurationMs: Long, val startMs: Long, val volume: Float,
    val fadeInMs: Long, val fadeOutMs: Long, val envelope: AudioGainEnvelope?, val audibleMs: Long,
    val chain: AudioChain = AudioChain.NONE, val anim: PropTracks = PropTracks(emptyMap()),
    val fadeCurve: String = "linear") {
    val endMs: Long get() = startMs+audibleMs
    companion object {
        fun fromMap(value: Any?, videoDurationMs: Long): AudioClipSpec {
            require(value is Map<*, *>)
            val id = value["id"] as? String
            val path = value["path"] as? String
            require(!id.isNullOrBlank() && !path.isNullOrBlank()) { "Missing audio identity or file." }
            val sourceIn = audioInteger(value,"sourceInMs")
            val sourceOut = audioInteger(value,"sourceOutMs")
            val duration = audioInteger(value,"sourceDurationMs")
            val start = audioInteger(value,"startMs")
            val rawVolume = value["volume"]
            require(rawVolume is Number && rawVolume.toDouble().isFinite() && rawVolume.toDouble() in 0.0..1.0)
            val fadeIn = audioInteger(value,"fadeInMs",0)
            val fadeOut = audioInteger(value,"fadeOutMs",0)
            require(sourceIn >= 0 && sourceOut > sourceIn && sourceOut <= duration && start >= 0 &&
                fadeIn in 0..min(10000,duration) && fadeOut in 0..min(10000,duration)) {
                "Invalid audio trim, placement, or fades."
            }
            return AudioClipSpec(id,path,sourceIn,sourceOut,duration,start,rawVolume.toFloat(),fadeIn,fadeOut,
                AudioGainEnvelope.fromMap(value["envelope"],duration),
                min(sourceOut-sourceIn,(videoDurationMs-start).coerceAtLeast(0)),
                AudioChain.fromMap(value["afx"]), PropTracks.fromMap(value["anim"]),
                (value["fadeCurve"] as? String ?: "linear").also { require(it in AudioCurves.NAMES) { "Unknown fade curve." } })
        }
    }
}

object AudioSequencePlan {
    fun read(value: Any?, videoDurationMs: Long): List<AudioClipSpec> {
        require(videoDurationMs >= 0)
        if (value == null) return emptyList()
        require(value is List<*>)
        return value.map { AudioClipSpec.fromMap(it,videoDurationMs) }.also { clips ->
            require(clips.map { it.id }.toSet().size == clips.size) { "Duplicate audio clip identity." }
        }
    }
    /** Reuse a decoder for disjoint items, and mix overlaps on separate sequences. */
    fun pack(clips: List<AudioClipSpec>): List<List<AudioClipSpec>> {
        val rows = mutableListOf<MutableList<AudioClipSpec>>()
        for (clip in clips.filter { it.audibleMs > 0 && it.volume > 0 }.sortedBy { it.startMs }) {
            val row = rows.firstOrNull { it.last().endMs <= clip.startMs }
            if (row == null) rows.add(mutableListOf(clip)) else row.add(clip)
        }
        return rows
    }
}
