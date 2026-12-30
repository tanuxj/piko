package app.piko.piko

data class PreviewCanvas(val width: Int, val height: Int, val scale: Float) {
    companion object {
        fun forOutput(width: Int, height: Int, preview: Boolean, quality: String = "clear", resolution: Int = 1080): PreviewCanvas {
            require(Pair(width, height) in setOf(Pair(1920,1080), Pair(1080,1920), Pair(1080,1080), Pair(1080,1350)))
            require(quality in listOf("fast","clear"))
            require(resolution in ExportOptions.RESOLUTIONS)
            val scale = if (preview) { if (quality == "fast") .25f else .5f } else resolution/1080f
            return PreviewCanvas((width*scale).toInt(), (height*scale).toInt(), scale)
        }
    }
}
