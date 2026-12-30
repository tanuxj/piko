package app.piko.piko

import java.io.File
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow

/** A 3D lookup table parsed from a .cube file. Values are r-fastest, as in the format. */
class CubeLut(val size: Int, private val data: FloatArray) {
    init { require(size in 2..65 && data.size == size * size * size * 3) { "Invalid LUT." } }

    fun sample(r: Float, g: Float, b: Float): FloatArray {
        val s = (size - 1).toFloat()
        val fr = r.coerceIn(0f, 1f) * s; val fg = g.coerceIn(0f, 1f) * s; val fb = b.coerceIn(0f, 1f) * s
        val r0 = min(fr.toInt(), size - 2); val g0 = min(fg.toInt(), size - 2); val b0 = min(fb.toInt(), size - 2)
        val tr = fr - r0; val tg = fg - g0; val tb = fb - b0
        val out = FloatArray(3)
        for (c in 0..2) {
            fun at(i: Int, j: Int, k: Int) = data[((k * size + j) * size + i) * 3 + c]
            val c00 = at(r0, g0, b0) * (1 - tr) + at(r0 + 1, g0, b0) * tr
            val c10 = at(r0, g0 + 1, b0) * (1 - tr) + at(r0 + 1, g0 + 1, b0) * tr
            val c01 = at(r0, g0, b0 + 1) * (1 - tr) + at(r0 + 1, g0, b0 + 1) * tr
            val c11 = at(r0, g0 + 1, b0 + 1) * (1 - tr) + at(r0 + 1, g0 + 1, b0 + 1) * tr
            out[c] = (c00 * (1 - tg) + c10 * tg) * (1 - tb) + (c01 * (1 - tg) + c11 * tg) * tb
        }
        return out
    }

    companion object {
        /** Parses a 3D .cube file; throws IllegalArgumentException with a readable message otherwise. */
        fun parse(text: String): CubeLut {
            var size = 0
            var min = floatArrayOf(0f, 0f, 0f); var max = floatArrayOf(1f, 1f, 1f)
            val values = ArrayList<Float>()
            for (raw in text.lineSequence()) {
                val line = raw.substringBefore('#').trim()
                if (line.isEmpty()) continue
                val parts = line.split(Regex("\\s+"))
                when (parts[0]) {
                    "TITLE" -> {}
                    "LUT_1D_SIZE" -> throw IllegalArgumentException("Only 3D LUTs are supported.")
                    "LUT_3D_SIZE" -> size = parts.getOrNull(1)?.toIntOrNull() ?: throw IllegalArgumentException("Invalid LUT size.")
                    "DOMAIN_MIN" -> min = parts.drop(1).map { it.toFloat() }.toFloatArray()
                    "DOMAIN_MAX" -> max = parts.drop(1).map { it.toFloat() }.toFloatArray()
                    else -> {
                        if (parts.size != 3) throw IllegalArgumentException("Invalid LUT line.")
                        parts.forEach { values.add(it.toFloatOrNull() ?: throw IllegalArgumentException("Invalid LUT value.")) }
                    }
                }
            }
            require(size in 2..65) { "LUT size must be between 2 and 65." }
            require(values.size == size * size * size * 3) { "The LUT has the wrong number of entries." }
            require(min.size == 3 && max.size == 3) { "Invalid LUT domain." }
            val data = FloatArray(values.size) { i ->
                val c = i % 3
                val span = max[c] - min[c]
                require(span > 0f) { "Invalid LUT domain." }
                ((values[i] - min[c]) / span).coerceIn(0f, 1f)
            }
            return CubeLut(size, data)
        }
    }
}

/** Monotone cubic curve through control points in 0..1, baked to a 256-entry table. */
object CurveTable {
    val IDENTITY = listOf(0f to 0f, 1f to 1f)
    /** The neutral HSL curve: a flat line at one half (no change). */
    val FLAT = listOf(0f to .5f, 1f to .5f)

