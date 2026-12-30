package app.piko.piko

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import java.io.File
import java.nio.ByteBuffer

/**
 * Copies the first audio track of a media file into an MP4/M4A container without decoding it,
 * so extraction is instant and lossless.
 */
object AudioExtractor {
    /** Codecs an MP4 container can carry on the Android versions Piko supports. */
    private val SUPPORTED = setOf("audio/mp4a-latm", "audio/3gpp", "audio/amr-wb")

    fun extract(source: File, target: File) {
        require(source.isFile) { "The source video is missing. Reimport it before continuing." }
        target.parentFile?.mkdirs()
        if (target.exists()) target.delete()
        val extractor = MediaExtractor()
        var muxer: MediaMuxer? = null
        var started = false
        try {
            extractor.setDataSource(source.path)
            val track = (0 until extractor.trackCount).firstOrNull {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
            } ?: throw IllegalArgumentException("This clip has no sound to extract.")
            val format = extractor.getTrackFormat(track)
            val mime = format.getString(MediaFormat.KEY_MIME).orEmpty()
            require(mime in SUPPORTED) { "This clip's sound format ($mime) cannot be copied without conversion." }
            extractor.selectTrack(track)
            muxer = MediaMuxer(target.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            val out = muxer.addTrack(format)
            muxer.start()
            started = true
            var capacity = if (format.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) format.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE) else 0
            if (capacity < 64 * 1024) capacity = 256 * 1024
            var buffer = ByteBuffer.allocate(capacity)
            val info = MediaCodec.BufferInfo()
            var written = 0
            while (true) {
                buffer.clear()
                val size = extractor.readSampleData(buffer, 0)
                if (size < 0) break
                if (size > buffer.capacity()) { buffer = ByteBuffer.allocate(size); continue }
                info.set(0, size, extractor.sampleTime.coerceAtLeast(0), extractor.sampleFlags and MediaCodec.BUFFER_FLAG_SYNC_FRAME)
                muxer.writeSampleData(out, buffer, info)
                written++
                extractor.advance()
            }
            require(written > 0) { "This clip has no sound to extract." }
        } finally {
            try { if (started) muxer?.stop() } catch (_: Exception) { }
            try { muxer?.release() } catch (_: Exception) { }
            extractor.release()
        }
    }
}
