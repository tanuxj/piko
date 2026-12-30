package app.piko.piko

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Turns the finished AAC mix into a 16-bit PCM WAV file (nothing is re-mixed or re-timed). */
object WavExport {
    /** The 44-byte RIFF header of a PCM WAV. [dataBytes] is the size of the sample data that follows. */
    fun header(sampleRate: Int, channels: Int, dataBytes: Long): ByteArray {
        require(sampleRate in 8_000..192_000 && channels in 1..8) { "Unsupported audio format." }
        require(dataBytes in 0..(0xFFFFFFFFL - 36)) { "Audio is too long for a WAV file." }
        val byteRate = sampleRate * channels * 2
        return ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN).apply {
            put("RIFF".toByteArray()); putInt((36 + dataBytes).toInt()); put("WAVE".toByteArray())
            put("fmt ".toByteArray()); putInt(16); putShort(1); putShort(channels.toShort())
            putInt(sampleRate); putInt(byteRate); putShort((channels * 2).toShort()); putShort(16)
            put("data".toByteArray()); putInt(dataBytes.toInt())
        }.array()
    }

    /** Converts decoder output (16-bit or float) to little-endian 16-bit samples. */
    fun toPcm16(input: ByteBuffer, encoding: Int): ByteArray {
        val src = input.duplicate().order(ByteOrder.nativeOrder())
        return when (encoding) {
            AudioFormat.ENCODING_PCM_FLOAT -> {
                val count = src.remaining() / 4
                val out = ByteBuffer.allocate(count * 2).order(ByteOrder.LITTLE_ENDIAN)
                repeat(count) { out.putShort((src.getFloat().coerceIn(-1f, 1f) * 32767f).toInt().toShort()) }
                out.array()
            }
            else -> {
                val out = ByteArray(src.remaining())
                val little = ByteBuffer.wrap(out).order(ByteOrder.LITTLE_ENDIAN)
                while (src.remaining() >= 2) little.putShort(src.getShort())
                out
            }
        }
    }

    /** Decodes [source] (any audio file the device can read) into [target]; returns the duration in ms. */
    fun convert(source: File, target: File): Long {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            extractor.setDataSource(source.path)
            val index = (0 until extractor.trackCount).firstOrNull {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
            } ?: throw IllegalStateException("There is no audio to convert.")
            extractor.selectTrack(index)
            val format = extractor.getTrackFormat(index)
            codec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
            codec.configure(format, null, null, 0)
            codec.start()
            var sampleRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            var encoding = AudioFormat.ENCODING_PCM_16BIT
            var written = 0L
            RandomAccessFile(target, "rw").use { out ->
                out.setLength(0)
                out.write(ByteArray(44)) // placeholder, rewritten once the size is known
                val info = MediaCodec.BufferInfo()
                var inputDone = false
                var outputDone = false
                while (!outputDone) {
                    if (!inputDone) {
                        val i = codec.dequeueInputBuffer(10_000)
                        if (i >= 0) {
                            val buffer = codec.getInputBuffer(i)!!
                            val size = extractor.readSampleData(buffer, 0)
                            if (size < 0) { codec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM); inputDone = true }
                            else { codec.queueInputBuffer(i, 0, size, extractor.sampleTime, 0); extractor.advance() }
                        }
                    }
                    val o = codec.dequeueOutputBuffer(info, 10_000)
                    when {
                        o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                            val f = codec.outputFormat
                            sampleRate = f.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                            channels = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                            encoding = if (f.containsKey(MediaFormat.KEY_PCM_ENCODING)) f.getInteger(MediaFormat.KEY_PCM_ENCODING) else AudioFormat.ENCODING_PCM_16BIT
                        }
                        o >= 0 -> {
                            if (info.size > 0) {
                                val buffer = codec.getOutputBuffer(o)!!
                                buffer.position(info.offset).limit(info.offset + info.size)
                                val pcm = toPcm16(buffer, encoding)
                                out.write(pcm); written += pcm.size
                            }
                            codec.releaseOutputBuffer(o, false)
                            if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) outputDone = true
                        }
                    }
                }
                out.seek(0); out.write(header(sampleRate, channels, written))
            }
            return written * 1000 / (sampleRate.toLong() * channels * 2)
        } finally {
            try { codec?.stop() } catch (_: Exception) {}
            codec?.release(); extractor.release()
        }
    }
}
