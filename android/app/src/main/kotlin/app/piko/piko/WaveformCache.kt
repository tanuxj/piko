package app.piko.piko

import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption

data class WaveformData(val durationUs: Long, val binUs: Long, val peaks: FloatArray) {
    fun payload(cached: Boolean): Map<String,Any> = mapOf("durationUs" to durationUs,"binUs" to binUs,
        "peaks" to DoubleArray(peaks.size) { peaks[it].toDouble() },"cached" to cached)
    fun validate() {
        require(durationUs > 0 && binUs > 0 && peaks.size in 1..60000 &&
            (durationUs-1)/binUs+1 == peaks.size.toLong() && peaks.all { it.isFinite() && it in 0f..1f })
    }
}

/** File identity is checked inside the entry; hash collisions can only cause a miss. */
class WaveformCache(private val root: File) {
    private fun entry(source: File) = File(root,"v1-${source.canonicalPath.hashCode().toUInt().toString(16)}.peaks")
    fun read(source: File, expectedDurationUs: Long): WaveformData? = try {
        DataInputStream(entry(source).inputStream().buffered()).use { input ->
            require(input.readInt() == 0x50494B31 && input.readUTF() == source.canonicalPath &&
                input.readLong() == source.length() && input.readLong() == source.lastModified() &&
                input.readLong() == expectedDurationUs)
            val duration=input.readLong();val bin=input.readLong();val count=input.readInt()
            require(count in 1..60000)
            WaveformData(duration,bin,FloatArray(count) { input.readFloat() }).also { it.validate() }
        }
    } catch (_: Exception) { null }
    fun write(source: File, expectedDurationUs: Long, data: WaveformData) {
        data.validate();root.mkdirs()
        val target=entry(source)
        val temporary=File(root,target.name+".tmp")
        try {
            DataOutputStream(temporary.outputStream().buffered()).use { output ->
                output.writeInt(0x50494B31);output.writeUTF(source.canonicalPath)
                output.writeLong(source.length());output.writeLong(source.lastModified());output.writeLong(expectedDurationUs)
                output.writeLong(data.durationUs);output.writeLong(data.binUs);output.writeInt(data.peaks.size)
                data.peaks.forEach { output.writeFloat(it) }
            }
            Files.move(temporary.toPath(),target.toPath(),StandardCopyOption.REPLACE_EXISTING)
        } finally { temporary.delete() }
    }
}
