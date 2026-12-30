package app.piko.piko

import androidx.media3.common.C
import androidx.media3.common.audio.SpeedProvider

/**
 * How a clip's source time maps onto the timeline. A fixed [ClipSpeed] and a smooth [SpeedCurveTime]
 * both implement it, so effects, titles and the timeline do not care which one a clip uses.
 */
interface ClipTime {
    val isIdentity: Boolean

    /** Timeline microseconds at which the footage [sourceOffsetUs] after the in-point plays. */
    fun timelineUs(sourceOffsetUs: Long): Long

    /** Source microseconds (after the in-point) playing [localTimelineUs] into the clip. */
    fun sourceUs(localTimelineUs: Double): Double

    companion object {
        /** The clip's time map: its speed curve if it has one, otherwise its fixed speed. */
        fun fromClip(clip: Map<String, Any?>): ClipTime {
            val curve = clip["speedCurve"] ?: return ClipSpeed.fromClip(clip)
            require(ClipSpeed.fromClip(clip) == ClipSpeed.NORMAL) { "A speed curve replaces the fixed clip speed." }
            fun time(key: String): Long {
                val value = clip[key]
                require(value is Number && value.toDouble().isFinite() && value.toDouble() == value.toLong().toDouble())
                return value.toLong()
            }
            val start = time("sourceInMs")
            val end = time("sourceOutMs")
            require(start >= 0 && end > start)
            return SpeedCurveTime(SpeedCurve.fromMap(curve), start, end)
        }
    }
}

/**
 * A speed that varies smoothly with source time. The Dart twin is lib/domain/speed_curve.dart; the two
 * use the same arithmetic on the same fixed grid so they give identical numbers.
 */
class SpeedCurve(val ms: LongArray, val speed: DoubleArray, val smooth: Boolean) {
    init {
        require(ms.isNotEmpty() && ms.size <= MAX_POINTS && ms.size == speed.size) { "Invalid speed curve point count." }
        for (i in ms.indices) {
            require(ms[i] >= 0 && speed[i].isFinite() && speed[i] >= MIN_SPEED - 1e-9 && speed[i] <= MAX_SPEED + 1e-9 &&
                (i == 0 || ms[i] - ms[i - 1] >= MIN_GAP_MS)) { "Invalid speed curve point." }
        }
    }

    /** The curve's value at source time [x] milliseconds; the first/last point's speed holds outside the points. */
    fun at(x: Double): Double {
        if (x <= ms.first()) return speed.first()
        if (x >= ms.last()) return speed.last()
        var i = 0
        while (i < ms.size - 2 && x >= ms[i + 1]) i++
        var t = (x - ms[i]) / (ms[i + 1] - ms[i])
        if (smooth) t = t * t * (3 - 2 * t)
        return speed[i] + (speed[i + 1] - speed[i]) * t
    }

    /** The constant speed of grid step [step] (source ms step*STEP_MS..). */
    fun stepSpeed(step: Long): Double = at(step * STEP_MS + STEP_MS / 2.0)

    companion object {
        const val STEP_MS = 20L
        const val MIN_SPEED = 0.1
        const val MAX_SPEED = 8.0
        const val MAX_POINTS = 24
        const val MIN_GAP_MS = 40L

        fun fromMap(value: Any?): SpeedCurve {
            require(value is Map<*, *>) { "Invalid speed curve." }
            val raw = value["points"]
            require(raw is List<*>) { "Invalid speed curve." }
            val ms = LongArray(raw.size)
            val speed = DoubleArray(raw.size)
            raw.forEachIndexed { i, entry ->
                require(entry is Map<*, *>) { "Invalid speed curve point." }
                val t = entry["ms"]
                val s = entry["speed"]
                require(t is Number && t.toDouble() == t.toLong().toDouble() && s is Number) { "Invalid speed curve point." }
                ms[i] = t.toLong()
                speed[i] = s.toDouble()
            }
            return SpeedCurve(ms, speed, value["smooth"] != false)
        }
    }
}

/** A [SpeedCurve] applied to one clip's source range. */
class SpeedCurveTime(curve: SpeedCurve, val inMs: Long, val outMs: Long) : ClipTime {
    private val startOffsetUs: LongArray
    private val speeds: DoubleArray
    private val cumUs: DoubleArray

    init {
        require(outMs > inMs)
        val bounds = ArrayList<Long>()
        bounds.add(inMs)
        var g = (inMs / SpeedCurve.STEP_MS + 1) * SpeedCurve.STEP_MS
        while (g < outMs) { bounds.add(g); g += SpeedCurve.STEP_MS }
        bounds.add(outMs)
        val pieces = bounds.size - 1
        startOffsetUs = LongArray(pieces)
        speeds = DoubleArray(pieces)
        cumUs = DoubleArray(pieces + 1)
        for (k in 0 until pieces) {
            startOffsetUs[k] = (bounds[k] - inMs) * 1000
            speeds[k] = curve.stepSpeed(bounds[k] / SpeedCurve.STEP_MS)
            cumUs[k + 1] = cumUs[k] + (bounds[k + 1] - bounds[k]) * 1000.0 / speeds[k]
        }
    }

    override val isIdentity: Boolean get() = false
    private val totalSourceUs: Long get() = (outMs - inMs) * 1000
    val durationUs: Long get() = Math.floor(cumUs.last()).toLong()

    override fun timelineUs(sourceOffsetUs: Long): Long {
        if (sourceOffsetUs <= 0) return 0
        if (sourceOffsetUs >= totalSourceUs) return durationUs
        val k = pieceAtOffset(sourceOffsetUs)
        return Math.floor(cumUs[k] + (sourceOffsetUs - startOffsetUs[k]).toDouble() / speeds[k]).toLong()
    }

    override fun sourceUs(localTimelineUs: Double): Double {
        if (localTimelineUs <= 0) return 0.0
        if (localTimelineUs >= cumUs.last()) return totalSourceUs.toDouble()
        var low = 0
        var high = speeds.size - 1
        while (low < high) {
            val mid = (low + high + 1) / 2
            if (cumUs[mid] <= localTimelineUs) low = mid else high = mid - 1
        }
        return startOffsetUs[low] + (localTimelineUs - cumUs[low]) * speeds[low]
    }

    private fun pieceAtOffset(offsetUs: Long): Int {
        var low = 0
        var high = startOffsetUs.size - 1
        while (low < high) {
            val mid = (low + high + 1) / 2
            if (startOffsetUs[mid] <= offsetUs) low = mid else high = mid - 1
        }
        return low
    }

    /**
     * The same curve as constant steps for Media3. Its time is the clipped item's own time, which is the
     * source offset from the in-point, so it indexes straight into the pieces. Neighbouring pieces with the
     * same speed are merged into one step.
     */
    fun provider(): SpeedProvider = object : SpeedProvider {
        override fun getSpeed(timeUs: Long): Float = speeds[pieceAtOffset(timeUs.coerceIn(0, totalSourceUs - 1))].toFloat()
        override fun getNextSpeedChangeTimeUs(timeUs: Long): Long {
            var k = pieceAtOffset(timeUs.coerceIn(0, totalSourceUs - 1))
            val here = speeds[k].toFloat()
            k++
            while (k < speeds.size && speeds[k].toFloat() == here) k++
            return if (k >= speeds.size) C.TIME_UNSET else startOffsetUs[k]
        }
    }
}
