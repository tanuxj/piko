package app.piko.piko

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.AudioProcessor.AudioFormat
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.audio.SonicAudioProcessor
import androidx.media3.common.util.UnstableApi
import java.nio.ByteBuffer

/**
 * Every stem is written as 48 kHz stereo. Media3 mixes at the rate of the first sound in the
 * mix, so without this a voice stem made of 44.1 kHz recordings would not line up with a
 * 48 kHz clip-sound stem in another editor.
 */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
object StemFormat {
    const val SAMPLE_RATE = 48_000
    const val CHANNELS = 2

    fun processors(): List<AudioProcessor> = listOf(
        ToStereo(),
        SonicAudioProcessor().apply { setOutputSampleRateHz(SAMPLE_RATE) },
    )
}

/** Mono is copied to both sides; more than two channels keep the front left and right. Stereo passes untouched. */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
class ToStereo : BaseAudioProcessor() {
    override fun onConfigure(inputAudioFormat: AudioFormat): AudioFormat {
        if (inputAudioFormat.encoding != C.ENCODING_PCM_16BIT && inputAudioFormat.encoding != C.ENCODING_PCM_FLOAT) {
            throw AudioProcessor.UnhandledAudioFormatException(inputAudioFormat)
        }
        if (inputAudioFormat.channelCount == 2) return AudioFormat.NOT_SET
        return AudioFormat(inputAudioFormat.sampleRate, 2, inputAudioFormat.encoding)
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        val channels = inputAudioFormat.channelCount
        val sample = if (inputAudioFormat.encoding == C.ENCODING_PCM_FLOAT) 4 else 2
        val frames = inputBuffer.remaining() / (channels * sample)
        val out = replaceOutputBuffer(frames * 2 * sample)
        repeat(frames) {
            val start = inputBuffer.position()
            for (side in 0 until 2) {
                val at = start + (if (channels == 1) 0 else side) * sample
                if (sample == 4) out.putFloat(inputBuffer.getFloat(at)) else out.putShort(inputBuffer.getShort(at))
            }
            inputBuffer.position(start + channels * sample)
        }
        out.flip()
    }
}
