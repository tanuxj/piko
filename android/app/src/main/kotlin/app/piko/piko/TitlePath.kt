package app.piko.piko

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import kotlin.math.ceil
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

/**
 * Runs a title along a drawn path. The path is a few points on the frame (0..1 across, y down) that a smooth
 * curve passes through; the straight title picture is warped along it through a mesh, like [TitleCurve], so
 * outlines, glow, boxes and per-letter styles follow it too. The text sits in the middle of the path and is
 * shrunk to fit a path shorter than it. The bent picture spans the path's box plus half the text's height on
 * every side, so its middle is the middle of the path's box (what the editor uses to place it).
 */
object TitlePath {
    const val ROWS = 6
    const val MIN_POINTS = 2
    const val MAX_POINTS = 48

    /** Pieces each stretch between two points is cut into when the curve is drawn. */
    const val STEPS = 10

    /** True when [path] (x, y pairs) can be drawn: 2 to [MAX_POINTS] points on the frame. */
    fun valid(path: List<Float>): Boolean =
        path.size % 2 == 0 && path.size / 2 in MIN_POINTS..MAX_POINTS && path.all { it.isFinite() && it in 0f..1f }

    /**
     * The smooth curve through [path] on a [frameW] x [frameH] picture, as pixels: a Catmull-Rom spline (the
     * ends repeat, so it starts and stops on the first and last points). Same maths as `titlePathCurve` in Dart.
     */
    fun curve(path: List<Float>, frameW: Int, frameH: Int): List<Pair<Float, Float>> {
        val pts = (path.indices step 2).map { path[it] * frameW to path[it + 1] * frameH }
        if (pts.size < 2) return pts
        val out = ArrayList<Pair<Float, Float>>((pts.size - 1) * STEPS + 1)
        for (i in 0 until pts.size - 1) {
            val p0 = pts[max(0, i - 1)]; val p1 = pts[i]; val p2 = pts[i + 1]; val p3 = pts[min(pts.size - 1, i + 2)]
            for (s in 0 until STEPS) {
                val t = s / STEPS.toFloat()
                out.add(catmull(p0.first, p1.first, p2.first, p3.first, t) to catmull(p0.second, p1.second, p2.second, p3.second, t))
            }
        }
        out.add(pts.last())
        return out
    }

    private fun catmull(a: Float, b: Float, c: Float, d: Float, t: Float): Float {
        val t2 = t * t
        val t3 = t2 * t
        return .5f * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t2 + (3 * b - a - 3 * c + d) * t3)
    }

    /** A polyline walked by distance: where it is, and which way it heads, [s] pixels along. */
    class Walk(private val pts: List<Pair<Float, Float>>) {
        private val at = FloatArray(pts.size)
        val length: Float

        init {
            for (i in 1 until pts.size) at[i] = at[i - 1] + hypot(pts[i].first - pts[i - 1].first, pts[i].second - pts[i - 1].second)
            length = if (pts.isEmpty()) 0f else at.last()
        }

        fun point(s: Float): Pair<Float, Float> {
            if (pts.size < 2) return pts.firstOrNull() ?: (0f to 0f)
            val d = s.coerceIn(0f, length)
            var i = 1
            while (i < pts.size - 1 && at[i] < d) i++
            val span = at[i] - at[i - 1]
            val f = if (span <= 0f) 0f else (d - at[i - 1]) / span
            return pts[i - 1].first + (pts[i].first - pts[i - 1].first) * f to pts[i - 1].second + (pts[i].second - pts[i - 1].second) * f
        }

        /** Unit heading at [s], from a little before to a little after, so corners of the polyline are softened. */
        fun heading(s: Float, reach: Float): Pair<Float, Float> {
            val a = point(s - reach)
            val b = point(s + reach)
            val dx = b.first - a.first
            val dy = b.second - a.second
            val n = hypot(dx, dy)
            return if (n < 1e-4f) 1f to 0f else dx / n to dy / n
        }
    }

    /**
     * Mesh points (x, y pairs, row by row, (cols+1)*(rows+1) of them) for a [width] x [height] title picture run
     * along [path] on a [frameW] x [frameH] frame, moved into a picture of the returned size. Null when the path
     * is too short to carry anything.
     */
    fun mesh(width: Int, height: Int, path: List<Float>, frameW: Int, frameH: Int,
             cols: Int = TitleCurve.columns(width), rows: Int = ROWS): Triple<FloatArray, Int, Int>? {
        require(width > 0 && height > 0 && frameW > 0 && frameH > 0 && cols > 0 && rows > 0 && valid(path))
        val line = curve(path, frameW, frameH)
        val walk = Walk(line)
        if (walk.length < 2f) return null
        // A path shorter than the text shrinks the whole text (its height too), so letters keep their shape.
        val k = min(1f, walk.length / width)
        val start = (walk.length - width * k) / 2f
        val reach = max(1f, height * k * .25f)
        var minX = Float.MAX_VALUE; var minY = Float.MAX_VALUE; var maxX = -Float.MAX_VALUE; var maxY = -Float.MAX_VALUE
        for ((x, y) in line) { minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y) }
        val pad = ceil(height * k / 2f) + 2f
        val verts = FloatArray((cols + 1) * (rows + 1) * 2)
        var i = 0
        for (row in 0..rows) {
            // Across the text: above the path for the top rows (to the left of the way it runs).
            val off = (height * row / rows.toFloat() - height / 2f) * k
            for (col in 0..cols) {
                val s = start + width * col / cols.toFloat() * k
                val (px, py) = walk.point(s)
                val (tx, ty) = walk.heading(s, reach)
                verts[i++] = px - ty * off - minX + pad
                verts[i++] = py + tx * off - minY + pad
            }
        }
        val w = ceil(maxX - minX + 2 * pad).toInt().coerceIn(1, TitleCurve.MAX_SIDE)
        val h = ceil(maxY - minY + 2 * pad).toInt().coerceIn(1, TitleCurve.MAX_SIDE)
        return Triple(verts, w, h)
    }

    /** [straight] run along [path] on a [frameW] x [frameH] frame; the straight picture when the path is too short. */
    fun bend(straight: Bitmap, path: List<Float>, frameW: Int, frameH: Int): Bitmap {
        val cols = TitleCurve.columns(straight.width)
        val (verts, w, h) = mesh(straight.width, straight.height, path, frameW, frameH, cols) ?: return straight
        val out = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        Canvas(out).drawBitmapMesh(straight, cols, ROWS, verts, 0, null, 0, Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG))
        return out
    }
}
