package app.piko.piko

import android.content.Context
import android.graphics.Matrix
import android.net.Uri
import androidx.media3.common.MediaItem
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.MatrixTransformation
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * How the whole picture moved from one frame to the next, about the frame's centre, in pixels with y down:
 * a point p of the earlier frame is at R(turn)·p + (dx, dy) in the later one. [turn] is in degrees,
 * clockwise on screen.
 */
data class FrameMove(val dx: Double, val dy: Double, val turn: Double) {
    companion object { val STILL = FrameMove(0.0, 0.0, 0.0) }
}

/**
 * Measures [FrameMove]s between frames of one size ([w] x [h] brightness, top row first). A grid of
 * patches is found again in the next frame (on a half-size copy over the whole reach, then on the full
 * picture to a fraction of a pixel) and one shift-and-turn is fitted to them, leaving out patches that
 * disagree (something moving in the scene) and flat ones (sky, walls) that can't be placed.
 */
class GlobalMotion(private val w: Int, private val h: Int) {
    private val hw = w / 2
    private val hh = h / 2
    private val centres: List<Pair<Int, Int>>

    init {
        require(w >= MIN_SIDE && h >= MIN_SIDE) { "The picture is too small to steady." }
        val margin = REACH + PATCH / 2 + 2
        centres = buildList {
            for (j in 0 until ROWS) for (i in 0 until COLS) {
                add((margin + (w - 2 * margin) * (i + .5) / COLS).roundToInt() to (margin + (h - 2 * margin) * (j + .5) / ROWS).roundToInt())
            }
        }
    }

    /** The move from [prev] to [cur], or null when too few patches could be placed. */
    fun estimate(prev: ByteArray, cur: ByteArray): FrameMove? {
        val prevHalf = half(prev)
        val curHalf = half(cur)
        val hp = PATCH / 2
        val hr = REACH / 2
        val from = ArrayList<Pair<Double, Double>>()
        val to = ArrayList<Pair<Double, Double>>()
        for ((cx, cy) in centres) {
            // Coarse: the half-size patch over the whole reach.
            val hl = cx / 2 - hp / 2
            val ht = cy / 2 - hp / 2
            val raw = MotionTracker.cut(prevHalf, hw, hl, ht, hp, hp)
            if (spread(raw) < MIN_SPREAD) continue
            val coarse = MotionTracker.normalised(raw)
            var best = -2f
            var bx = 0
            var by = 0
            for (oy in -hr..hr) for (ox in -hr..hr) {
                val l = hl + ox
                val t = ht + oy
                if (l < 0 || t < 0 || l + hp > hw || t + hp > hh) continue
                val s = MotionTracker.score(curHalf, hw, l, t, coarse, hp, hp)
                if (s > best) { best = s; bx = ox; by = oy }
            }
            if (best < COARSE_SCORE) continue
            // Fine: the full-size patch within two pixels of the coarse find, then a parabola through the peak.
            val fl = cx - PATCH / 2
            val ft = cy - PATCH / 2
            val fine = MotionTracker.normalised(MotionTracker.cut(prev, w, fl, ft, PATCH, PATCH))
            val grid = Array(5) { FloatArray(5) { NONE } }
            var top = NONE
            var fx = 0
            var fy = 0
            for (oy in -2..2) for (ox in -2..2) {
                val l = fl + 2 * bx + ox
                val t = ft + 2 * by + oy
                if (l < 0 || t < 0 || l + PATCH > w || t + PATCH > h) continue
                val s = MotionTracker.score(cur, w, l, t, fine, PATCH, PATCH)
                grid[oy + 2][ox + 2] = s
                if (s > top) { top = s; fx = ox; fy = oy }
            }
            if (top < MIN_SCORE) continue
            val sx = if (fx in -1..1) peak(grid[fy + 2][fx + 1], top, grid[fy + 2][fx + 3]) else 0.0
            val sy = if (fy in -1..1) peak(grid[fy + 1][fx + 2], top, grid[fy + 3][fx + 2]) else 0.0
            val px = cx - w / 2.0
            val py = cy - h / 2.0
            from.add(px to py)
            to.add(px + 2 * bx + fx + sx to py + 2 * by + fy + sy)
        }
        return fitMove(from, to)
    }

