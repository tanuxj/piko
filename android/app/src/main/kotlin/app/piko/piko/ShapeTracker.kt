package app.piko.piko

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.ceil
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Follows how a box grows, shrinks and turns. Four smaller patches inside it (one per quarter) are cut
 * once from the first frame. Each frame every patch is turned and sized by the current estimate and
 * searched for around where it should be (normalised cross-correlation, with a sub-pixel peak), so the
 * match is not pulled by what it has become; then a similarity (move, scale, turn) is fitted to where
 * they were found. The work is done on a smaller copy of the frame, so each patch is at most about
 * [SIDE] pixels whatever the box's size. Patches that were not found, that disagree with the others or that would make the
 * size or turn jump are left out (the largest group that agrees wins) and are put back where the fit
 * says they are. With fewer than two left the last size and turn stay.
 */
class ShapeTracker(
    private val fullW: Int,
    private val fullH: Int,
    first: ByteArray,
    centreX: Float,
    centreY: Float,
    boxW: Float,
    boxH: Float,
) {
    /** Shrink factor: full-size pixels per working pixel. */
    private val f = max(1, ceil(max(boxW, boxH) * .5f / SIDE).toInt())
    private val w = fullW / f
    private val h = fullH / f
    private val first = shrink(first)
    private val pw = (boxW * .5f / f).toInt().coerceIn(MotionTracker.MIN_SIDE, max(MotionTracker.MIN_SIDE, w / 4))
    private val ph = (boxH * .5f / f).toInt().coerceIn(MotionTracker.MIN_SIDE, max(MotionTracker.MIN_SIDE, h / 4))
    private val start: List<Pair<Float, Float>> = CORNERS.map { (sx, sy) ->
        ((centreX + sx * boxW * .25f) / f).coerceIn(pw / 2f, w - pw / 2f) to ((centreY + sy * boxH * .25f) / f).coerceIn(ph / 2f, h - ph / 2f)
    }
    private val at = start.toMutableList()
    private val centre0 = centreX / f to centreY / f
    private val size = max(boxW, boxH) / f
    private val reach = max(6, (max(pw, ph) * .4f).toInt())

    init {
        require(fullW >= 2 * MotionTracker.MIN_SIDE && fullH >= 2 * MotionTracker.MIN_SIDE && first.size == fullW * fullH) {
            "A frame is the wrong size."
        }
    }

    /** [frame] averaged over [f] x [f] blocks. */
    private fun shrink(frame: ByteArray): ByteArray {
        if (f == 1) return frame.copyOf()
        val out = ByteArray(w * h)
        val n = f * f
        for (j in 0 until h) for (i in 0 until w) {
            var sum = 0
            for (b in 0 until f) {
                val row = (j * f + b) * fullW + i * f
                for (a in 0 until f) sum += frame[row + a].toInt() and 0xFF
            }
            out[j * w + i] = (sum / n).toByte()
        }
        return out
    }

    /** Size now against the first frame (1 = the same). */
    var scale = 1f
        private set

    /** Clockwise turn since the first frame, in degrees; not wrapped, so whole spins keep counting. */
    var rotation = 0f
        private set

    /**
     * Where the box's centre is now (full-size pixels): the same spot of the thing, carried by the fitted
     * move, size and turn. Unlike a plain patch tracker it does not slide off a thing that spins.
     */
    var x = centreX
        private set
    var y = centreY
        private set

    /** Whether the last [step] found enough of the thing to refit; when not, nothing above changed. */
    var found = true
        private set

    /** Patch [i] as it should look now: the first frame around its start, turned and sized like the box. */
    private fun template(i: Int): FloatArray {
        val rad = rotation * PI / 180
        val c = kotlin.math.cos(rad).toFloat() / scale
        val s = kotlin.math.sin(rad).toFloat() / scale
        val (sx, sy) = start[i]
        val out = FloatArray(pw * ph)
        for (j in 0 until ph) for (k in 0 until pw) {
            val u = k + .5f - pw / 2f
            val v = j + .5f - ph / 2f
            // Back to the first frame: undo the turn (y down, clockwise) and the size.
            out[j * pw + k] = sample(first, sx + u * c + v * s - .5f, sy - u * s + v * c - .5f)
        }
        return MotionTracker.normalised(out)
    }

    private fun sample(img: ByteArray, x: Float, y: Float): Float {
        val cx = x.coerceIn(0f, w - 1.001f)
        val cy = y.coerceIn(0f, h - 1.001f)
        val i = cx.toInt(); val j = cy.toInt()
        val fx = cx - i; val fy = cy - j
        fun v(a: Int, b: Int) = (img[b * w + a].toInt() and 0xFF).toFloat()
        val top = v(i, j) + (v(i + 1, j) - v(i, j)) * fx
        val bottom = v(i, j + 1) + (v(i + 1, j + 1) - v(i, j + 1)) * fx
        return top + (bottom - top) * fy
    }

    /** Where patch [i] is in [frame] near its last place, and how sure (null when not found). */
    private fun find(i: Int, frame: ByteArray): Pair<Pair<Float, Float>, Float>? {
        val t = template(i)
        val (px, py) = at[i]
        val l0 = (px - pw / 2f).roundToInt()
        val t0 = (py - ph / 2f).roundToInt()
        val side = 2 * reach + 1
        val scores = FloatArray(side * side) { -2f }
        var best = -2f
        var bl = 0
        var bt = 0
        for (dt in -reach..reach) for (dl in -reach..reach) {
            val l = l0 + dl
            val tp = t0 + dt
            if (l < 0 || tp < 0 || l > w - pw || tp > h - ph) continue
            val sc = MotionTracker.score(frame, w, l, tp, t, pw, ph)
            scores[(dt + reach) * side + dl + reach] = sc
            if (sc > best) { best = sc; bl = dl; bt = dt }
        }
        if (best < MotionTracker.LOST_SCORE) return null
        // Sub-pixel: a parabola through the peak and its neighbours on each axis.
        fun peak(a: Float, b: Float, c: Float): Float {
            if (a < -1.5f || c < -1.5f) return 0f
            val d = a - 2 * b + c
            return if (d >= -1e-6f) 0f else (.5f * (a - c) / d).coerceIn(-.5f, .5f)
        }
        fun s(dl: Int, dt: Int) = if (abs(dl) > reach || abs(dt) > reach) -2f else scores[(dt + reach) * side + dl + reach]
        val ox = peak(s(bl - 1, bt), best, s(bl + 1, bt))
        val oy = peak(s(bl, bt - 1), best, s(bl, bt + 1))
        return ((l0 + bl + ox + pw / 2f) to (t0 + bt + oy + ph / 2f)) to best
    }

    /**
     * Finds every patch in [frame] and refits the size and turn. [moveX], [moveY] (full-size pixels) say how
     * far the object is thought to have moved since the last frame, so the search starts there.
     */
    fun step(frame: ByteArray, moveX: Float = 0f, moveY: Float = 0f) {
        require(frame.size == fullW * fullH) { "A frame is the wrong size." }
        val small = shrink(frame)
        val seen = ArrayList<Int>(4)
        for (i in start.indices) {
            at[i] = (at[i].first + moveX / f).coerceIn(pw / 2f, w - pw / 2f) to (at[i].second + moveY / f).coerceIn(ph / 2f, h - ph / 2f)
            val found = find(i, small) ?: continue
            at[i] = found.first
            seen.add(i)
        }
        val now = at.toList()
        val best = choose(seen, start, now, size * OUTLIER_SHARE, scale, rotation)
        found = best != null
        if (best == null) return
        val (group, fit) = best
        scale = fit.first.coerceIn(MIN_SCALE, MAX_SCALE)
        rotation = unwrap(fit.second, rotation)
        // Where the fit takes a point of the first frame (working pixels).
        val fx = group.map { start[it].first }.average(); val fy = group.map { start[it].second }.average()
        val tx = group.map { now[it].first }.average(); val ty = group.map { now[it].second }.average()
        val rad = fit.second * PI / 180
        val c = fit.first * kotlin.math.cos(rad); val s = fit.first * kotlin.math.sin(rad)
        fun carried(p: Pair<Float, Float>): Pair<Float, Float> {
            val ax = p.first - fx; val ay = p.second - fy
            return (tx + c * ax - s * ay).toFloat() to (ty + s * ax + c * ay).toFloat()
        }
        // Patches outside the group are put back where the fit says they are.
        for (i in start.indices) if (i !in group) at[i] = carried(start[i])
        val (cx, cy) = carried(centre0)
        x = cx * f
        y = cy * f
    }

    companion object {
        /** Longest side of a patch in working pixels; bigger boxes are followed on a smaller frame. */
        const val SIDE = 32

        /** Quarter centres, as signs of half the box's half size. */
        private val CORNERS = listOf(-1f to -1f, 1f to -1f, -1f to 1f, 1f to 1f)
        const val MIN_SCALE = .2f
        const val MAX_SCALE = 5f

        /** A patch further than this share of the box from where the fit puts it is dropped. */
        const val OUTLIER_SHARE = .2f

        /**
         * The least-squares similarity taking [from] to [to] (pixels, y down): its scale and its
         * clockwise turn in degrees. Null with fewer than two points or when they all coincide.
         */
        fun fit(from: List<Pair<Float, Float>>, to: List<Pair<Float, Float>>): Pair<Float, Float>? {
            require(from.size == to.size)
            if (from.size < 2) return null
            val fx = from.map { it.first }.average(); val fy = from.map { it.second }.average()
            val tx = to.map { it.first }.average(); val ty = to.map { it.second }.average()
            var dot = 0.0
            var cross = 0.0
            var norm = 0.0
            for (i in from.indices) {
                val ax = from[i].first - fx; val ay = from[i].second - fy
                val bx = to[i].first - tx; val by = to[i].second - ty
                dot += ax * bx + ay * by
                cross += ax * by - ay * bx
                norm += ax * ax + ay * ay
            }
            if (norm < 1e-6) return null
            val c = dot / norm
            val s = cross / norm
            // With y pointing down, a positive angle here turns clockwise on screen.
            return hypot(c, s).toFloat() to (atan2(s, c) * 180 / PI).toFloat()
        }

        /** How far each point of [to] is from where the similarity [f] (about the centroids) puts [from]. */
        private fun residuals(from: List<Pair<Float, Float>>, to: List<Pair<Float, Float>>, f: Pair<Float, Float>): List<Float> {
            val fx = from.map { it.first }.average(); val fy = from.map { it.second }.average()
            val tx = to.map { it.first }.average(); val ty = to.map { it.second }.average()
            val rad = f.second * PI / 180
            val c = f.first * kotlin.math.cos(rad); val s = f.first * kotlin.math.sin(rad)
            return from.indices.map { i ->
                val ax = from[i].first - fx; val ay = from[i].second - fy
                val px = tx + c * ax - s * ay; val py = ty + s * ax + c * ay
                hypot(px - to[i].first, py - to[i].second).toFloat()
            }
        }

        /** Largest change of size (as a factor) and of turn (degrees) believed between two frames. */
        const val MAX_STEP_SCALE = 1.1f
        const val MAX_STEP_TURN = 10f

        /** [turn] moved by whole turns to be within half a turn of [last], so spins keep counting. */
        fun unwrap(turn: Float, last: Float): Float {
            var t = turn
            while (t - last > 180f) t -= 360f
            while (t - last < -180f) t += 360f
            return t
        }

        /**
         * The points of [seen] to trust and their fit: the largest group (at least two) whose fit misses
         * none of its points by more than [tolerance] and changes the size and turn from [lastScale] and
         * [lastTurn] by no more than [MAX_STEP_SCALE] and [MAX_STEP_TURN]; among equals, the smallest change.
         */
        fun choose(
            seen: List<Int>, start: List<Pair<Float, Float>>, now: List<Pair<Float, Float>>,
            tolerance: Float, lastScale: Float, lastTurn: Float,
        ): Pair<List<Int>, Pair<Float, Float>>? {
            val groups = (1 until (1 shl seen.size)).map { mask -> seen.filterIndexed { i, _ -> mask and (1 shl i) != 0 } }
                .filter { it.size >= 2 }
                .sortedByDescending { it.size }
            var best: Pair<List<Int>, Pair<Float, Float>>? = null
            var bestChange = Float.MAX_VALUE
            for (g in groups) {
                if (best != null && g.size < best.first.size) break
                val from = g.map { start[it] }
                val to = g.map { now[it] }
                val f = fit(from, to) ?: continue
                if (residuals(from, to, f).any { it > tolerance }) continue
                val grow = max(f.first / lastScale, lastScale / f.first)
                val turn = abs(unwrap(f.second, lastTurn) - lastTurn)
                if (grow > MAX_STEP_SCALE || turn > MAX_STEP_TURN) continue
                val change = (grow - 1) * 100 + turn
                if (change < bestChange) { best = g to f; bestChange = change }
            }
            return best
        }
    }
}
