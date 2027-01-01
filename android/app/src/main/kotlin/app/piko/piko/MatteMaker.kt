package app.piko.piko

import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import android.opengl.GLES20
import android.os.Handler
import android.os.HandlerThread
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.GlProgram
import androidx.media3.common.util.GlUtil
import androidx.media3.common.util.Size
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.BaseGlShaderProgram
import androidx.media3.effect.GlEffect
import androidx.media3.effect.GlShaderProgram
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.segmentation.Segmentation
import com.google.mlkit.vision.segmentation.Segmenter
import com.google.mlkit.vision.segmentation.selfie.SelfieSegmenterOptions
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Makes the person matte for part of a video ("Remove background"), on this phone: the clip plays
 * through Transformer once, each frame is drawn small, and ML Kit's selfie segmenter finds the
 * people in it, about [STEP_MS] apart. The picture Transformer writes is a throwaway.
 */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
object MatteMaker {
    const val MAX_MS = 180_000L
    const val STEP_MS = 66L

    class CancelledException : Exception("Cancelled.")

    /** Source ms of a mask, from its frame time [ptsUs]: Transformer counts from the clip start, but be safe if it does not. */
    fun sourceMs(ptsUs: Long, firstPtsUs: Long, startMs: Long): Long =
        if (startMs > 0 && firstPtsUs / 1000 >= startMs - 250) ptsUs / 1000 else startMs + ptsUs / 1000

    /** Confidences (0..1, row 0 = top) to bytes. */
    fun toBytes(confidence: FloatArray): ByteArray =
        ByteArray(confidence.size) { i -> (confidence[i].coerceIn(0f, 1f) * 255f + .5f).toInt().toByte() }

    fun make(context: Context, source: File, target: File, startMs: Long, endMs: Long, cancel: AtomicBoolean, progress: (Float) -> Unit) {
        require(source.isFile) { "The source video is missing. Reimport it before continuing." }
        require(startMs >= 0 && endMs > startMs) { "Choose a part of the clip." }
        require(endMs - startMs <= MAX_MS) { "Remove background works on up to ${MAX_MS / 1000} seconds at a time. Split the clip first." }
        target.parentFile?.mkdirs()
        val scratch = File(target.parentFile, target.nameWithoutExtension + ".scratch.mp4")
        val segmenter = Segmentation.getClient(SelfieSegmenterOptions.Builder()
            .setDetectorMode(SelfieSegmenterOptions.STREAM_MODE).build())
        val times = ArrayList<Long>()
        val packed = ArrayList<ByteArray>()
        var size = 0 to 0
        var firstPts = Long.MIN_VALUE
        var failure: Throwable? = null
        val capture = FrameCapture({ w, h -> Matte.sizeFor(w, h) }, STEP_MS) { w, h, pts, rgba ->
            if (cancel.get() || failure != null) return@FrameCapture
            try {
                if (firstPts == Long.MIN_VALUE) {
                    firstPts = pts
                    android.util.Log.i("PikoFrames", "matte: first frame at ${pts}us for a clip from ${startMs}ms")
                }
                size = w to h
                val mask = segment(segmenter, w, h, rgba)
                val ms = sourceMs(pts, firstPts, startMs)
                if (times.isEmpty() || ms > times.last()) {
                    times.add(ms)
                    packed.add(Matte.pack(mask))
                }
            } catch (error: Throwable) { failure = error }
        }
        val clip = MediaItem.ClippingConfiguration.Builder().setStartPositionMs(startMs).setEndPositionMs(endMs).build()
        val item = EditedMediaItem.Builder(MediaItem.Builder().setUri(Uri.fromFile(source)).setClippingConfiguration(clip).build())
            .setRemoveAudio(true)
            .setEffects(Effects(emptyList(), listOf(capture)))
            .build()
        try {
            FrameRun.run(context, item, scratch, { cancel.get() }, "Removing the background took too long.") { progress(it * .98f) }
            failure?.let { throw IllegalStateException(it.message ?: "The background could not be removed.", it) }
            check(times.isNotEmpty()) { "No frames were found in this clip." }
            val partial = File(target.parentFile, target.nameWithoutExtension + ".part")
            Matte(size.first, size.second, times.toLongArray(), packed).write(partial)
            target.delete()
            check(partial.renameTo(target)) { "The background removal could not be saved." }
            progress(1f)
        } finally {
            segmenter.close()
        }
    }

    /** Runs the segmenter on a top-row-first RGBA picture; returns one byte a pixel, 255 = person. */
    private fun segment(segmenter: Segmenter, w: Int, h: Int, rgba: ByteBuffer): ByteArray {
        val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        try {
            rgba.rewind()
            bitmap.copyPixelsFromBuffer(rgba)
            val mask = Tasks.await(segmenter.process(InputImage.fromBitmap(bitmap, 0)), 20, TimeUnit.SECONDS)
            check(mask.width == w && mask.height == h) { "The segmenter returned a mask of the wrong size." }
            val buffer = mask.buffer.order(ByteOrder.nativeOrder())
            buffer.rewind()
            val confidence = FloatArray(w * h)
            buffer.asFloatBuffer().get(confidence)
            return toBytes(confidence)
        } finally { bitmap.recycle() }
    }
}

