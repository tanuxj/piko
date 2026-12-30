package app.piko.piko

import android.content.Context
import android.os.Bundle
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import java.io.File
import java.util.Locale
import java.util.UUID

/** The phone's own text-to-speech engine: lists voices, speaks a preview and writes speech to a WAV file. */
class SpeechSynth(private val context: Context) {
    private var tts: TextToSpeech? = null
    private var ready = false
    private val waiting = ArrayList<(Boolean) -> Unit>()
    private val pending = HashMap<String, (Throwable?) -> Unit>()

    /** Runs [then] once the engine is up (true) or has failed to start (false). Call on the main thread. */
    private fun whenReady(then: (Boolean) -> Unit) {
        if (ready) { then(true); return }
        waiting.add(then)
        if (tts != null) return
        tts = TextToSpeech(context.applicationContext) { status ->
            ready = status == TextToSpeech.SUCCESS
            val engine = tts
            if (ready && engine != null) {
                engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                    override fun onStart(utteranceId: String?) {}
                    override fun onDone(utteranceId: String?) { finish(utteranceId, null) }
                    @Deprecated("Deprecated in Java")
                    override fun onError(utteranceId: String?) { finish(utteranceId, IllegalStateException("The voice could not speak that.")) }
                    override fun onError(utteranceId: String?, errorCode: Int) {
                        finish(utteranceId, IllegalStateException("The voice could not speak that (error $errorCode)."))
                    }
                })
            } else {
                engine?.shutdown()
                tts = null
            }
            val list = ArrayList(waiting)
            waiting.clear()
            list.forEach { it(ready) }
        }
    }

    private fun finish(id: String?, error: Throwable?) {
        val callback = synchronized(pending) { pending.remove(id) } ?: return
        mainPost { callback(error) }
    }

    private fun mainPost(block: () -> Unit) = android.os.Handler(android.os.Looper.getMainLooper()).post(block)

    class Voice(val name: String, val tag: String, val label: String, val offline: Boolean, val quality: Int)

    fun voices(callback: (List<Voice>?) -> Unit) = whenReady { ok ->
        if (!ok) { callback(null); return@whenReady }
        val all = try { tts?.voices ?: emptySet() } catch (_: Exception) { emptySet() }
        callback(all.filter { !it.features.contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED) }
            .map { Voice(it.name, it.locale.toLanguageTag(), it.locale.getDisplayName(Locale.getDefault()), !it.isNetworkConnectionRequired, it.quality) }
            .sortedWith(compareBy({ it.label }, { !it.offline }, { -it.quality }, { it.name })))
    }

    private fun configure(engine: TextToSpeech, voiceName: String?, rate: Float, pitch: Float) {
        if (voiceName != null) {
            engine.voices?.firstOrNull { it.name == voiceName }?.let { engine.voice = it }
        }
        engine.setSpeechRate(rate)
        engine.setPitch(pitch)
    }

    /** Writes [text] to [target] (a WAV file). [done] gets null on success. */
    fun synthesize(text: String, voiceName: String?, rate: Float, pitch: Float, target: File, done: (Throwable?) -> Unit) {
        require(text.isNotBlank() && text.length <= MAX_CHARS) { "Write between 1 and $MAX_CHARS characters." }
        require(rate in 0.25f..3f && pitch in 0.25f..2f) { "Invalid speech speed or pitch." }
        whenReady { ok ->
            val engine = tts
            if (!ok || engine == null) { done(IllegalStateException("This phone has no text-to-speech engine installed.")); return@whenReady }
            try {
                configure(engine, voiceName, rate, pitch)
                val id = UUID.randomUUID().toString()
                synchronized(pending) { pending[id] = done }
                val code = engine.synthesizeToFile(text, Bundle(), target, id)
                if (code != TextToSpeech.SUCCESS) finish(id, IllegalStateException("The voice could not start."))
            } catch (error: Exception) { done(error) }
        }
    }

    fun speak(text: String, voiceName: String?, rate: Float, pitch: Float, done: (Throwable?) -> Unit) {
        require(text.isNotBlank() && text.length <= MAX_CHARS) { "Write between 1 and $MAX_CHARS characters." }
        require(rate in 0.25f..3f && pitch in 0.25f..2f) { "Invalid speech speed or pitch." }
        whenReady { ok ->
            val engine = tts
            if (!ok || engine == null) { done(IllegalStateException("This phone has no text-to-speech engine installed.")); return@whenReady }
            try {
                configure(engine, voiceName, rate, pitch)
                val id = UUID.randomUUID().toString()
                synchronized(pending) { pending[id] = done }
                if (engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, id) != TextToSpeech.SUCCESS) finish(id, IllegalStateException("The voice could not start."))
            } catch (error: Exception) { done(error) }
        }
    }

    fun stop() { if (ready) tts?.stop() }

    fun shutdown() {
        tts?.stop(); tts?.shutdown(); tts = null; ready = false
        synchronized(pending) { pending.clear() }
    }

    companion object { const val MAX_CHARS = 3000 }
}