    private fun half(img: ByteArray): ByteArray {
        val out = ByteArray(hw * hh)
        for (j in 0 until hh) for (i in 0 until hw) {
            val a = (2 * j) * w + 2 * i
            val sum = (img[a].toInt() and 0xFF) + (img[a + 1].toInt() and 0xFF) +
                (img[a + w].toInt() and 0xFF) + (img[a + w + 1].toInt() and 0xFF)
            out[j * hw + i] = ((sum + 2) / 4).toByte()
        }
        return out
    }

    companion object {
        const val COLS = 6
        const val ROWS = 4
        /** Patch side on the full picture (half that on the coarse copy). */
        const val PATCH = 32
        /** How far a patch is looked for, in full-size pixels, each way. */
        const val REACH = 24
        const val MIN_SIDE = 2 * (REACH + PATCH / 2 + 2) + PATCH
        const val COARSE_SCORE = .6f
        const val MIN_SCORE = .8f
        /** A patch whose brightness varies less than this (standard deviation, of 255) is too flat to place. */
        const val MIN_SPREAD = 4f
        /** Fewest agreeing patches for a move to be believed. */
        const val MIN_POINTS = 4
        /** Patches within this many pixels of the fit always agree with it. */
        const val MIN_TOLERANCE = 1.0
        private const val NONE = -2f

        fun spread(p: FloatArray): Float {
            val mean = p.average()
            var sq = 0.0
            for (v in p) sq += (v - mean) * (v - mean)
            return sqrt(sq / p.size).toFloat()
        }

        /** Where the top of a parabola through three samples one step apart lies, from the middle one (-.5 .. .5). */
        fun peak(a: Float, b: Float, c: Float): Double {
            if (a <= NONE || c <= NONE) return 0.0
            val d = a - 2 * b + c
            if (d >= 0f) return 0.0
            return ((a - c) / (2 * d)).toDouble().coerceIn(-.5, .5)
        }

        /** The least-squares shift and turn taking [from] to [to] (no change of size). */
        fun rigid(from: List<Pair<Double, Double>>, to: List<Pair<Double, Double>>): FrameMove {
            val fx = from.sumOf { it.first } / from.size
            val fy = from.sumOf { it.second } / from.size
            val tx = to.sumOf { it.first } / to.size
            val ty = to.sumOf { it.second } / to.size
            var dot = 0.0
            var cross = 0.0
            for (i in from.indices) {
                val ax = from[i].first - fx
                val ay = from[i].second - fy
                val bx = to[i].first - tx
                val by = to[i].second - ty
                dot += ax * bx + ay * by
                cross += ax * by - ay * bx
            }
            val turn = if (dot == 0.0 && cross == 0.0) 0.0 else atan2(cross, dot)
            val c = cos(turn)
            val s = sin(turn)
            return FrameMove(tx - (c * fx - s * fy), ty - (s * fx + c * fy), turn * 180 / PI)
        }

        private fun miss(m: FrameMove, p: Pair<Double, Double>, q: Pair<Double, Double>): Double {
            val r = m.turn * PI / 180
            val x = cos(r) * p.first - sin(r) * p.second + m.dx
            val y = sin(r) * p.first + cos(r) * p.second + m.dy
            return hypot(x - q.first, y - q.second)
        }

        /**
         * One move for the point pairs, leaving out those that disagree: first every pair far from the
         * median shift, then, fitting again, every pair the fit misses by more than three times the
         * typical miss. Null with fewer than [MIN_POINTS] left.
         */
        fun fitMove(from: List<Pair<Double, Double>>, to: List<Pair<Double, Double>>): FrameMove? {
            require(from.size == to.size)
            if (from.size < MIN_POINTS) return null
            val sx = from.indices.map { to[it].first - from[it].first }.sorted()
            val sy = from.indices.map { to[it].second - from[it].second }.sorted()
            val mx = sx[sx.size / 2]
            val my = sy[sy.size / 2]
            // A turn moves far patches more than near ones, so the first cut allows for a few degrees.
            var keep = from.indices.filter {
                hypot(to[it].first - from[it].first - mx, to[it].second - from[it].second - my) <=
                    4.0 + .06 * hypot(from[it].first, from[it].second)
            }
            repeat(4) {
                if (keep.size < MIN_POINTS) return null
                val m = rigid(keep.map { from[it] }, keep.map { to[it] })
                val err = from.indices.map { miss(m, from[it], to[it]) }
                val typical = keep.map { err[it] }.sorted()[keep.size / 2]
                val limit = max(MIN_TOLERANCE, 3 * typical)
                val next = from.indices.filter { err[it] <= limit }
                if (next == keep) return m
                keep = next
            }
            return if (keep.size >= MIN_POINTS) rigid(keep.map { from[it] }, keep.map { to[it] }) else null
        }
    }
}

