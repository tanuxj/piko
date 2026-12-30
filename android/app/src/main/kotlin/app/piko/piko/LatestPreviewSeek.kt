package app.piko.piko

/** The newest target wins during a short burst; old work cannot survive reset. */
class LatestPreviewSeek {
    var positionMs: Long? = null
        private set
    fun offer(targetMs: Long, currentMs: Long): Boolean {
        require(targetMs >= 0)
        if (positionMs == targetMs || (positionMs == null && targetMs == currentMs)) return false
        positionMs = targetMs
        return true
    }
    fun take(): Long? = positionMs.also { positionMs = null }
    fun clear() { positionMs = null }
}
