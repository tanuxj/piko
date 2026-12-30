package app.piko.piko

import org.vosk.LibVosk
import org.vosk.LogLevel
import org.vosk.Model
import org.vosk.Recognizer
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Listens to the sound a clip uses and returns what was said as Vosk's own JSON, one string per
 * utterance, each with word-level start and end times (seconds from the first sample). The caller turns
 * those into caption lines; keeping this layer raw keeps the native side small.
 */
object SpeechTranscriber {
    class Transcript(val offsetUs: Long, val results: List<String>)

    fun transcribe(
        modelDir: File,
        source: File,
        startUs: Long,
        endUs: Long,
        cancel: AtomicBoolean,
        progress: (Float) -> Unit,
    ): Transcript {
        LibVosk.setLogLevel(LogLevel.WARNINGS)
        val results = ArrayList<String>()
        Model(modelDir.path).use { model ->
            Recognizer(model, 16_000f).use { recognizer ->
                recognizer.setWords(true)
                val decoded = SpeechDecoder.decode(source, startUs, endUs, cancel, progress) { chunk ->
                    if (recognizer.acceptWaveForm(chunk, chunk.size)) results += recognizer.result
                }
                results += recognizer.finalResult
                return Transcript(decoded.firstSampleUs, results)
            }
        }
    }
}