    fun isFlat(points: List<Pair<Float, Float>>) =
        points.size == 2 && points[0] == (0f to .5f) && points[1] == (1f to .5f)

    fun isIdentity(points: List<Pair<Float, Float>>) =
        points.size == 2 && points[0] == (0f to 0f) && points[1] == (1f to 1f)

    fun bake(points: List<Pair<Float, Float>>): FloatArray {
        val p = points.sortedBy { it.first }
        require(p.size >= 2) { "A curve needs at least two points." }
        val n = p.size
        val h = FloatArray(n - 1) { p[it + 1].first - p[it].first }
        require(h.all { it > 1e-4f }) { "Curve points are too close." }
        val d = FloatArray(n - 1) { (p[it + 1].second - p[it].second) / h[it] }
        val m = FloatArray(n)
        m[0] = d[0]; m[n - 1] = d[n - 2]
        for (i in 1 until n - 1) m[i] = if (d[i - 1] * d[i] <= 0f) 0f else (d[i - 1] + d[i]) / 2f
        for (i in 0 until n - 1) {
            if (d[i] == 0f) { m[i] = 0f; m[i + 1] = 0f; continue }
            val a = m[i] / d[i]; val b = m[i + 1] / d[i]
            val s = a * a + b * b
            if (s > 9f) { val t = 3f / kotlin.math.sqrt(s); m[i] = t * a * d[i]; m[i + 1] = t * b * d[i] }
        }
        return FloatArray(256) { idx ->
            val x = idx / 255f
            var seg = 0
            while (seg < n - 2 && x > p[seg + 1].first) seg++
            val x0 = p[seg].first
            if (x <= p[0].first) p[0].second.coerceIn(0f, 1f)
            else if (x >= p[n - 1].first) p[n - 1].second.coerceIn(0f, 1f)
            else {
                val t = (x - x0) / h[seg]; val t2 = t * t; val t3 = t2 * t
                (( 2 * t3 - 3 * t2 + 1) * p[seg].second + (t3 - 2 * t2 + t) * h[seg] * m[seg] +
                    (-2 * t3 + 3 * t2) * p[seg + 1].second + (t3 - t2) * h[seg] * m[seg + 1]).coerceIn(0f, 1f)
            }
        }
    }

    fun lookup(table: FloatArray, v: Float): Float {
        val f = v.coerceIn(0f, 1f) * 255f
        val i = min(f.toInt(), 254)
        return table[i] + (table[i + 1] - table[i]) * (f - i)
    }
}

/**
 * Professional grade for one clip, evaluated per pixel and baked into one 3D LUT.
 * Preview and export share the same table, so they cannot disagree.
 * Wheels are [r, g, b, master] offsets in -1..1; everything is neutral at zero.
 */
