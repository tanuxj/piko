package app.piko.piko

import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import java.nio.ByteBuffer

/** Decoder packets may straddle source-out. Keep only the chosen PCM frames. */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
class ClipDurationAudioProcessor(private val durationUs: Long) : BaseAudioProcessor() {
    private val window = AudioFrameWindow(durationUs)

    override fun onConfigure(format: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat {
        if (format.bytesPerFrame <= 0) throw AudioProcessor.UnhandledAudioFormatException(format)
        return format
    }

    override fun onFlush(streamMetadata: AudioProcessor.StreamMetadata) {
        window.reset(inputAudioFormat.sampleRate, streamMetadata.positionOffsetUs)
    }

    override fun queueInput(input: ByteBuffer) {
        window.copyInput(input, inputAudioFormat.bytesPerFrame) { replaceOutputBuffer(it) }
    }
}
