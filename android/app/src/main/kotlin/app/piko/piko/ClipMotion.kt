package app.piko.piko

data class MotionPose(val zoom: Float, val x: Float, val y: Float) {
    init {
        require(zoom.isFinite() && zoom in 0.5f..3f)
        require(listOf(x, y).all { it.isFinite() && it in -1f..1f })
    }
    companion object {
        fun fromMap(values: Map<*, *>): MotionPose = MotionPose(
            (values["zoom"] as Number).toFloat(), (values["x"] as Number).toFloat(),
            (values["y"] as Number).toFloat())
    }
}

data class ClipMotion(val sourceInMs: Long, val sourceOutMs: Long, val start: MotionPose, val end: MotionPose) {
    init { require(sourceInMs >= 0 && sourceOutMs > sourceInMs) }

    fun atCompositionTime(timeUs: Long, clipStartMs: Long, sourceInMs: Long,
        speed: ClipTime = ClipSpeed.NORMAL, clipStartUs: Long = clipStartMs * 1000): MotionPose {
        val sourceUs = speed.sourceUs(timeUs.toDouble() - clipStartUs) + sourceInMs * 1000.0
        val t = ((sourceUs - this.sourceInMs * 1000.0) / ((sourceOutMs-this.sourceInMs)*1000.0)).coerceIn(0.0, 1.0).toFloat()
        return MotionPose(start.zoom+(end.zoom-start.zoom)*t, start.x+(end.x-start.x)*t,
            start.y+(end.y-start.y)*t)
    }
    companion object {
        fun fromMap(value: Any?, sourceDurationMs: Long): ClipMotion? {
            if (value == null) return null
            require(value is Map<*, *>) { "Invalid motion settings." }
            fun time(key: String): Long {
                val number = value[key] as Number
                val result = number.toLong()
                require(number.toDouble().isFinite() && number.toDouble() == result.toDouble())
                return result
            }
            return ClipMotion(time("sourceInMs"), time("sourceOutMs"),
                MotionPose.fromMap(value["start"] as Map<*, *>), MotionPose.fromMap(value["end"] as Map<*, *>))
                .also { require(it.sourceOutMs <= sourceDurationMs) { "Animation exceeds source footage." } }
        }
    }
}
