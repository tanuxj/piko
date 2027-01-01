package app.piko.piko

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import kotlin.math.PI
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * Letters [start] until [end] of a title (UTF-16 indexes into the typed text) with their own colour, weight, slant,
 * underline and size. Native twin of `TextRun` in lib/domain/title_style.dart.
 */
data class TextRun(
    val start: Int, val end: Int, val argb: Int? = null, val weight: Int? = null,
    val italic: Boolean = false, val underline: Boolean = false, val scale: Float = 1f,
) {
    init {
        require(start >= 0 && end > start) { "Invalid text run." }
        require(weight == null || (weight in 100..900 && weight % 100 == 0)) { "Invalid text run weight." }
        require(scale.isFinite() && scale in MIN_SCALE..MAX_SCALE) { "Invalid text run size." }
    }

    companion object {
        const val MAX = 32
        const val MIN_SCALE = 0.5f
        const val MAX_SCALE = 2f

        /** Reads `[{s, e, c?, w?, i?, u?, z?}]`: sorted, not overlapping, inside [textLength]. */
        fun listFrom(value: Any?, textLength: Int): List<TextRun> {
            val list = value as? List<*> ?: return emptyList()
            require(list.size <= MAX) { "Too many text runs." }
            val runs = list.map { raw ->
                val m = raw as? Map<*, *> ?: throw IllegalArgumentException("Invalid text run.")
                fun num(k: String) = m[k] as? Number
                val argb = num("c")?.toLong()
                require(argb == null || argb in 0..0xFFFFFFFFL) { "Invalid text run colour." }
                TextRun(
                    (num("s") ?: throw IllegalArgumentException("Invalid text run.")).toInt(),
                    (num("e") ?: throw IllegalArgumentException("Invalid text run.")).toInt(),
                    argb?.toInt(), num("w")?.toInt(), m["i"] == true, m["u"] == true, num("z")?.toFloat() ?: 1f,
                )
            }
            var last = 0
            for (r in runs) {
                require(r.start >= last && r.end <= textLength) { "Text runs must be in order, apart and inside the text." }
                last = r.end
            }
            return runs
        }
    }
}

/**
 * Where each letter of the typed text ended up after wrapping: wrapping turns a space into a line break, drops extra
 * spaces at a break and may break inside a long word. Entry [i] is the wrapped index of typed letter [i]; the last
 * entry is the wrapped length.
 */
object TitleIndexMap {
    fun of(text: String, wrapped: String): IntArray {
        val map = IntArray(text.length + 1)
        var i = 0; var j = 0
        while (i < text.length) {
            val c = text[i]
            when {
                j < wrapped.length && wrapped[j] == c -> { map[i++] = j++ }
                c == ' ' && j < wrapped.length && wrapped[j] == '\n' -> { map[i++] = j++ }
                c.isWhitespace() -> { map[i++] = j.coerceAtMost(wrapped.length) }
                j < wrapped.length && wrapped[j] == '\n' -> j++
                else -> { map[i++] = j.coerceAtMost(wrapped.length) } // should not happen; keep the map monotonic
            }
        }
        map[text.length] = wrapped.length
        return map
    }
}

/**
 * Bends a title onto an arc: [curve] 1 is a half circle arching up, -1 a half circle bowing down, 0 straight.
 * The straight title picture is warped through a mesh, so outlines, glow, boxes and per-letter styles bend with it.
 */
object TitleCurve {
    const val ROWS = 6

    /** Columns of the mesh for a picture [width] wide. */
    fun columns(width: Int): Int = (width / 8).coerceIn(8, 96)

    /** Radius of the arc the text's middle line follows. Never tighter than the block's height allows, so it cannot fold. */
    fun radius(width: Int, height: Int, curve: Float): Float =
        max(width / (min(1f, kotlin.math.abs(curve)) * PI.toFloat()), height * 0.6f)

    /**
     * Mesh points (x, y pairs, row by row, (cols+1)*(rows+1) of them) for a [width] x [height] picture, moved so the
     * smallest x and y are [pad]. Returns the points and the picture size that holds them.
     */
    fun mesh(width: Int, height: Int, curve: Float, cols: Int = columns(width), rows: Int = ROWS, pad: Float = 1f): Triple<FloatArray, Int, Int> {
        require(width > 0 && height > 0 && curve.isFinite() && curve != 0f && cols > 0 && rows > 0)
        val r0 = radius(width, height, curve)
        val up = curve > 0f
        val verts = FloatArray((cols + 1) * (rows + 1) * 2)
        var k = 0
        for (row in 0..rows) {
            val y = height * row / rows.toFloat()
            for (col in 0..cols) {
                val x = width * col / cols.toFloat()
                val theta = (x - width / 2f) / r0
                if (up) {
                    val r = r0 + (height / 2f - y)
                    verts[k++] = r * sin(theta); verts[k++] = -r * cos(theta)
                } else {
                    val r = r0 - (height / 2f - y)
                    verts[k++] = r * sin(theta); verts[k++] = r * cos(theta)
                }
            }
        }
        var minX = Float.MAX_VALUE; var minY = Float.MAX_VALUE; var maxX = -Float.MAX_VALUE; var maxY = -Float.MAX_VALUE
        for (i in verts.indices step 2) {
            minX = min(minX, verts[i]); maxX = max(maxX, verts[i])
            minY = min(minY, verts[i + 1]); maxY = max(maxY, verts[i + 1])
        }
        for (i in verts.indices step 2) { verts[i] += pad - minX; verts[i + 1] += pad - minY }
        val w = ceil(maxX - minX + 2 * pad).toInt().coerceIn(1, MAX_SIDE)
        val h = ceil(maxY - minY + 2 * pad).toInt().coerceIn(1, MAX_SIDE)
        return Triple(verts, w, h)
    }

    const val MAX_SIDE = 4096

    fun bend(straight: Bitmap, curve: Float): Bitmap {
        if (curve == 0f) return straight
        val cols = columns(straight.width)
        val (verts, w, h) = mesh(straight.width, straight.height, curve, cols)
        val out = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        Canvas(out).drawBitmapMesh(straight, cols, ROWS, verts, 0, null, 0, Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG))
        return out
    }
}