/**
 * Stabilization. The camera path (where the first frame's centre has gone and how far the picture has
 * turned, frame by frame) is smoothed, and each frame is moved and turned from where the camera was to
 * where the smoothed camera would have been. The picture is then zoomed just enough that the moving
 * edges stay outside the frame, at most [MAX_ZOOM]; where a frame would need more, its correction is
 * eased off.
 */
object Stabilizer {
    const val MAX_MS = 120_000L
    const val STEP_MS = 25L
    const val MAX_ZOOM = 1.3
    const val MAX_SAMPLES = (MAX_MS / STEP_MS + 1).toInt()

    /** How long a wobble is ironed out: the smoothing's spread (ms). */
    enum class Level(val id: String, val sigmaMs: Double) {
        LIGHT("light", 250.0), SMOOTH("smooth", 700.0), STEADY("steady", 2000.0);

        companion object {
            fun of(id: Any?): Level = entries.firstOrNull { it.id == id } ?: throw IllegalArgumentException("Unknown steadiness.")
        }
    }

    /**
     * The camera at source ms [ms]: the first frame's centre is at ([x], [y]) from the frame's centre,
     * in widths of the frame with y down, and the picture has turned [a] degrees clockwise.
     */
    data class Pose(val ms: Long, val x: Double, val y: Double, val a: Double)

    /** A frame's correction: a point q of the picture goes to R([turn])·q + ([vx], [vy]) (widths, y down). */
    data class Fix(val ms: Long, val turn: Double, val vx: Double, val vy: Double) {
        companion object { val NONE = Fix(0, 0.0, 0.0, 0.0) }
    }

    class Plan(val fixes: List<Fix>, val zoom: Double)

    /** The camera path from frame moves measured on [width]-pixel-wide frames; a missing move counts as still. */
    fun path(times: List<Long>, moves: List<FrameMove?>, width: Int): List<Pose> {
        require(times.size == moves.size + 1) { "One move between each two frames." }
        var x = 0.0
        var y = 0.0
        var a = 0.0
        val out = ArrayList<Pose>(times.size)
        out.add(Pose(times[0], 0.0, 0.0, 0.0))
        for (i in moves.indices) {
            val m = moves[i] ?: FrameMove.STILL
            val r = m.turn * PI / 180
            val nx = cos(r) * x - sin(r) * y + m.dx
            val ny = sin(r) * x + cos(r) * y + m.dy
            x = nx; y = ny; a += m.turn
            out.add(Pose(times[i + 1], x / width, y / width, a))
        }
        return out
    }

