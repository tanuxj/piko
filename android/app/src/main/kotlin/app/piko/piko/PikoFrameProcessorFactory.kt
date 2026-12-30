package app.piko.piko

import android.content.Context
import androidx.media3.common.VideoFrameProcessingException
import androidx.media3.common.util.ExperimentalApi
import androidx.media3.common.util.GlUtil
import androidx.media3.common.util.UnstableApi
import androidx.media3.common.video.FrameProcessor
import androidx.media3.common.video.FrameWriter
import androidx.media3.common.video.Frame
import androidx.media3.common.video.AsyncFrame
import androidx.media3.common.video.SyncFenceWrapper
import androidx.media3.common.video.HardwareBufferFrame
import androidx.media3.effect.DefaultGlFrameProcessor
import androidx.media3.effect.DefaultGlObjectsProvider
import androidx.media3.effect.ndk.HardwareBufferJni
import com.google.common.util.concurrent.MoreExecutors
import java.util.concurrent.Executor
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/** Each preview/export owns its GL thread, context, and processor, including async cleanup. */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class, ExperimentalApi::class])
class PikoFrameProcessorFactory(private val context: Context, private val encoderOutput: Boolean = false,
    private val onPreviewFrame: ((Long) -> Unit)? = null,
    private val maxFrameRate: Int? = null) : FrameProcessor.Factory {
    override fun create(output: FrameWriter, listenerExecutor: Executor, listener: FrameProcessor.Listener): FrameProcessor {
        val executor = MoreExecutors.listeningDecorator(Executors.newSingleThreadExecutor { task ->
            Thread(task, "PikoFrames")
        })
        val objects = DefaultGlObjectsProvider()
        // Setup and every processing/release operation use the same ordered executor.
        executor.execute {
            try {
                val display = GlUtil.getDefaultEglDisplay()
                val context = objects.createEglContext(display, 2, GlUtil.EGL_CONFIG_ATTRIBUTES_RGBA_8888)
                objects.createFocusedPlaceholderEglSurface(context, display)
            } catch (error: Exception) {
                listenerExecutor.execute { listener.onError(VideoFrameProcessingException.from(error)) }
            }
        }
        val endGate = if (encoderOutput) FrameWriterEndGate() else null
        val limiter = if (encoderOutput) maxFrameRate?.let { ExportFrameLimiter(it) } else null
        val writer = object : FrameWriter by output {
            override fun queueInputFrame(frame: Frame, writeCompleteFence: SyncFenceWrapper?) {
                output.queueInputFrame(frame, writeCompleteFence)
                onPreviewFrame?.invoke(frame.contentTimeUs)
                if (endGate?.outputQueued() == true) output.signalEndOfStream()
            }
            override fun signalEndOfStream() {
                if (endGate == null || endGate.requestEnd()) output.signalEndOfStream()
            }
        }
        val frameListener = object : FrameProcessor.Listener by listener {
            override fun onFrameProcessed(frame: Frame, fence: SyncFenceWrapper?) {
                listener.onFrameProcessed((frame as? NormalizedColorFrame)?.original ?: frame, fence)
            }
        }
        val delegate = DefaultGlFrameProcessor.Factory(context, objects, HardwareBufferJni.INSTANCE, executor)
            .create(writer, listenerExecutor, frameListener)
        val closed = AtomicBoolean()
        return object : FrameProcessor by delegate {
            override fun queue(frames: List<AsyncFrame>): Boolean {
                if (closed.get()) return false
                val timeUs = frames.first().frame.contentTimeUs
                if (limiter != null && !limiter.shouldKeep(timeUs)) {
                    // No GPU read is scheduled. Return every original identity
                    // and its acquire fence, preserving producer buffer ownership.
                    // Dropped packets never enter the encoder's EOS accounting.
                    listenerExecutor.execute {
                        frames.forEach { listener.onFrameProcessed(it.frame, it.acquireFence) }
                    }
                    return true
                }
                val normalized = frames.map { async ->
                    val frame = async.frame as? HardwareBufferFrame
                    val color = frame?.format?.colorInfo
                    val hint = FrameColorHints.normalized(color)
                    if (frame == null || hint == color) async else AsyncFrame(
                        NormalizedColorFrame(frame, frame.format.buildUpon().setColorInfo(hint).build()), async.acquireFence)
                }
                val accepted = delegate.queue(normalized)
                if (accepted) {
                    limiter?.accepted(timeUs)
                    endGate?.inputQueued()
                }
                return accepted
            }
            override fun signalEndOfStream() {
                endGate?.inputEnded()
                delegate.signalEndOfStream()
                if (endGate != null) executor.execute {
                    if (endGate.requestEnd()) output.signalEndOfStream()
                }
            }
            override fun close() {
                if (!closed.compareAndSet(false, true)) return
                delegate.close()
                // Media3 close enqueues its releases. Release the context after those jobs.
                executor.execute {
                    try { objects.release(GlUtil.getDefaultEglDisplay()) }
                    catch (error: Exception) { android.util.Log.w("PikoMedia", "Frame context release failed", error) }
                    finally { executor.shutdown() }
                }
            }
        }
    }
}
