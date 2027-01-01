package app.piko.piko

import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File
import java.util.zip.Deflater
import java.util.zip.Inflater

/**
 * A person matte for part of a video: small masks (one byte a pixel, 255 = person, row 0 = top) at
 * source times. Made once by [MatteMaker], then sampled every frame by [MatteFx].
 *
 * File: "PKMT", version, width, height, count, then per mask its source ms, length and deflated bytes.
 */
class Matte(val width: Int, val height: Int, val timesMs: LongArray, private val packed: List<ByteArray>) {
    init {
        require(width in 2..MAX_SIDE && height in 2..MAX_SIDE) { "Invalid matte size." }
        require(timesMs.isNotEmpty() && timesMs.size == packed.size) { "The matte is empty." }
        for (i in 1 until timesMs.size) require(timesMs[i] > timesMs[i - 1]) { "Matte times are out of order." }
    }

    val count get() = timesMs.size

    /** The two masks around [sourceMs] and how far between them it is (0 = the first, 1 = the second). */
    fun around(sourceMs: Double): Triple<Int, Int, Float> {
        if (sourceMs <= timesMs[0]) return Triple(0, 0, 0f)
        val last = timesMs.size - 1
        if (sourceMs >= timesMs[last]) return Triple(last, last, 0f)
        var lo = 0
        var hi = last
        while (hi - lo > 1) {
            val mid = (lo + hi) ushr 1
            if (timesMs[mid] <= sourceMs) lo = mid else hi = mid
        }
        val f = ((sourceMs - timesMs[lo]) / (timesMs[hi] - timesMs[lo])).toFloat()
        return Triple(lo, hi, f.coerceIn(0f, 1f))
    }

    /** Mask [i] unpacked: width * height bytes, top row first. */
    fun mask(i: Int): ByteArray {
        val out = ByteArray(width * height)
        val inflater = Inflater()
        try {
            inflater.setInput(packed[i])
            var n = 0
            while (n < out.size && !inflater.finished()) {
                val got = inflater.inflate(out, n, out.size - n)
                if (got == 0 && (inflater.needsInput() || inflater.needsDictionary())) break
                n += got
            }
            check(n == out.size) { "The matte file is damaged." }
        } finally { inflater.end() }
        return out
    }

    fun write(file: File) {
        file.parentFile?.mkdirs()
        DataOutputStream(file.outputStream().buffered()).use { out ->
            out.writeInt(MAGIC)
            out.writeInt(VERSION)
            out.writeInt(width)
            out.writeInt(height)
            out.writeInt(count)
            for (i in 0 until count) {
                out.writeLong(timesMs[i])
                out.writeInt(packed[i].size)
                out.write(packed[i])
            }
        }
    }

    companion object {
        const val MAGIC = 0x504B4D54 // "PKMT"
        const val VERSION = 1
        const val MAX_SIDE = 1024
        const val MAX_COUNT = 20_000

        /** Packs one mask of [width] x [height] bytes. */
        fun pack(mask: ByteArray): ByteArray {
            val deflater = Deflater(Deflater.BEST_SPEED)
            try {
                deflater.setInput(mask)
                deflater.finish()
                // Deflate never grows data by more than a few bytes per 16 KB block.
                val buffer = ByteArray(mask.size + mask.size / 100 + 1024)
                var n = 0
                while (!deflater.finished()) {
                    check(n < buffer.size) { "The matte could not be packed." }
                    n += deflater.deflate(buffer, n, buffer.size - n)
                }
                return buffer.copyOf(n)
            } finally { deflater.end() }
        }

        fun read(file: File): Matte {
            require(file.isFile) { "The background removal data is missing. Remove the background again." }
            DataInputStream(file.inputStream().buffered()).use { input ->
                require(input.readInt() == MAGIC && input.readInt() == VERSION) { "This is not a matte file." }
                val width = input.readInt()
                val height = input.readInt()
                val count = input.readInt()
                require(count in 1..MAX_COUNT) { "The matte file is damaged." }
                val times = LongArray(count)
                val packed = ArrayList<ByteArray>(count)
                for (i in 0 until count) {
                    times[i] = input.readLong()
                    val size = input.readInt()
                    require(size in 1..(width.toLong() * height + 1024).toInt()) { "The matte file is damaged." }
                    packed.add(ByteArray(size).also { input.readFully(it) })
                }
                return Matte(width, height, times, packed)
            }
        }

        /** Mask size for a [width] x [height] picture: the long side [longSide], both even. */
        fun sizeFor(width: Int, height: Int, longSide: Int = 256): Pair<Int, Int> {
            require(width > 0 && height > 0)
            val scale = longSide.toDouble() / maxOf(width, height)
            fun even(v: Double) = (Math.round(v / 2.0) * 2).toInt().coerceAtLeast(2)
            return even(width * scale) to even(height * scale)
        }

        private val cache = object : LinkedHashMap<String, Matte>(4, .75f, true) {
            override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, Matte>?) = size > 4
        }

        /** [read], remembering the last few files so rebuilding the preview does not read them again. */
        fun cached(file: File): Matte {
            val key = "${file.path}:${file.lastModified()}:${file.length()}"
            synchronized(cache) { cache[key]?.let { return it } }
            val matte = read(file)
            synchronized(cache) { cache[key] = matte }
            return matte
        }
    }
}