/**
 * Plays one edited item through Transformer to a throwaway file, so GL effects (such as [FrameCapture]) see
 * every frame. Blocks until done; throws [MatteMaker.CancelledException] when [cancel] is set.
 */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
object FrameRun {
    fun run(context: Context, item: EditedMediaItem, scratch: File, stop: () -> Boolean, tooLong: String, progress: (Float) -> Unit) {
        val composition = Composition.Builder(EditedMediaItemSequence.withAudioAndVideoFrom(listOf(item)))
            .setHdrMode(Composition.HDR_MODE_TONE_MAP_HDR_TO_SDR_USING_OPEN_GL)
            .build()
        val thread = HandlerThread("PikoFrames").apply { start() }
        val looper = Handler(thread.looper)
        val done = CountDownLatch(1)
        var failure: Throwable? = null
        try {
            val transformer = Transformer.Builder(context)
                .setLooper(thread.looper)
                .setVideoMimeType(MimeTypes.VIDEO_H264)
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(composition: Composition, exportResult: ExportResult) { done.countDown() }
                    override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                        failure = exportException
                        done.countDown()
                    }
                }).build()
            looper.post {
                try { transformer.start(composition, scratch.path) } catch (error: Exception) { failure = error; done.countDown() }
            }
            val holder = ProgressHolder()
            val deadline = System.nanoTime() + TimeUnit.MINUTES.toNanos(30)
            while (!done.await(250, TimeUnit.MILLISECONDS)) {
                if (stop()) {
                    looper.post { transformer.cancel() }
                    throw MatteMaker.CancelledException()
                }
                check(System.nanoTime() < deadline) { tooLong }
                looper.post {
                    if (transformer.getProgress(holder) == Transformer.PROGRESS_STATE_AVAILABLE) progress(holder.progress / 100f)
                }
            }
            if (stop()) throw MatteMaker.CancelledException()
            failure?.let { throw it }
        } finally {
            scratch.delete()
            thread.quitSafely()
        }
    }
}

/**
 * Draws each frame at the size [sizeFor] picks (from the input size) and hands its pixels (top row first) to
 * [onFrame], at least [stepMs] apart.
 */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
class FrameCapture(
    private val sizeFor: (Int, Int) -> Pair<Int, Int>,
    private val stepMs: Long,
    private val onFrame: (Int, Int, Long, ByteBuffer) -> Unit,
) : GlEffect {
    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram = CaptureProgram(sizeFor, stepMs, onFrame, useHdr)
}

@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
private class CaptureProgram(
    private val sizeFor: (Int, Int) -> Pair<Int, Int>,
    private val stepMs: Long,
    private val onFrame: (Int, Int, Long, ByteBuffer) -> Unit,
    useHdr: Boolean,
) : BaseGlShaderProgram(useHdr, 1) {
    private val program = GlProgram(ShaderLib.VERTEX, COPY).also {
        it.setBufferAttribute("aFramePosition", GlUtil.getNormalizedCoordinateBounds(), GlUtil.HOMOGENEOUS_COORDINATE_VECTOR_SIZE)
    }
    private var width = 2
    private var height = 2
    private var lastUs = Long.MIN_VALUE
    private var rows: ByteBuffer = ByteBuffer.allocateDirect(4)
    private var upright: ByteBuffer = ByteBuffer.allocateDirect(4)

    override fun configure(inputWidth: Int, inputHeight: Int): Size {
        val (w, h) = sizeFor(inputWidth, inputHeight)
        width = w; height = h
        rows = ByteBuffer.allocateDirect(w * h * 4).order(ByteOrder.nativeOrder())
        upright = ByteBuffer.allocateDirect(w * h * 4).order(ByteOrder.nativeOrder())
        return Size(w, h)
    }

    override fun drawFrame(inputTexId: Int, presentationTimeUs: Long) {
        program.use()
        program.setSamplerTexIdUniform("uTexSampler", inputTexId, 0)
        program.bindAttributesAndUniforms()
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        GlUtil.checkGlError()
        if (lastUs != Long.MIN_VALUE && presentationTimeUs - lastUs < stepMs * 1000 - 5_000) return
        lastUs = presentationTimeUs
        rows.clear()
        GLES20.glPixelStorei(GLES20.GL_PACK_ALIGNMENT, 1)
        GLES20.glReadPixels(0, 0, width, height, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, rows)
        GlUtil.checkGlError()
        // GL rows run bottom to top; callers want the picture upright.
        val stride = width * 4
        val line = ByteArray(stride)
        upright.clear()
        for (y in height - 1 downTo 0) {
            rows.position(y * stride)
            rows.get(line)
            upright.put(line)
        }
        upright.flip()
        onFrame(width, height, presentationTimeUs, upright)
    }

    override fun release() {
        super.release()
        program.delete()
    }

    companion object {
        private const val COPY = """
precision mediump float;
varying vec2 vTexSamplingCoord;
uniform sampler2D uTexSampler;
void main() { gl_FragColor = vec4(texture2D(uTexSampler, vTexSamplingCoord).rgb, 1.0); }
"""
    }
}
