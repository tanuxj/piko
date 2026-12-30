package app.piko.piko

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Streams the sound a clip uses, between [startUs] and [endUs] of the source file, as 16 kHz mono samples.
 * Nothing is kept: each piece goes to [sink] and is dropped, so a long recording costs no memory.
 */
object SpeechDecoder {
    private const val TIMEOUT_US = 10_000L

    class Result(
        /** Source time of the first sample handed to the sink. */
        val firstSampleUs: Long,
        val samples: Long,
    )

    fun decode(
        source: File,
        startUs: Long,
        endUs: Long,
        cancel: AtomicBoolean,
        progress: (Float) -> Unit,
        sink: (ShortArray) -> Unit,
    ): Result {
        require(endUs > startUs) { "Nothing to listen to." }
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            extractor.setDataSource(source.path)
            val track = (0 until extractor.trackCount).firstOrNull {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
            } ?: throw IllegalArgumentException("This clip has no sound.")
            val format = extractor.getTrackFormat(track)
            extractor.selectTrack(track)
            extractor.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            val decoder = MediaCodec.createDecoderByType(requireNotNull(format.getString(MediaFormat.KEY_MIME)))
            codec = decoder
            decoder.configure(format, null, null, 0)
            decoder.start()

            var rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            var floatPcm = false
            var resampler = SpeechResampler(rate, channels)
            var firstUs = -1L
            var samples = 0L
            val info = MediaCodec.BufferInfo()
            var inputDone = false
            var outputDone = false
            var idle = 0
            var lastReport = 0f
            while (!outputDone) {
                if (cancel.get()) throw CancelledException()
                var progressed = false
                if (!inputDone) {
                    val index = decoder.dequeueInputBuffer(TIMEOUT_US)
                    if (index >= 0) {
                        progressed = true
                        val buffer = requireNotNull(decoder.getInputBuffer(index))
                        val size = extractor.readSampleData(buffer, 0)
                        val time = extractor.sampleTime
                        if (size < 0 || time >= endUs) {
                            decoder.queueInputBuffer(index, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            decoder.queueInputBuffer(index, 0, size, time, 0)
                            extractor.advance()
                        }
                    }
                }
                val index = decoder.dequeueOutputBuffer(info, TIMEOUT_US)
                when {
                    index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        val next = decoder.outputFormat
                        rate = next.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        channels = next.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        floatPcm = next.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
                            next.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_FLOAT
                        resampler = SpeechResampler(rate, channels)
                        progressed = true
                    }
                    index >= 0 -> {
                        progressed = true
                        if (info.size > 0) {
                            val buffer = requireNotNull(decoder.getOutputBuffer(index))
                            buffer.position(info.offset)
                            buffer.limit(info.offset + info.size)
                            val raw = ByteArray(info.size)
                            buffer.get(raw)
                            val pcm = if (floatPcm) PcmReverse.floatToPcm16(raw, 0, raw.size) else raw
                            val frameBytes = channels * 2
                            val frames = pcm.size / frameBytes
                            val keep = PcmReverse.keptFrames(info.presentationTimeUs, frames, rate, startUs, endUs)
                            if (!keep.isEmpty()) {
                                if (firstUs < 0) {
                                    firstUs = info.presentationTimeUs + keep.first * 1_000_000L / rate
                                }
                                val from = keep.first * frameBytes
                                val piece = pcm.copyOfRange(from, (keep.last + 1) * frameBytes)
                                val out = resampler.process(piece, piece.size)
                                if (out.isNotEmpty()) {
                                    samples += out.size
                                    sink(out)
                                }
                                val done = ((info.presentationTimeUs - startUs).toFloat() / (endUs - startUs)).coerceIn(0f, 1f)
                                if (done - lastReport >= .01f) {
                                    lastReport = done
                                    progress(done)
                                }
                            }
                        }
                        decoder.releaseOutputBuffer(index, false)
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) outputDone = true
                    }
                }
                idle = if (progressed) 0 else idle + 1
                check(idle < 500) { "The sound decoder stopped responding." }
            }
            require(samples > 0) { "The part of the clip that is used has no sound." }
            return Result(firstUs.coerceAtLeast(startUs), samples)
        } finally {
            runCatching { codec?.stop() }
            runCatching { codec?.release() }
            extractor.release()
        }
    }

    class CancelledException : RuntimeException("Cancelled.")
}
