package app.piko.piko

data class TitleWindow(val startUs: Long, val endUs: Long)

/** Half-open windows let a split title continue without double painting. */
class TitleTiming(private val windows: List<TitleWindow>) {
    init {
        windows.forEachIndexed { index, window ->
            require(window.startUs >= 0 && window.endUs > window.startUs)
            if (index > 0) require(windows[index - 1].endUs <= window.startUs)
        }
    }
    fun activeAt(timeUs: Long): Int {
        var low = 0
        var high = windows.lastIndex
        while (low <= high) {
            val mid = (low + high) ushr 1
            val window = windows[mid]
            when {
                timeUs < window.startUs -> high = mid - 1
                timeUs >= window.endUs -> low = mid + 1
                else -> return mid
            }
        }
        return -1
    }
    companion object {
        fun intersect(clipStartMs: Long, sourceInMs: Long, sourceOutMs: Long,
            titleInMs: Long, titleOutMs: Long, speed: ClipTime = ClipSpeed.NORMAL,
            clipStartUs: Long = clipStartMs * 1000): TitleWindow? {
            val start = maxOf(sourceInMs, titleInMs)
            val end = minOf(sourceOutMs, titleOutMs)
            return if (end <= start) null else TitleWindow(
                clipStartUs + speed.timelineUs((start - sourceInMs) * 1000),
                clipStartUs + speed.timelineUs((end - sourceInMs) * 1000))
        }
    }
}
