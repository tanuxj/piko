package app.piko.piko

import kotlin.math.min

/** Fit a clip's incoming/outgoing overlap together, keeping at most two live layers. */
class TransitionTimeline(val durationsMs: List<Long>, requestedMs: List<Long>, preciseDurationsUs: List<Long>? = null,
    kinds: List<String>? = null, directions: List<String>? = null,
    intensities: List<Float>? = null, easings: List<String>? = null, colors: List<Int>? = null,
    gapsBeforeMs: List<Long>? = null) {
    /** Look of the join INTO clip i (index 0 is unused). */
    val kinds: List<String> = kinds ?: durationsMs.map { "dissolve" }
    val directions: List<String> = directions ?: durationsMs.map { "left" }
    val intensities: List<Float> = intensities ?: durationsMs.map { 1f }
    val easings: List<String> = easings ?: durationsMs.map { "auto" }
    val colors: List<Int> = colors ?: durationsMs.map { DEFAULT_COLOR }
    val durationsUs = preciseDurationsUs?.toList() ?: durationsMs.map { it * 1000 }
    val startsUs: List<Long>
    val durationUs: Long
    val startsMs: List<Long>
    val overlapsMs: List<Long>
    val durationMs: Long
    val hasDissolves: Boolean
    val gapsBeforeMs = gapsBeforeMs?.toList() ?: durationsMs.map { 0L }
    val hasGaps: Boolean get() = gapsBeforeMs.any { it > 0L }
    private val laneIndices = Array(2) { lane -> durationsMs.indices.filter { it % 2 == lane } }

    init {
        require(durationsMs.size == requestedMs.size && durationsMs.all { it > 0 })
        require(this.kinds.size == durationsMs.size && this.kinds.all { it in TransitionFx.KINDS })
        require(this.directions.size == durationsMs.size && this.directions.all { it in TransitionFx.DIRECTIONS })
        require(this.intensities.size == durationsMs.size && this.intensities.all { it.isFinite() && it in 0f..1f })
        require(this.easings.size == durationsMs.size && this.easings.all { it in TransitionFx.EASINGS })
        require(this.colors.size == durationsMs.size)
        require(durationsUs.size == durationsMs.size && durationsUs.all { it > 0 })
        require(this.gapsBeforeMs.size == durationsMs.size && this.gapsBeforeMs.all { it in 0L..86400000L })
        require(requestedMs.all { it in 0L..2000L } && (requestedMs.isEmpty() || requestedMs.first() == 0L))
        val starts = mutableListOf<Long>()
        val overlaps = mutableListOf<Long>()
        val capacities = durationsUs.map { it / 1000 }
        for (index in durationsMs.indices) {
            val overlap = if (index == 0 || this.gapsBeforeMs[index] > 0) 0L else min(requestedMs[index], min(capacities[index-1], capacities[index]))
            overlaps.add(overlap)
        }
        for (index in durationsMs.indices) {
            val outgoing = overlaps.getOrElse(index+1) { 0L }
            val total = overlaps[index] + outgoing
            if (total > capacities[index]) {
                val incoming = capacities[index] * overlaps[index] / total
                overlaps[index] = incoming
                if (index+1 < overlaps.size) overlaps[index+1] = capacities[index]-incoming
            }
        }
        var end = 0L
        for (index in durationsMs.indices) {
            starts.add(end + this.gapsBeforeMs[index]*1000 - overlaps[index]*1000)
            end = starts.last() + durationsUs[index]
        }
        startsUs = starts.toList()
        startsMs = starts.map { (it + 500) / 1000 }
        overlapsMs = overlaps.toList()
        durationUs = end
        durationMs = (end + 500) / 1000
        hasDissolves = overlaps.any { it > 0 }
    }

    fun fadeOutMs(index: Int): Long = overlapsMs.getOrElse(index+1) { 0L }

    /** The single main input includes odd and even clips, with black gaps. */
    fun singleLaneState(timeUs: Long): LaneState {
        val i = startsUs.binarySearch(timeUs).let { if (it >= 0) it else -it - 2 }
        return LaneState(alpha = if (i >= 0 && timeUs < startsUs[i] + durationsUs[i]) 1f else 0f)
    }

    fun alpha(lane: Int, timeUs: Long): Float {
        require(lane in 0..1)
        val indices = laneIndices[lane]
        var low = 0
        var high = indices.lastIndex
        var candidate = -1
        while (low <= high) {
            val mid = (low+high) ushr 1
            if (startsUs[indices[mid]] <= timeUs) { candidate = indices[mid]; low = mid+1 }
            else high = mid-1
        }
        if (candidate < 0) return 0f
        val localUs = timeUs - startsUs[candidate]
        val durationUs = durationsUs[candidate]
        if (localUs >= durationUs) return 0f
        // Input 0 is drawn over input 1. Keeping the lower image opaque avoids
        // double attenuation (a dark dip) from alpha-over composition.
        if (lane == 1) return 1f
        val inUs = overlapsMs[candidate]*1000
        val outUs = fadeOutMs(candidate)*1000
        return when {
            inUs > 0 && localUs < inUs -> localUs.toFloat()/inUs
            outUs > 0 && localUs >= durationUs-outUs -> (durationUs-localUs).toFloat()/outUs
            else -> 1f
        }.coerceIn(0f, 1f)
    }

    private fun candidate(lane: Int, timeUs: Long): Int {
        val indices = laneIndices[lane]
        var low = 0
        var high = indices.lastIndex
        var found = -1
        while (low <= high) {
            val mid = (low + high) ushr 1
            if (startsUs[indices[mid]] <= timeUs) { found = indices[mid]; low = mid + 1 } else high = mid - 1
        }
        return found
    }

    /** Alpha, zoom and offset for a lane, following the kind of each join. */
    fun laneState(lane: Int, timeUs: Long): LaneState {
        require(lane in 0..1)
        val c = candidate(lane, timeUs)
        if (c < 0) return LaneState(alpha = 0f)
        val localUs = timeUs - startsUs[c]
        val durationUs = durationsUs[c]
        if (localUs >= durationUs) return LaneState(alpha = 0f)
        val inUs = overlapsMs[c] * 1000
        val outUs = fadeOutMs(c) * 1000
        val top = lane == 0
        return when {
            inUs > 0 && localUs < inUs -> TransitionFx.state(kinds[c], directions[c], true, top, TransitionFx.ease(easings[c], localUs.toFloat() / inUs), intensities[c])
            outUs > 0 && localUs >= durationUs - outUs ->
                TransitionFx.state(kinds[c + 1], directions[c + 1], false, top,
                    TransitionFx.ease(easings[c + 1], (localUs - (durationUs - outUs)).toFloat() / outUs), intensities[c + 1])
            else -> LaneState()
        }
    }

    /** Whether this clip takes part in a join drawn by a shader (wipes, blur, RGB split...). */
    fun usesShader(index: Int): Boolean =
        (overlapsMs.getOrElse(index) { 0L } > 0 && kinds[index] in TransitionShaders.CODES) ||
            (overlapsMs.getOrElse(index + 1) { 0L } > 0 && kinds[index + 1] in TransitionShaders.CODES)

    /** Uniforms for clip [index] at [timeUs]; null when the clip is not inside a shader join. */
    fun shaderParams(index: Int, timeUs: Long): FloatArray? {
        val local = timeUs - startsUs[index]
        val length = durationsUs[index]
        if (local < 0 || local >= length) return null
        val inUs = overlapsMs[index] * 1000
        val outUs = fadeOutMs(index) * 1000
        val top = index % 2 == 0
        return when {
            inUs > 0 && local < inUs && kinds[index] in TransitionShaders.CODES ->
                TransitionShaders.params(kinds[index], directions[index], true, top,
                    TransitionFx.ease(easings[index], local.toFloat() / inUs), intensities[index])
            outUs > 0 && local >= length - outUs && kinds[index + 1] in TransitionShaders.CODES ->
                TransitionShaders.params(kinds[index + 1], directions[index + 1], false, top,
                    TransitionFx.ease(easings[index + 1], (local - (length - outUs)).toFloat() / outUs), intensities[index + 1])
            else -> null
        }
    }

    /** Strength of a flash colour at a time, from whichever join is under way. */
    fun flashAlpha(channel: Int, timeUs: Long): Float {
        // Joins never overlap each other in time, so search the join that starts last before timeUs.
        var low = 1
        var high = startsUs.lastIndex
        var found = -1
        while (low <= high) {
            val mid = (low + high) ushr 1
            if (startsUs[mid] <= timeUs) { found = mid; low = mid + 1 } else high = mid - 1
        }
        if (found < 1) return 0f
        val len = overlapsMs[found] * 1000
        val local = timeUs - startsUs[found]
        if (len <= 0 || local >= len) return 0f
        return TransitionFx.flash(kinds[found], channel, TransitionFx.ease(easings[found], local.toFloat() / len), intensities[found])
    }

    /** ARGB of the configurable flash colour for the join under way at [timeUs]. */
    fun flashColor(timeUs: Long): Int {
        var low = 1
        var high = startsUs.lastIndex
        var found = -1
        while (low <= high) {
            val mid = (low + high) ushr 1
            if (startsUs[mid] <= timeUs) { found = mid; low = mid + 1 } else high = mid - 1
        }
        if (found < 1) return DEFAULT_COLOR
        return when (kinds[found]) { "fadeWhite", "flash" -> 0xFFFFFFFF.toInt(); else -> colors[found] }
    }

    val hasFlashes: Boolean get() = (1 until durationsMs.size).any { overlapsMs[it] > 0 && kinds[it] in TransitionFx.FLASH_KINDS }

    companion object {
        const val DEFAULT_COLOR = 0xFF0B1E5B.toInt()
        fun fromClips(clips: List<Map<String, Any?>>): TransitionTimeline {
            val precise = clips.map { ClipSpeed.durationUs(it) }
            return TransitionTimeline(
            precise.map { ((it + 500) / 1000).coerceAtLeast(1) },
            clips.map { clip ->
                if (!clip.containsKey("transitionInMs")) 0L else {
                    val value = requireNotNull(clip["transitionInMs"] as? Number).toDouble()
                    require(value.isFinite() && value in 0.0..2000.0 && value == value.toLong().toDouble())
                    value.toLong()
                }
            }, precise,
            clips.map { clip -> (clip["transitionKind"] as? String) ?: "dissolve" },
            clips.map { clip -> (clip["transitionDir"] as? String) ?: "left" },
            clips.map { clip -> (clip["transitionIntensity"] as? Number)?.toFloat() ?: 1f },
            clips.map { clip -> (clip["transitionEasing"] as? String) ?: "auto" },
            clips.map { clip -> (clip["transitionColor"] as? Number)?.toInt() ?: DEFAULT_COLOR },
            clips.map { clip ->
                if (!clip.containsKey("gapBeforeMs")) 0L else {
                    val gap = requireNotNull(clip["gapBeforeMs"] as? Number).toDouble()
                    require(gap.isFinite() && gap in 0.0..86400000.0 && gap == gap.toLong().toDouble())
                    gap.toLong()
                }
            }
        )
        }
    }
}