    /**
     * [path] smoothed with a Gaussian of spread [sigmaMs] in time: at each frame, the straight line that
     * best fits the nearby samples (weighted by the Gaussian) is read off there. A steady pan or turn is
     * a straight line, so it comes through unchanged, right to the ends, however uneven the frame times.
     * Past the ends the path is mirrored through its end points, so the last frames are fitted from
     * both sides too.
     */
    fun smooth(path: List<Pose>, sigmaMs: Double): List<Pose> {
        val reach = 3 * sigmaMs
        val first = path.first()
        val last = path.last()
        var lo = 0
        return path.map { p ->
            var sw = 0.0; var st = 0.0; var stt = 0.0
            var sx = 0.0; var sy = 0.0; var sa = 0.0
            var stx = 0.0; var sty = 0.0; var sta = 0.0
            fun add(ms: Double, x: Double, y: Double, a: Double) {
                val t = (ms - p.ms) / sigmaMs
                val wgt = exp(-.5 * t * t)
                sw += wgt; st += wgt * t; stt += wgt * t * t
                sx += wgt * x; sy += wgt * y; sa += wgt * a
                stx += wgt * t * x; sty += wgt * t * y; sta += wgt * t * a
            }
            while (path[lo].ms < p.ms - reach) lo++
            var i = lo
            while (i < path.size && path[i].ms <= p.ms + reach) {
                add(path[i].ms.toDouble(), path[i].x, path[i].y, path[i].a)
                i++
            }
            // Mirrored samples before the start and after the end.
            i = 1
            while (i < path.size && 2.0 * first.ms - path[i].ms >= p.ms - reach) {
                val q = path[i]
                add(2.0 * first.ms - q.ms, 2 * first.x - q.x, 2 * first.y - q.y, 2 * first.a - q.a)
                i++
            }
            i = path.size - 2
            while (i >= 0 && 2.0 * last.ms - path[i].ms <= p.ms + reach) {
                val q = path[i]
                add(2.0 * last.ms - q.ms, 2 * last.x - q.x, 2 * last.y - q.y, 2 * last.a - q.a)
                i--
            }
            // The weighted line's value at this frame (t = 0): mean + slope · (0 - mean time).
            val mt = st / sw
            val spread = stt / sw - mt * mt
            fun at(sv: Double, stv: Double): Double {
                val mean = sv / sw
                return if (spread < 1e-9) mean else mean - mt * (stv / sw - mt * mean) / spread
            }
            Pose(p.ms, at(sx, stx), at(sy, sty), at(sa, sta))
        }
    }

    /** The fix taking camera [raw] a share [k] (0..1) of the way to [smooth]. */
    fun fix(raw: Pose, smooth: Pose, k: Double): Fix {
        val turn = k * (smooth.a - raw.a)
        val r = turn * PI / 180
        val tx = raw.x + k * (smooth.x - raw.x)
        val ty = raw.y + k * (smooth.y - raw.y)
        return Fix(raw.ms, turn, tx - (cos(r) * raw.x - sin(r) * raw.y), ty - (sin(r) * raw.x + cos(r) * raw.y))
    }

    /**
     * The zoom (about the centre, at least 1) that keeps the edges of a frame moved by [f] outside a
     * picture [aspect] wide for each 1 high. Infinite when no zoom can.
     */
    fun zoomFor(f: Fix, aspect: Double): Double {
        val r = -f.turn * PI / 180
        val c = cos(r)
        val s = sin(r)
        val hx = .5
        val hy = .5 / aspect
        val gx = c * f.vx - s * f.vy
        val gy = s * f.vx + c * f.vy
        var most = Double.MAX_VALUE
        for (cx in listOf(-hx, hx)) for (cy in listOf(-hy, hy)) {
            val rx = c * cx - s * cy
            val ry = s * cx + c * cy
            if (abs(rx) > 1e-12) most = min(most, (hx + (if (rx > 0) gx else -gx)) / abs(rx))
            if (abs(ry) > 1e-12) most = min(most, (hy + (if (ry > 0) gy else -gy)) / abs(ry))
        }
        return if (most <= 0) Double.POSITIVE_INFINITY else max(1.0, 1 / most)
    }

