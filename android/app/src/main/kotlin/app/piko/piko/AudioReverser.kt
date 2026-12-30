package app.piko.piko

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer

/**
 * Decodes the part of a file's sound that a clip uses, plays it backwards and writes it as AAC in an M4A.
 * The whole part is held in memory as 16-bit PCM, which is why callers cap the length (a minute of
 * stereo 48 kHz sound is about 11 MB).
 */
object AudioReverser {
    private const val TIMEOUT_US = 10_000L
    private const val AAC = "audio/mp4a-latm"

    class Pcm(val data: ByteArray, val rate: Int, val channels: Int) {
        val frameBytes get() = channels * 2
        val frames get() = data.size / frameBytes
    }

    /** Writes the sound between [startUs] and [endUs] of [source], reversed, to [target] (M4A). */
    fun render(source: File, startUs: Long, endUs: Long, target: File) {
        val pcm = decode(source, startUs, endUs)
        PcmReverse.reverseFrames(pcm.data, pcm.data.size, pcm.frameBytes)
        encode(pcm, target)
    }

    fun decode(source: File, startUs: Long, endUs: Long): Pcm {
        require(endUs > startUs) { "Nothing to reverse." }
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
            val out = ByteArrayOutputStream()
            val info = MediaCodec.BufferInfo()
            var inputDone = false
            var outputDone = false
            var idle = 0
            while (!outputDone) {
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
                        progressed = true
                    }
                    index >= 0 -> {
                        progressed = true
                        if (info.size > 0) {
                            require(channels in 1..2) { "This sound has more than two channels, which cannot be reversed." }
                            val buffer = requireNotNull(decoder.getOutputBuffer(index))
                            buffer.position(info.offset)
                            buffer.limit(info.offset + info.size)
                            val raw = ByteArray(info.size)
                            buffer.get(raw)
                            val pcm = if (floatPcm) PcmReverse.floatToPcm16(raw, 0, raw.size) else raw
                            val frameBytes = channels * 2
                            val frames = pcm.size / frameBytes
                            val keep = PcmReverse.keptFrames(info.presentationTimeUs, frames, rate, startUs, endUs)
                            if (!keep.isEmpty()) out.write(pcm, keep.first * frameBytes, (keep.last + 1 - keep.first) * frameBytes)
                        }
                        decoder.releaseOutputBuffer(index, false)
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) outputDone = true
                    }
                }
                idle = if (progressed) 0 else idle + 1
                check(idle < 500) { "The sound decoder stopped responding." }
            }
            require(out.size() > 0) { "The part of the clip that is used has no sound." }
            return Pcm(out.toByteArray(), rate, channels)
        } finally {
            runCatching { codec?.stop() }
            runCatching { codec?.release() }
            extractor.release()
        }
    }

    fun encode(pcm: Pcm, target: File) {
        require(pcm.rate in 8_000..48_000) { "This sound's sample rate (${pcm.rate} Hz) cannot be reversed." }
        target.parentFile?.mkdirs()
        if (target.exists()) target.delete()
        val format = MediaFormat.createAudioFormat(AAC, pcm.rate, pcm.channels).apply {
            setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
            setInteger(MediaFormat.KEY_BIT_RATE, 96_000 * pcm.channels)
            setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 64 * 1024)
        }
        val encoder = MediaCodec.createEncoderByType(AAC)
        var muxer: MediaMuxer? = null
        var started = false
        try {
            encoder.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            encoder.start()
            muxer = MediaMuxer(target.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            var track = -1
            val info = MediaCodec.BufferInfo()
            var position = 0
            var inputDone = false
            var outputDone = false
            var idle = 0
            while (!outputDone) {
                var progressed = false
                if (!inputDone) {
                    val index = encoder.dequeueInputBuffer(TIMEOUT_US)
                    if (index >= 0) {
                        progressed = true
                        val buffer = requireNotNull(encoder.getInputBuffer(index))
                        buffer.clear()
                        val room = (buffer.capacity() / pcm.frameBytes) * pcm.frameBytes
                        val count = minOf(room, pcm.data.size - position)
                        val timeUs = (position / pcm.frameBytes).toLong() * 1_000_000L / pcm.rate
                        if (count <= 0) {
                            encoder.queueInputBuffer(index, 0, 0, timeUs, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            buffer.put(pcm.data, position, count)
                            encoder.queueInputBuffer(index, 0, count, timeUs, 0)
                            position += count
                        }
                    }
                }
                val index = encoder.dequeueOutputBuffer(info, TIMEOUT_US)
                when {
                    index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        check(track < 0) { "The sound encoder changed format twice." }
                        track = muxer.addTrack(encoder.outputFormat)
                        muxer.start()
                        started = true
                        progressed = true
                    }
                    index >= 0 -> {
                        progressed = true
                        val buffer = requireNotNull(encoder.getOutputBuffer(index))
                        if (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0) info.size = 0
                        if (info.size > 0) {
                            check(started) { "The sound encoder produced data before its format." }
                            buffer.position(info.offset)
                            buffer.limit(info.offset + info.size)
                            muxer.writeSampleData(track, buffer, info)
                        }
                        encoder.releaseOutputBuffer(index, false)
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) outputDone = true
                    }
                }
                idle = if (progressed) 0 else idle + 1
                check(idle < 500) { "The sound encoder stopped responding." }
            }
            check(started) { "The reversed sound is empty." }
        } catch (error: Exception) {
            target.delete()
            throw error
        } finally {
            runCatching { encoder.stop() }
            runCatching { encoder.release() }
            runCatching { if (started) muxer?.stop() }
            runCatching { muxer?.release() }
        }
    }
}
