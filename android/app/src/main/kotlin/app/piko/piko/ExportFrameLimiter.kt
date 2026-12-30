package app.piko.piko

/** One output opportunity per global time bucket, independent of clip boundaries. */
class ExportFrameLimiter(private val frameRate: Int) {
    init { require(frameRate in 1..240) }
    private var lastBucket = -1L
    private fun bucket(timeUs: Long): Long = timeUs.coerceAtLeast(0)*frameRate/1_000_000
    fun shouldKeep(timeUs: Long): Boolean = bucket(timeUs) > lastBucket
    // Advance only after the downstream processor accepted the packet; retries
    // must retain the same frame and opportunity.
    fun accepted(timeUs: Long) { lastBucket = bucket(timeUs) }
}
