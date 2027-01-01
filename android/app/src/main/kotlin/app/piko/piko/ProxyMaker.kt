package app.piko.piko

import android.content.Context
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.os.Handler
import android.os.HandlerThread
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Makes a lighter copy of a big video for editing: the same length and timing, the picture scaled so
 * its short side is [SHORT_SIDE], and frequent key frames so scrubbing lands quickly. The preview
 * plays the copy; export always reads the original.
 */
object ProxyMaker {
    const val SHORT_SIDE = 720

    class CancelledException : Exception("Cancelled.")

    /** Output size for a displayed [width] x [height] picture, or null when it is already small enough. */
    fun proxySize(width: Int, height: Int, shortSide: Int = SHORT_SIDE): Pair<Int, Int>? {
        require(width > 0 && height > 0)
        val short = minOf(width, height)
        if (short <= shortSide) return null
        val scale = shortSide.toDouble() / short
        fun even(value: Double) = (Math.round(value / 2.0) * 2).toInt().coerceAtLeast(2)
        return even(width * scale) to even(height * scale)
    }

    /** Bitrate for a copy meant only for the screen while editing. */
    fun proxyBitrate(width: Int, height: Int): Int =
        (width.toLong() * height * 4).coerceIn(1_500_000L, 6_000_000L).toInt()

    fun make(context: Context, source: File, target: File, cancel: AtomicBoolean, progress: (Float) -> Unit) {
        require(source.isFile) { "The source video is missing. Reimport it before continuing." }
        val (width, height) = displayedSize(source)
        val (outWidth, outHeight) = proxySize(width, height)
            ?: throw IllegalArgumentException("This video is already small enough to edit smoothly.")
        target.parentFile?.mkdirs()
        val partial = File(target.parentFile, target.nameWithoutExtension + ".part.mp4")
        partial.delete()
        val item = EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(source)))
            .setEffects(Effects(emptyList(), listOf(
                Presentation.createForWidthAndHeight(outWidth, outHeight, Presentation.LAYOUT_SCALE_TO_FIT))))
            .build()
        val thread = HandlerThread("PikoProxy").apply { start() }
        val looper = Handler(thread.looper)
        val done = CountDownLatch(1)
        var failure: Exception? = null
        try {
            val transformer = Transformer.Builder(context)
                .setLooper(thread.looper)
                .setVideoMimeType(MimeTypes.VIDEO_H264)
                .setEncoderFactory(DefaultEncoderFactory.Builder(context)
                    .setRequestedVideoEncoderSettings(VideoEncoderSettings.Builder()
                        .setBitrate(proxyBitrate(outWidth, outHeight))
                        .setiFrameIntervalSeconds(.5f).build())
                    .build())
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(composition: Composition, exportResult: ExportResult) { done.countDown() }
                    override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                        failure = exportException
                        done.countDown()
                    }
                }).build()
            looper.post {
                try { transformer.start(item, partial.path) } catch (error: Exception) { failure = error; done.countDown() }
            }
            val holder = ProgressHolder()
            val deadline = System.nanoTime() + TimeUnit.MINUTES.toNanos(30)
            while (!done.await(250, TimeUnit.MILLISECONDS)) {
                if (cancel.get()) {
                    looper.post { transformer.cancel() }
                    throw CancelledException()
                }
                check(System.nanoTime() < deadline) { "Making the preview copy took too long." }
                looper.post {
                    if (transformer.getProgress(holder) == Transformer.PROGRESS_STATE_AVAILABLE) {
                        progress(holder.progress / 100f)
                    }
                }
            }
            failure?.let { throw IllegalStateException(it.message ?: "The preview copy could not be made.", it) }
            check(partial.length() > 0) { "The preview copy could not be made." }
            target.delete()
            check(partial.renameTo(target)) { "The preview copy could not be saved." }
            progress(1f)
        } catch (error: Exception) {
            partial.delete()
            throw error
        } finally {
            thread.quitSafely()
        }
    }

    private fun displayedSize(file: File): Pair<Int, Int> {
        val probe = MediaExtractor()
        try {
            probe.setDataSource(file.path)
            val format = (0 until probe.trackCount).map { probe.getTrackFormat(it) }
                .firstOrNull { it.getString(MediaFormat.KEY_MIME)?.startsWith("video/") == true }
                ?: throw IllegalArgumentException("This file has no picture.")
            val w = format.getInteger(MediaFormat.KEY_WIDTH)
            val h = format.getInteger(MediaFormat.KEY_HEIGHT)
            val rotation = if (format.containsKey(MediaFormat.KEY_ROTATION)) format.getInteger(MediaFormat.KEY_ROTATION) else 0
            require(w > 0 && h > 0) { "This file has no picture." }
            return if (rotation % 180 == 0) w to h else h to w
        } finally { probe.release() }
    }
}
