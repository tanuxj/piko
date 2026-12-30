package app.piko.piko

import android.app.Instrumentation
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.SpeedParameters
import androidx.media3.common.audio.SpeedProvider
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Debug-only experiment: exports a clip through Media3 with a stepped speed provider so the time base and
 * the output length can be measured.
 *   adb shell am instrument -w -e in a.mp4 -e out b.mp4 -e start 1000 -e end 5000 -e stepMs 500 -e speeds 1,2,0.5 \
 *       app.piko.piko/.SpeedProbeInstrumentation
 * `speeds` has one value per `stepMs` of the provider's time (the last one holds).
 */
class SpeedProbeInstrumentation : Instrumentation() {
    private var given: Bundle? = null
    override fun onCreate(arguments: Bundle?) { super.onCreate(arguments); given = arguments; start() }

    override fun onStart() {
        super.onStart()
        val args = given ?: Bundle()
        val result = Bundle()
        try {
            val cache = targetContext.cacheDir
            val speeds = requireNotNull(args.getString("speeds")).split(",").map { it.toFloat() }
            val stepUs = requireNotNull(args.getString("stepMs")).toLong() * 1000
            val provider = object : SpeedProvider {
                private fun index(timeUs: Long) = (timeUs / stepUs).toInt().coerceIn(0, speeds.lastIndex)
                override fun getSpeed(timeUs: Long): Float = speeds[index(timeUs)]
                override fun getNextSpeedChangeTimeUs(timeUs: Long): Long {
                    val i = index(timeUs)
                    return if (timeUs >= stepUs * speeds.lastIndex) C.TIME_UNSET else (i + 1) * stepUs
                }
            }
            val clip = MediaItem.ClippingConfiguration.Builder()
                .setStartPositionMs(requireNotNull(args.getString("start")).toLong())
                .setEndPositionMs(requireNotNull(args.getString("end")).toLong()).build()
            val item = EditedMediaItem.Builder(MediaItem.Builder().setUri(Uri.fromFile(File(cache, requireNotNull(args.getString("in")))))
                .setClippingConfiguration(clip).build())
                .setSpeed(SpeedParameters(provider, true)).build()
            val out = File(cache, requireNotNull(args.getString("out")))
            out.delete()
            val thread = HandlerThread("probe").apply { start() }
            val done = CountDownLatch(1)
            var failure: Throwable? = null
            val transformer = Transformer.Builder(targetContext).setLooper(thread.looper)
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(composition: Composition, exportResult: ExportResult) { done.countDown() }
                    override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) { failure = exportException; done.countDown() }
                }).build()
            Handler(thread.looper).post { try { transformer.start(item, out.path) } catch (e: Throwable) { failure = e; done.countDown() } }
            check(done.await(5, TimeUnit.MINUTES)) { "timeout" }
            failure?.let { throw it }
            thread.quitSafely()
            result.putString("stream", "PROBE_OK ${out.length()} bytes\n")
        } catch (error: Throwable) {
            result.putString("stream", "PROBE_FAILED ${error::class.java.simpleName}: ${error.message}\n${error.stackTraceToString().take(1500)}\n")
        }
        finish(0, result)
    }
}
