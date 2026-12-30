package app.piko.piko

import android.content.Context
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.net.Uri
import android.os.Handler
import android.os.HandlerThread
import androidx.media3.common.Effect
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.effect.Presentation
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Composition
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Renders a reversed copy of the part of a clip that is used (picture and sound).
 *
 * Video cannot be played backwards from a normal file because frames depend on the frames before them.
 * So the used part is first re-encoded with every frame a key frame; such a file can then be reversed
 * simply by writing its frames out in the opposite order, with no further decoding.
 */
object ClipReverser {
    /** Longest part that is reversed in one go (an all-key-frame copy and the sound are held on disk / in memory). */
    const val MAX_MS = 60_000L
    private const val MAX_EDGE = 1920

    fun reverse(
        context: Context, source: File, target: File, startMs: Long, endMs: Long, hasVideo: Boolean,
    ) {
        require(source.isFile) { "The source file is missing. Reimport it before continuing." }
        require(endMs > startMs) { "Nothing to reverse." }
        require(endMs - startMs <= MAX_MS) { "Reverse works on up to ${MAX_MS / 1000} seconds at a time. Split the clip first." }
        target.parentFile?.mkdirs()
        if (target.exists()) target.delete()
        val hasSound = hasAudioTrack(source)
        val soundFile = File(target.path + ".sound.m4a")
        val pictureFile = File(target.path + ".picture.mp4")
        try {
            if (hasSound) {
                try {
                    AudioReverser.render(source, startMs * 1000, endMs * 1000, soundFile)
                } catch (error: Exception) {
                    // A clip whose sound cannot be decoded is still reversed, just without sound; a sound-only file has nothing else to give.
                    soundFile.delete()
                    if (!hasVideo) throw error
                }
            }
            if (!hasVideo) {
                check(soundFile.isFile) { "This clip has no sound to reverse." }
                check(soundFile.renameTo(target)) { "The reversed sound could not be saved." }
                return
            }
            intraCopy(context, source, pictureFile, startMs, endMs)
            writeReversed(pictureFile, soundFile.takeIf { it.isFile }, target)
        } catch (error: Exception) {
            target.delete()
            throw error
        } finally {
            soundFile.delete()
            pictureFile.delete()
        }
    }

    private fun hasAudioTrack(file: File): Boolean {
        val extractor = MediaExtractor()
        return try {
            extractor.setDataSource(file.path)
            (0 until extractor.trackCount).any { extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true }
        } catch (_: Exception) { false } finally { extractor.release() }
    }

    /** Bitrate that keeps an all-key-frame copy visually clean, bounded for big pictures. */
    fun intraBitrate(width: Int, height: Int, fps: Int): Int =
        (width.toLong() * height * fps.coerceIn(10, 60) * 3 / 10).coerceIn(6_000_000L, 40_000_000L).toInt()

    /** Output size: the source's displayed size, scaled down so neither edge passes [MAX_EDGE], both even. */
    fun fitSize(width: Int, height: Int): Pair<Int, Int> {
        val scale = minOf(1.0, MAX_EDGE.toDouble() / maxOf(width, height))
        fun even(value: Double) = (Math.round(value / 2.0) * 2).toInt().coerceAtLeast(2)
        return even(width * scale) to even(height * scale)
    }