data class ClipGrade(
    val lift: List<Float> = ZERO4, val gamma: List<Float> = ZERO4, val gain: List<Float> = ZERO4,
    val shadows: Float = 0f, val highlights: Float = 0f, val tint: Float = 0f, val vibrance: Float = 0f,
    val master: List<Pair<Float, Float>> = CurveTable.IDENTITY, val red: List<Pair<Float, Float>> = CurveTable.IDENTITY,
    val green: List<Pair<Float, Float>> = CurveTable.IDENTITY, val blue: List<Pair<Float, Float>> = CurveTable.IDENTITY,
    val lutPath: String? = null, val lutIntensity: Float = 1f,
    /** HSL curves: y = 0.5 leaves the colour alone. Hue curves wrap around, so both ends share one value. */
    val hueSat: List<Pair<Float, Float>> = CurveTable.FLAT, val hueHue: List<Pair<Float, Float>> = CurveTable.FLAT,
    val hueLum: List<Pair<Float, Float>> = CurveTable.FLAT, val lumSat: List<Pair<Float, Float>> = CurveTable.FLAT,
) {
    init {
        require(listOf(lift, gamma, gain).all { it.size == 4 && it.all { v -> v.isFinite() && v in -1f..1f } }) { "Invalid color wheels." }
        require(listOf(shadows, highlights, tint, vibrance).all { it.isFinite() && it in -1f..1f }) { "Invalid grade." }
        require(lutIntensity.isFinite() && lutIntensity in 0f..1f) { "Invalid LUT intensity." }
        listOf(master, red, green, blue, hueSat, hueHue, hueLum, lumSat).forEach { c ->
            require(c.size in 2..16 && c.all { it.first in 0f..1f && it.second in 0f..1f }) { "Invalid curve." }
        }
    }

    val isEmpty: Boolean get() = this == ClipGrade()
    private val curves = listOf(master, red, green, blue).map { if (CurveTable.isIdentity(it)) null else CurveTable.bake(it) }
    private val hsl = listOf(hueSat, hueHue, hueLum, lumSat).mapIndexed { i, curve ->
        if (CurveTable.isFlat(curve)) null else {
            // Hue wraps around the colour wheel, so the two ends must meet.
            val pts = if (i < 3) curve.sortedBy { it.first }.let { sorted -> sorted.dropLast(1) + (sorted.last().first to sorted.first().second) } else curve
            CurveTable.bake(pts)
        }
    }
    private val lut: CubeLut? by lazy { lutPath?.let { CubeLut.parse(File(it).readText()) } }

    private fun lum(r: Float, g: Float, b: Float) = .2126f * r + .7152f * g + .0722f * b

    /** One pixel, 0..1 in and out. */
    fun apply(r0: Float, g0: Float, b0: Float): FloatArray {
        val c = floatArrayOf(r0, g0, b0)
        if (shadows != 0f || highlights != 0f) {
            val l = lum(c[0], c[1], c[2])
            val d = shadows * .3f * (1f - l) * (1f - l) + highlights * .3f * l * l
            for (i in 0..2) c[i] += d
        }
        for (i in 0..2) {
            val lf = (lift[i] + lift[3]) * .5f
            val gn = 1f + gain[i] + gain[3]
            val ex = 2f.pow(-(gamma[i] + gamma[3]))
            val v = max(0f, c[i].coerceIn(0f, 1f) * gn + lf * (1f - c[i].coerceIn(0f, 1f)))
            c[i] = v.pow(ex)
        }
        if (tint != 0f) { c[1] -= tint * .1f; c[0] += tint * .05f; c[2] += tint * .05f }
        if (vibrance != 0f) {
            val l = lum(c[0], c[1], c[2])
            val sat = (max(c[0], max(c[1], c[2])) - min(c[0], min(c[1], c[2]))).coerceIn(0f, 1f)
            val k = 1f + vibrance * (1f - sat)
            for (i in 0..2) c[i] = l + (c[i] - l) * k
        }
        for (i in 0..2) c[i] = c[i].coerceIn(0f, 1f)
        curves[0]?.let { t -> for (i in 0..2) c[i] = CurveTable.lookup(t, c[i]) }
        for (i in 0..2) curves[i + 1]?.let { c[i] = CurveTable.lookup(it, c[i]) }
        if (hsl.any { it != null }) applyHsl(c)
        lut?.let { l ->
            val o = l.sample(c[0], c[1], c[2])
            for (i in 0..2) c[i] += (o[i] - c[i]) * lutIntensity
        }
        return floatArrayOf(c[0].coerceIn(0f, 1f), c[1].coerceIn(0f, 1f), c[2].coerceIn(0f, 1f))
    }

    /** Hue vs Sat / Hue / Lum and Lum vs Sat, done in HSL and written back to [c]. Greys are left alone. */
    private fun applyHsl(c: FloatArray) {
        val hsl3 = Hsl.fromRgb(c[0], c[1], c[2]) ?: return
        var h = hsl3[0]; var s = hsl3[1]; var l = hsl3[2]
        val lum0 = l
        hsl[0]?.let { s *= 2f * CurveTable.lookup(it, h) }
        hsl[3]?.let { s *= 2f * CurveTable.lookup(it, lum0) }
        hsl[1]?.let { h += (CurveTable.lookup(it, hsl3[0]) - .5f) * .5f }
        hsl[2]?.let { l += (CurveTable.lookup(it, hsl3[0]) - .5f) * .5f * hsl3[1] }
        h -= kotlin.math.floor(h)
        val out = Hsl.toRgb(h, s.coerceIn(0f, 1f), l.coerceIn(0f, 1f))
        c[0] = out[0]; c[1] = out[1]; c[2] = out[2]
    }

    /** cube[r][g][b] as ARGB ints, for SingleColorLut.createFromCube. */
    fun cube(size: Int = 33): Array<Array<IntArray>> {
        require(size in 2..65)
        val step = 1f / (size - 1)
        fun byte(v: Float) = (v.coerceIn(0f, 1f) * 255f + .5f).toInt()
        return Array(size) { ri -> Array(size) { gi -> IntArray(size) { bi ->
            val o = apply(ri * step, gi * step, bi * step)
            (0xFF shl 24) or (byte(o[0]) shl 16) or (byte(o[1]) shl 8) or byte(o[2])
        } } }
    }

    companion object {
        val ZERO4 = listOf(0f, 0f, 0f, 0f)
        @Suppress("UNCHECKED_CAST")
        fun fromMap(m: Map<String, Any?>?, resolve: (String) -> String = { it }): ClipGrade {
            if (m == null) return ClipGrade()
            fun f(k: String) = (m[k] as? Number)?.toFloat() ?: 0f
            fun w(k: String) = (m[k] as? List<Number>)?.map { it.toFloat() } ?: ZERO4
            fun cv(k: String): List<Pair<Float, Float>> = (m[k] as? List<List<Number>>)
                ?.map { it[0].toFloat() to it[1].toFloat() } ?: CurveTable.IDENTITY
            fun hc(k: String): List<Pair<Float, Float>> = if (m[k] == null) CurveTable.FLAT else cv(k)
            return ClipGrade(w("lift"), w("gamma"), w("gain"), f("shadows"), f("highlights"), f("tint"), f("vibrance"),
                cv("master"), cv("red"), cv("green"), cv("blue"),
                (m["lut"] as? String)?.let(resolve), (m["lutIntensity"] as? Number)?.toFloat() ?: 1f,
                hc("hueSat"), hc("hueHue"), hc("hueLum"), hc("lumSat"))
        }
    }
}

