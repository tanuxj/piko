package app.piko.piko

import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import java.io.File

/** Extract raw source pixels; the normal composition applies the saved look once. */
object FreezeFrameExtractor {
    fun extract(source: File, target: File, sourceMs: Long): Map<String, Int> {
        require(source.isFile && sourceMs >= 0)
        require(source.canonicalPath != target.canonicalPath)
        require(target.extension.lowercase() == "png" && target.parentFile?.isDirectory == true)
        check(target.createNewFile()) { "The target frame already exists." }
        var retriever: MediaMetadataRetriever? = null
        var frame: Bitmap? = null
        try {
            val decoder = MediaMetadataRetriever()
            retriever = decoder
            decoder.setDataSource(source.path)
            val duration = decoder.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0
            require(sourceMs < duration) { "Choose a moment inside the source video." }
            val width = decoder.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
            val height = decoder.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
            require(width > 0 && height > 0)
            // The largest export is 1080p. Bound decoder bitmap memory even for 8K inputs.
            val edge = maxOf(width, height).coerceAtMost(1920)
            val bitmap = checkNotNull(decoder.getScaledFrameAtTime(sourceMs * 1000,
                MediaMetadataRetriever.OPTION_CLOSEST, edge, edge)) { "The source frame could not be decoded." }
            frame = bitmap
            target.outputStream().use { stream -> check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, stream)) }
            check(target.length() > 0)
            return mapOf("width" to bitmap.width, "height" to bitmap.height)
        } catch (error: Exception) {
            target.delete()
            throw error
        } finally {
            frame?.recycle()
            runCatching { retriever?.release() }
        }
    }
}