    /** The largest share (0..1) of the fix from [raw] to [smooth] that needs no more than [MAX_ZOOM]. */
    private fun share(raw: Pose, smooth: Pose, aspect: Double): Double {
        if (zoomFor(fix(raw, smooth, 1.0), aspect) <= MAX_ZOOM) return 1.0
        var lo = 0.0
        var hi = 1.0
        repeat(14) {
            val mid = (lo + hi) / 2
            if (zoomFor(fix(raw, smooth, mid), aspect) <= MAX_ZOOM) lo = mid else hi = mid
        }
        return lo
    }

    fun plan(path: List<Pose>, level: Level, aspect: Double): Plan {
        require(path.size >= 2) { "Steady needs at least two frames." }
        val smooth = smooth(path, level.sigmaMs)
        val raw = path.indices.map { share(path[it], smooth[it], aspect) }
        // Ease the cut-back in and out (at least as low as any frame within half a second), so the
        // picture does not lurch where a frame needed less steadying.
        val low = path.indices.map { i ->
            var k = raw[i]
            var j = i
            while (j > 0 && path[i].ms - path[j - 1].ms <= 500) { j--; k = min(k, raw[j]) }
            j = i
            while (j < path.size - 1 && path[j + 1].ms - path[i].ms <= 500) { j++; k = min(k, raw[j]) }
            k
        }
        val eased = smooth(path.indices.map { Pose(path[it].ms, low[it], 0.0, 0.0) }, 150.0).map { it.x }
        var zoom = 1.0
        val fixes = path.indices.map { i ->
            var f = fix(path[i], smooth[i], eased[i].coerceIn(0.0, 1.0))
            if (zoomFor(f, aspect) > MAX_ZOOM) f = fix(path[i], smooth[i], raw[i])
            zoom = max(zoom, zoomFor(f, aspect))
            f
        }
        return Plan(fixes, min(zoom, MAX_ZOOM))
    }

    /** The fix at source ms [ms], between the two nearest (held before the first and after the last). */
    fun at(fixes: List<Fix>, ms: Double): Fix {
        if (fixes.isEmpty()) return Fix.NONE
        if (ms <= fixes.first().ms) return fixes.first()
        if (ms >= fixes.last().ms) return fixes.last()
        var lo = 0
        var hi = fixes.size - 1
        while (hi - lo > 1) {
            val mid = (lo + hi) / 2
            if (fixes[mid].ms <= ms) lo = mid else hi = mid
        }
        val a = fixes[lo]
        val b = fixes[hi]
        val t = (ms - a.ms) / (b.ms - a.ms)
        return Fix(ms.toLong(), a.turn + (b.turn - a.turn) * t, a.vx + (b.vx - a.vx) * t, a.vy + (b.vy - a.vy) * t)
    }

    /**
     * The fix as a 3x3 matrix (row by row) on the picture's normalised coordinates (-1..1, y up), zoomed
     * by [zoom] about the centre: y-up coordinates are turned to widths with y down, moved, and back.
     */
    fun ndc(f: Fix, zoom: Double, aspect: Double): FloatArray {
        val r = f.turn * PI / 180
        val c = cos(r)
        val s = sin(r)
        return floatArrayOf(
            (zoom * c).toFloat(), (zoom * s / aspect).toFloat(), (2 * zoom * f.vx).toFloat(),
            (-zoom * aspect * s).toFloat(), (zoom * c).toFloat(), (-2 * zoom * aspect * f.vy).toFloat(),
            0f, 0f, 1f,
        )
    }

    class Saved(val level: Level, val aspect: Double, val path: List<Pose>)