/** RGB <-> HSL, all 0..1; hue is a fraction of a turn. */
object Hsl {
    /** Null for a grey (no hue to speak of). */
    fun fromRgb(r: Float, g: Float, b: Float): FloatArray? {
        val mx = max(r, max(g, b)); val mn = min(r, min(g, b))
        val d = mx - mn
        if (d < 1e-5f) return null
        val l = (mx + mn) / 2f
        val s = if (l > .5f) d / (2f - mx - mn) else d / (mx + mn)
        val h = when (mx) {
            r -> ((g - b) / d + (if (g < b) 6f else 0f))
            g -> (b - r) / d + 2f
            else -> (r - g) / d + 4f
        } / 6f
        return floatArrayOf(h, s, l)
    }

    fun toRgb(h: Float, s: Float, l: Float): FloatArray {
        if (s <= 0f) return floatArrayOf(l, l, l)
        val q = if (l < .5f) l * (1f + s) else l + s - l * s
        val p = 2f * l - q
        fun channel(t0: Float): Float {
            var t = t0
            if (t < 0f) t += 1f
            if (t > 1f) t -= 1f
            return when {
                t < 1f / 6f -> p + (q - p) * 6f * t
                t < .5f -> q
                t < 2f / 3f -> p + (q - p) * (2f / 3f - t) * 6f
                else -> p
            }
        }
        return floatArrayOf(channel(h + 1f / 3f), channel(h), channel(h - 1f / 3f))
    }
}
