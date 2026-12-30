package app.piko.piko

import android.app.Instrumentation
import android.os.Bundle
import java.io.File

/**
 * Debug-only: runs the native reverse pipeline inside the app process so it can be checked on an
 * emulator without driving the UI. Files live in the app's cache folder (copy them in with run-as).
 *   adb shell am instrument -w -e in src.mp4 -e out rev.mp4 -e start 500 -e end 3500 [-e audio 1] \
 *       app.piko.piko/.ReverseInstrumentation
 * Not part of release builds (it lives in the debug source set).
 */
class ReverseInstrumentation : Instrumentation() {
    private var given: Bundle? = null

    override fun onCreate(arguments: Bundle?) {
        super.onCreate(arguments)
        given = arguments
        start()
    }

    override fun onStart() {
        super.onStart()
        val args = given ?: Bundle()
        val cache = targetContext.cacheDir
        val result = Bundle()
        val started = System.currentTimeMillis()
        try {
            val out = File(cache, requireNotNull(args.getString("out")))
            ClipReverser.reverse(
                targetContext, File(cache, requireNotNull(args.getString("in"))), out,
                requireNotNull(args.getString("start")).toLong(), requireNotNull(args.getString("end")).toLong(),
                hasVideo = args.getString("audio") == null,
            )
            result.putString("stream", "REVERSE_OK ${System.currentTimeMillis() - started} ms, ${out.length()} bytes\n")
        } catch (error: Throwable) {
            result.putString("stream", "REVERSE_FAILED ${error::class.java.simpleName}: ${error.message}\n${error.stackTraceToString().take(1800)}\n")
        }
        finish(0, result)
    }
}
