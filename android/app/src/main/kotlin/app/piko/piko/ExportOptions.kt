package app.piko.piko

import kotlin.math.roundToInt

data class ExportOptions(
    val resolution: Int = 1080,
    val quality: String = "balanced",
    val maxFrameRate: Int? = null,
    val codec: String = "h264",
    /** Explicit video bitrate in Mbps; null lets the quality preset decide. */
    val bitrateMbps: Double? = null,
    /** Export only the sound mix as an M4A file. */
    val audioOnly: Boolean = false,
    /** "m4a" (AAC) or "wav" (16-bit PCM); only used with [audioOnly]. */
    val audioFormat: String = "m4a",
    /** Optional part of the finished project to keep, in project milliseconds. */
    val rangeStartMs: Long? = null,
    val rangeEndMs: Long? = null,
    /** One group of sounds on its own ("clips", "layers", "music" or "voice"); only with [audioOnly]. */
    val stem: String? = null,
) {
    init {
        require(resolution in RESOLUTIONS) { "Unsupported export resolution." }
        require(quality in listOf("smaller","balanced","higher"))
        require(maxFrameRate == null || maxFrameRate in listOf(24,30,60))
        require(codec in listOf("h264","h265")) { "Unsupported video codec." }
        require(audioFormat in listOf("m4a", "wav")) { "Unsupported audio format." }
        require((rangeStartMs == null) == (rangeEndMs == null)) { "A range needs a start and an end." }
        require(rangeStartMs == null || (rangeStartMs >= 0 && rangeEndMs!! - rangeStartMs >= MIN_RANGE_MS)) { "The export range must be at least half a second." }
        require(bitrateMbps == null || (bitrateMbps.isFinite() && bitrateMbps in 1.0..120.0)) { "Bitrate must be 1 to 120 Mbps." }
        require(stem == null || (audioOnly && stem in STEMS)) { "Invalid stem." }
    }

    /** True when the sound group [group] belongs in this export (all of them, unless it is a stem). */
    fun hears(group: String): Boolean = stem == null || stem == group
    val mime: String get() = if (codec == "h265") "video/hevc" else "video/avc"
    fun width(baseWidth: Int): Int = baseWidth*resolution/1080
    fun height(baseHeight: Int): Int = baseHeight*resolution/1080
    fun bitrate(width: Int, height: Int): Int {
        bitrateMbps?.let { return (it*1_000_000).roundToInt() }
        // HEVC reaches the same look at roughly two thirds of the H.264 rate.
        val factor = if (codec == "h265") .65 else 1.0
        return (width.toDouble()*height*(maxFrameRate ?: 30)*when(quality) {
            "smaller" -> .08; "higher" -> .22; else -> .14
        }*factor).roundToInt().coerceIn(500_000,if (resolution > 1080) 80_000_000 else 28_000_000)
    }
    companion object {
        val RESOLUTIONS = listOf(720,1080,1440,2160)
        val STEMS = listOf("clips", "layers", "music", "voice")
        const val MIN_RANGE_MS = 500L
        fun fromMap(value: Any?): ExportOptions {
            if (value == null) return ExportOptions()
            require(value is Map<*, *>)
            require(value["quality"] == null || value["quality"] is String)
            require(value["codec"] == null || value["codec"] is String)
            fun integer(key: String): Int? {
                val raw = value[key] ?: return null
                require(raw is Number && raw.toDouble().isFinite() && raw.toDouble() == raw.toInt().toDouble())
                return raw.toInt()
            }
            val mbps = value["bitrateMbps"]?.let { require(it is Number) { "Invalid bitrate." }; it.toDouble() }
            require(value["audioOnly"] == null || value["audioOnly"] is Boolean) { "Invalid audio-only flag." }
            require(value["audioFormat"] == null || value["audioFormat"] is String) { "Invalid audio format." }
            require(value["stem"] == null || value["stem"] is String) { "Invalid stem." }
            fun long(key: String): Long? {
                val raw = value[key] ?: return null
                require(raw is Number && raw.toDouble().isFinite() && raw.toDouble() == raw.toLong().toDouble()) { "Invalid export range." }
                return raw.toLong()
            }
            return ExportOptions(integer("resolution") ?: 1080, value["quality"] as? String ?: "balanced", integer("maxFrameRate"),
                value["codec"] as? String ?: "h264", mbps, value["audioOnly"] as? Boolean ?: false,
                value["audioFormat"] as? String ?: "m4a", long("rangeStartMs"), long("rangeEndMs"), value["stem"] as? String)
        }
    }
}
