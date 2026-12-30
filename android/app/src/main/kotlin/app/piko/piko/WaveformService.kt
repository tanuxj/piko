package app.piko.piko

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Process
import android.os.SystemClock
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.CancellationException
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger

/** One cancellable background decoder; never owns a preview/export codec. */
class WaveformService(cacheDirectory: File) {
    private val generation=AtomicInteger()
    private val executor=Executors.newSingleThreadExecutor { task -> Thread(task,"PikoWaveform") }
    private val cache=WaveformCache(File(cacheDirectory,"piko-waveforms"))
    fun cancelAndDrain(done: () -> Unit) {
        generation.incrementAndGet()
        executor.execute { done() }
    }
    fun close() { generation.incrementAndGet();executor.shutdown() }
    fun load(file: File, fallbackDurationUs: Long, done: (Result<Map<String,Any>>) -> Unit) {
        val revision=generation.get()
        executor.execute {
            Process.setThreadPriority(Process.THREAD_PRIORITY_BACKGROUND)
            fun current() { if (revision != generation.get()) throw CancellationException("Waveform paused.") }
            done(runCatching {
                current()
                val stored=cache.read(file,fallbackDurationUs)
                if (stored != null) {
                    current();android.util.Log.d("PikoWaveform","Cache hit ${file.name}");stored.payload(true)
                } else {
                    val result=decode(file,fallbackDurationUs,::current)
                    current()
                    // Cache eviction/storage failure must not hide a decoded waveform.
                    runCatching { cache.write(file,fallbackDurationUs,result) }
                    android.util.Log.d("PikoWaveform","Decoded ${file.name}: ${result.peaks.size} bins")
                    result.payload(false)
                }
            })
        }
    }
    private fun decode(file: File, fallbackDurationUs: Long, current: () -> Unit): WaveformData {
        val extractor=MediaExtractor()
        var codec: MediaCodec?=null
        try {
            extractor.setDataSource(file.path)
            val track=(0 until extractor.trackCount).firstOrNull {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
            } ?: error("No audio track for waveform.")
            extractor.selectTrack(track)
            val format=extractor.getTrackFormat(track)
            val duration=if(format.containsKey(MediaFormat.KEY_DURATION)) format.getLong(MediaFormat.KEY_DURATION) else fallbackDurationUs
            val bins=PcmPeakBins(if(duration > 0) duration else fallbackDurationUs)
            var outputFormat=format
            fun consume(buffer: ByteBuffer, timeUs: Long) {
                val encoding=when(if(outputFormat.containsKey(MediaFormat.KEY_PCM_ENCODING)) outputFormat.getInteger(MediaFormat.KEY_PCM_ENCODING) else AudioFormat.ENCODING_PCM_16BIT) {
                    AudioFormat.ENCODING_PCM_8BIT -> PcmPeakBins.Encoding.U8
                    AudioFormat.ENCODING_PCM_16BIT -> PcmPeakBins.Encoding.S16
                    AudioFormat.ENCODING_PCM_24BIT_PACKED -> PcmPeakBins.Encoding.S24
                    AudioFormat.ENCODING_PCM_32BIT -> PcmPeakBins.Encoding.S32
                    AudioFormat.ENCODING_PCM_FLOAT -> PcmPeakBins.Encoding.F32
                    else -> error("Unsupported PCM waveform format.")
                }
                bins.append(buffer,timeUs,outputFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE),
                    outputFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT),encoding)
            }
            val mime=requireNotNull(format.getString(MediaFormat.KEY_MIME))
            if (mime == "audio/raw") {
                val buffer=ByteBuffer.allocateDirect(1024*1024)
                while(true) {
                    current();buffer.clear()
                    val count=extractor.readSampleData(buffer,0)
                    if(count < 0) break
                    buffer.position(0);buffer.limit(count);consume(buffer,extractor.sampleTime)
                    if(!extractor.advance()) break
                }
            } else {
                val decoder=MediaCodec.createDecoderByType(mime)
                codec=decoder;decoder.configure(format,null,null,0);decoder.start()
                var inputEnded=false;var outputEnded=false
                val info=MediaCodec.BufferInfo()
                var lastProgress=SystemClock.elapsedRealtime()
                while(!outputEnded) {
                    current()
                    check(SystemClock.elapsedRealtime()-lastProgress < 15000) { "Waveform decoder stalled." }
                    if(!inputEnded) {
                        val slot=decoder.dequeueInputBuffer(10000)
                        if(slot>=0) {
                            val input=requireNotNull(decoder.getInputBuffer(slot));input.clear()
                            val count=extractor.readSampleData(input,0)
                            if(count<0) {
                                decoder.queueInputBuffer(slot,0,0,0,MediaCodec.BUFFER_FLAG_END_OF_STREAM);inputEnded=true
                            } else {
                                decoder.queueInputBuffer(slot,0,count,extractor.sampleTime,0);extractor.advance()
                            }
                        }
                    }
                    val slot=decoder.dequeueOutputBuffer(info,10000)
                    if(slot == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) outputFormat=decoder.outputFormat
                    if(slot>=0) {
                        try {
                            if(info.size>0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                                val output=requireNotNull(decoder.getOutputBuffer(slot))
                                output.position(info.offset);output.limit(info.offset+info.size)
                                consume(output.slice(),info.presentationTimeUs)
                            }
                            lastProgress=SystemClock.elapsedRealtime()
                            outputEnded=info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
                        } finally { decoder.releaseOutputBuffer(slot,false) }
                    }
                }
            }
            current()
            return WaveformData(bins.durationUs,bins.binUs,bins.peaks).also { it.validate() }
        } finally { try { codec?.release() } finally { extractor.release() } }
    }
}