    /** A clip's `steady` map: `{level, aspect, path: [[ms, x, y, a], …]}` (other keys are for the app); null when off. */
    fun read(value: Any?): Saved? {
        val m = value as? Map<*, *> ?: return null
        val level = Level.of(m["level"])
        val aspect = (m["aspect"] as? Number)?.toDouble() ?: throw IllegalArgumentException("Invalid steadiness.")
        require(aspect.isFinite() && aspect in .1..10.0) { "Invalid steadiness." }
        val list = m["path"] as? List<*> ?: throw IllegalArgumentException("Invalid steadiness.")
        require(list.size in 2..MAX_SAMPLES) { "Invalid steadiness." }
        val path = list.map { item ->
            val p = (item as? List<*>)?.map { (it as? Number)?.toDouble() ?: Double.NaN }
            require(p != null && p.size == 4 && p.all { it.isFinite() }) { "Invalid steadiness." }
            Pose(p[0].toLong(), p[1], p[2], p[3])
        }
        require(path.zipWithNext().all { (a, b) -> b.ms > a.ms } && path.all { abs(it.x) <= 50 && abs(it.y) <= 50 && abs(it.a) <= 36_000 }) {
            "Invalid steadiness."
        }
        return Saved(level, aspect, path)
    }

    /** The per-frame move for a clip whose source time is [clock]'s. */
    @androidx.annotation.OptIn(markerClass = [UnstableApi::class])
    fun effect(saved: Saved, clock: ClipClock): MatrixTransformation {
        val plan = plan(saved.path, saved.level, saved.aspect)
        return MatrixTransformation { us ->
            Matrix().apply { setValues(ndc(at(plan.fixes, clock.sourceMs(us)), plan.zoom, saved.aspect)) }
        }
    }

    class Analysis(val path: List<Pose>, val aspect: Double, val zooms: Map<Level, Double>)

    /** Measures the camera path of source ms [startMs] to [endMs] of [source], frame by frame. */
    @androidx.annotation.OptIn(markerClass = [UnstableApi::class])
    fun analyse(context: Context, source: File, startMs: Long, endMs: Long, cancel: AtomicBoolean, progress: (Float) -> Unit): Analysis {
        require(source.isFile) { "The source video is missing. Reimport it before continuing." }
        require(startMs >= 0 && endMs > startMs) { "Choose a part of the clip." }
        require(endMs - startMs <= MAX_MS) { "Steady works on up to ${MAX_MS / 1000} seconds of a clip." }
        val times = ArrayList<Long>()
        val moves = ArrayList<FrameMove?>()
        var last: ByteArray? = null
        var motion: GlobalMotion? = null
        var size = 0 to 0
        var firstPts = Long.MIN_VALUE
        var failure: Throwable? = null
        val capture = FrameCapture(MotionTrack::sizeFor, STEP_MS) { w, h, pts, rgba ->
            if (cancel.get() || failure != null) return@FrameCapture
            try {
                if (firstPts == Long.MIN_VALUE) firstPts = pts
                val ms = MatteMaker.sourceMs(pts, firstPts, startMs)
                if (times.isNotEmpty() && ms <= times.last()) return@FrameCapture
                val frame = MotionTracker.luma(rgba, w, h)
                val m = motion ?: GlobalMotion(w, h).also { motion = it; size = w to h }
                last?.let { moves.add(m.estimate(it, frame)) }
                times.add(ms)
                last = frame
            } catch (error: Throwable) { failure = error }
        }
        val clip = MediaItem.ClippingConfiguration.Builder().setStartPositionMs(startMs).setEndPositionMs(endMs).build()
        val item = EditedMediaItem.Builder(MediaItem.Builder().setUri(Uri.fromFile(source)).setClippingConfiguration(clip).build())
            .setRemoveAudio(true)
            .setEffects(Effects(emptyList(), listOf(capture)))
            .build()
        val scratch = File(context.cacheDir, "steady-${System.nanoTime()}.mp4")
        FrameRun.run(context, item, scratch, { cancel.get() }, "Steadying took too long.") { progress(it * .98f) }
        failure?.let { throw IllegalStateException(it.message ?: "Steadying failed.", it) }
        check(times.size >= 2) { "This clip is too short to steady." }
        val path = path(times, moves, size.first)
        val aspect = size.first.toDouble() / size.second
        progress(1f)
        return Analysis(path, aspect, Level.entries.associateWith { plan(path, it, aspect).zoom })
    }
}