    private fun intraCopy(context: Context, source: File, out: File, startMs: Long, endMs: Long) {
        var width = 0
        var height = 0
        var fps = 30
        val probe = MediaExtractor()
        try {
            probe.setDataSource(source.path)
            val format = (0 until probe.trackCount).map { probe.getTrackFormat(it) }
                .firstOrNull { it.getString(MediaFormat.KEY_MIME)?.startsWith("video/") == true }
                ?: throw IllegalArgumentException("This clip has no picture to reverse.")
            val w = format.getInteger(MediaFormat.KEY_WIDTH)
            val h = format.getInteger(MediaFormat.KEY_HEIGHT)
            val rotation = if (format.containsKey(MediaFormat.KEY_ROTATION)) format.getInteger(MediaFormat.KEY_ROTATION) else 0
            require(w > 0 && h > 0) { "This clip has no picture to reverse." }
            width = if (rotation % 180 == 0) w else h
            height = if (rotation % 180 == 0) h else w
            if (format.containsKey(MediaFormat.KEY_FRAME_RATE)) fps = runCatching { format.getInteger(MediaFormat.KEY_FRAME_RATE) }.getOrDefault(30)
        } finally { probe.release() }

        val (outWidth, outHeight) = fitSize(width, height)
        val effects = ArrayList<Effect>()
        if (outWidth != width || outHeight != height) {
            effects += Presentation.createForWidthAndHeight(outWidth, outHeight, Presentation.LAYOUT_SCALE_TO_FIT)
        }
        val clip = MediaItem.ClippingConfiguration.Builder().setStartPositionMs(startMs).setEndPositionMs(endMs).build()
        val item = EditedMediaItem.Builder(MediaItem.Builder().setUri(Uri.fromFile(source)).setClippingConfiguration(clip).build())
            .setRemoveAudio(true)
            .setEffects(Effects(emptyList(), effects))
            .build()

        val thread = HandlerThread("PikoReverse").apply { start() }
        val done = CountDownLatch(1)
        var failure: Exception? = null
        try {
            // Non-default encoder settings make Transformer re-encode even when no effect changes the picture.
            val transformer = Transformer.Builder(context)
                .setLooper(thread.looper)
                .setVideoMimeType(MimeTypes.VIDEO_H264)
                .setEncoderFactory(DefaultEncoderFactory.Builder(context)
                    .setRequestedVideoEncoderSettings(VideoEncoderSettings.Builder()
                        .setBitrate(intraBitrate(outWidth, outHeight, fps))
                        .setiFrameIntervalSeconds(0f).build())
                    .build())
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(composition: Composition, exportResult: ExportResult) { done.countDown() }
                    override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                        failure = exportException
                        done.countDown()
                    }
                }).build()
            Handler(thread.looper).post {
                try { transformer.start(item, out.path) } catch (error: Exception) { failure = error; done.countDown() }
            }
            check(done.await(10, TimeUnit.MINUTES)) { "Preparing the reversed picture took too long." }
            failure?.let { throw IllegalStateException(it.message ?: "The picture could not be prepared for reversing.", it) }
            check(out.length() > 0) { "The picture could not be prepared for reversing." }
        } finally {
            thread.quitSafely()
        }
    }

    /**
     * Copies every frame of [picture] (all key frames) into [target] in reverse order, with times mirrored,
     * and adds the already reversed [sound] unchanged.
     */
    fun writeReversed(picture: File, sound: File?, target: File) {
        val video = MediaExtractor()
        val audio = if (sound != null) MediaExtractor() else null
        var muxer: MediaMuxer? = null
        var started = false
        try {
            video.setDataSource(picture.path)
            val videoTrack = (0 until video.trackCount).firstOrNull {
                video.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("video/") == true
            } ?: throw IllegalStateException("The prepared picture has no video.")
            video.selectTrack(videoTrack)
            val videoFormat = video.getTrackFormat(videoTrack)

            // First pass: the time of every frame. Reversal needs each one to be a key frame.
            val times = ArrayList<Long>()
            while (true) {
                val time = video.sampleTime
                if (time < 0) break
                check(video.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC != 0) {
                    "This device's video encoder could not make a copy that can be reversed."
                }
                check(times.isEmpty() || time > times.last()) { "The prepared picture has frames out of order." }
                times += time
                video.advance()
            }
            check(times.isNotEmpty()) { "The prepared picture is empty." }
            val last = times.last()

            muxer = MediaMuxer(target.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            if (videoFormat.containsKey(MediaFormat.KEY_ROTATION)) muxer.setOrientationHint(videoFormat.getInteger(MediaFormat.KEY_ROTATION))
            val videoOut = muxer.addTrack(videoFormat)
            var audioTrack = -1
            var audioOut = -1
            if (audio != null && sound != null) {
                audio.setDataSource(sound.path)
                audioTrack = (0 until audio.trackCount).first { audio.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true }
                audio.selectTrack(audioTrack)
                audioOut = muxer.addTrack(audio.getTrackFormat(audioTrack))
            }
            muxer.start()
            started = true

            val capacity = maxOf(4 * 1024 * 1024, if (videoFormat.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) videoFormat.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE) else 0)
            val buffer = ByteBuffer.allocate(capacity)
            val info = MediaCodec.BufferInfo()
            for (i in times.indices.reversed()) {
                video.seekTo(times[i], MediaExtractor.SEEK_TO_CLOSEST_SYNC)
                check(video.sampleTime == times[i]) { "A frame could not be found while reversing." }
                buffer.clear()
                val size = video.readSampleData(buffer, 0)
                check(size > 0) { "A frame could not be read while reversing." }
                info.set(0, size, last - times[i], MediaCodec.BUFFER_FLAG_KEY_FRAME)
                muxer.writeSampleData(videoOut, buffer, info)
            }

            if (audio != null) {
                val soundBuffer = ByteBuffer.allocate(256 * 1024)
                while (true) {
                    soundBuffer.clear()
                    val size = audio.readSampleData(soundBuffer, 0)
                    if (size < 0) break
                    info.set(0, size, audio.sampleTime.coerceAtLeast(0), audio.sampleFlags and MediaCodec.BUFFER_FLAG_KEY_FRAME)
                    muxer.writeSampleData(audioOut, soundBuffer, info)
                    audio.advance()
                }
            }
        } finally {
            runCatching { if (started) muxer?.stop() }
            runCatching { muxer?.release() }
            video.release()
            audio?.release()
        }
    }
}
