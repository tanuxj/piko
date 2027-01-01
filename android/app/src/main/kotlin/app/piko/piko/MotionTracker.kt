package app.piko.piko

import android.content.Context
import android.net.Uri
import androidx.media3.common.MediaItem
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.ceil
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * Follows a patch of picture from frame to frame: zero-mean normalised cross-correlation, searched on a smaller
 * copy of the frame first and then refined at full size, with a sub-pixel peak. The patch slowly takes on the
 * look of what it follows (so turning or lighting changes are survived) while keeping a little of the first look
 * (so it does not wander off). Frames are one byte of brightness a pixel, top row first.
 */
class MotionTracker(
    private val w: Int,
    private val h: Int,
    first: ByteArray,
    centreX: Float,
    centreY: Float,
    boxW: Float,
    boxH: Float,
) {
    /** Patch size, in pixels. */
    val tw: Int = boxW.roundToInt().coerceIn(MIN_SIDE, max(MIN_SIDE, w / 2))
    val th: Int = boxH.roundToInt().coerceIn(MIN_SIDE, max(MIN_SIDE, h / 2))

    /** Where the patch's centre is now, in pixels. */
    var x = centreX.coerceIn(tw / 2f, w - tw / 2f)
        private set
    var y = centreY.coerceIn(th / 2f, h - th / 2f)
        private set
    var lost = false
        private set

    /** Shrink factor of the coarse search, so its patch is about [COARSE_SIDE] pixels. */
    private val f = max(1, ceil(max(tw, th) / COARSE_SIDE.toFloat()).toInt())
    private val cw = w / f
    private val ch = h / f
    private val ctw = max(2, tw / f)
    private val cth = max(2, th / f)
    private var vx = 0f
    private var vy = 0f
    private var weak = 0
    private val original: FloatArray
    private val originalCoarse: FloatArray
    private var raw: FloatArray
    private var rawCoarse: FloatArray
    private var patch: FloatArray
    private var patchCoarse: FloatArray

    init {
        require(w >= 2 * MIN_SIDE && h >= 2 * MIN_SIDE && first.size == w * h) { "A frame is the wrong size." }
        val small = shrink(first)
        original = cut(first, w, left(x), top(y), tw, th)
        originalCoarse = cut(small, cw, coarseLeft(x), coarseTop(y), ctw, cth)
        raw = original.copyOf()
        rawCoarse = originalCoarse.copyOf()
        patch = normalised(raw)
        patchCoarse = normalised(rawCoarse)
    }

    private fun left(cx: Float) = (cx - tw / 2f).roundToInt().coerceIn(0, w - tw)
    private fun top(cy: Float) = (cy - th / 2f).roundToInt().coerceIn(0, h - th)
    private fun coarseLeft(cx: Float) = (cx / f - ctw / 2f).roundToInt().coerceIn(0, cw - ctw)
    private fun coarseTop(cy: Float) = (cy / f - cth / 2f).roundToInt().coerceIn(0, ch - cth)

    /** [frame] shrunk by [f] (box average). */
    private fun shrink(frame: ByteArray): ByteArray {
        if (f == 1) return frame
        val out = ByteArray(cw * ch)
        val n = f * f
        for (j in 0 until ch) for (i in 0 until cw) {
            var sum = 0
            for (b in 0 until f) {
                val row = (j * f + b) * w + i * f
                for (a in 0 until f) sum += frame[row + a].toInt() and 0xFF
            }
            out[j * cw + i] = (sum / n).toByte()
        }
        return out
    }

    /**
     * Follows the patch into [frame]; returns how sure it is (-1..1, 1 = identical). Below [LOST_SCORE] the
     * patch coasts on its last speed; after [LOST_FRAMES] such frames in a row it is [lost].
     */
    fun step(frame: ByteArray): Float {
        require(frame.size == w * h) { "A frame is the wrong size." }
        if (lost) return 0f
        val px = x + vx
        val py = y + vy
        val reach = max(MIN_REACH, .6f * max(tw, th)) + .5f * hypot(vx, vy)
        // Coarse: every position within reach on the small frame.
        val small = shrink(frame)
        val r = min(MAX_COARSE_REACH, ceil(reach / f).toInt())
        val ccx = coarseLeft(px)
        val ccy = coarseTop(py)
        var bestL = ccx
        var bestT = ccy
        var best = -2f
        for (t in max(0, ccy - r)..min(ch - cth, ccy + r)) for (l in max(0, ccx - r)..min(cw - ctw, ccx + r)) {
            val s = score(small, cw, l, t, patchCoarse, ctw, cth)
            if (s > best) { best = s; bestL = l; bestT = t }
        }
        // Fine: around the coarse answer at full size.
        val fl0 = ((bestL + ctw / 2f) * f - tw / 2f).roundToInt().coerceIn(0, w - tw)
        val ft0 = ((bestT + cth / 2f) * f - th / 2f).roundToInt().coerceIn(0, h - th)
        var fl = fl0
        var ft = ft0
        var fine = -2f
        for (t in max(0, ft0 - f - 1)..min(h - th, ft0 + f + 1)) for (l in max(0, fl0 - f - 1)..min(w - tw, fl0 + f + 1)) {
            val s = score(frame, w, l, t, patch, tw, th)
            if (s > fine) { fine = s; fl = l; ft = t }
        }
        if (fine < LOST_SCORE) {
            weak++
            if (weak >= LOST_FRAMES) lost = true
            x = (x + vx).coerceIn(tw / 2f, w - tw / 2f)
            y = (y + vy).coerceIn(th / 2f, h - th / 2f)
            return fine
        }
        weak = 0
        val (sx, sy) = subPixel(frame, fl, ft)
        val nx = fl + sx + tw / 2f
        val ny = ft + sy + th / 2f
        vx = .6f * vx + .4f * (nx - x)
        vy = .6f * vy + .4f * (ny - y)
        x = nx
        y = ny
        if (fine >= KEEP_SCORE) {
            // Sampled where the patch really is now, between pixels, so refreshing it does not shift it.
            raw = blend(raw, cutAt(frame, w, h, fl + sx, ft + sy, tw, th), original)
            rawCoarse = blend(rawCoarse, cutAt(small, cw, ch, x / f - ctw / 2f, y / f - cth / 2f, ctw, cth), originalCoarse)
            patch = normalised(raw)
            patchCoarse = normalised(rawCoarse)
        }
        return fine
    }

    /**
     * Between-pixel offset of the best whole-pixel match at [l], [t]: a few Lucas-Kanade steps on the
     * normalised patch (a parabola through the scores is pulled towards whole pixels).
     */
    private fun subPixel(frame: ByteArray, l: Int, t: Int): Pair<Float, Float> {
        var dx = 0f
        var dy = 0f
        repeat(4) {
            val win = normalised(cutAt(frame, w, h, l + dx, t + dy, tw, th))
            var gxx = 0.0
            var gxy = 0.0
            var gyy = 0.0
            var bx = 0.0
            var by = 0.0
            for (j in 1 until th - 1) for (i in 1 until tw - 1) {
                val k = j * tw + i
                val gx = (win[k + 1] - win[k - 1]) * .5
                val gy = (win[k + tw] - win[k - tw]) * .5
                val e = patch[k] - win[k]
                gxx += gx * gx; gxy += gx * gy; gyy += gy * gy
                bx += gx * e; by += gy * e
            }
            val det = gxx * gyy - gxy * gxy
            if (det < 1e-12) return dx to dy
            val sx = ((gyy * bx - gxy * by) / det).toFloat().coerceIn(-.5f, .5f)
            val sy = ((gxx * by - gxy * bx) / det).toFloat().coerceIn(-.5f, .5f)
            dx = (dx + sx).coerceIn(-1f, 1f)
            dy = (dy + sy).coerceIn(-1f, 1f)
            if (kotlin.math.abs(sx) < .01f && kotlin.math.abs(sy) < .01f) return dx to dy
        }
        // Whole pixels cannot move the window off the picture.
        return dx.coerceIn(-l.toFloat(), (w - tw - l).toFloat()) to dy.coerceIn(-t.toFloat(), (h - th - t).toFloat())
    }

    companion object {
        const val MIN_SIDE = 8
        const val COARSE_SIDE = 24
        const val MIN_REACH = 16f
        const val MAX_COARSE_REACH = 48
        const val LOST_SCORE = .4f
        const val LOST_FRAMES = 3
        const val KEEP_SCORE = .75f

        /** Brightness of a top-row-first RGBA picture. */
        fun luma(rgba: ByteBuffer, w: Int, h: Int): ByteArray {
            val out = ByteArray(w * h)
            rgba.rewind()
            for (i in 0 until w * h) {
                val r = rgba.get().toInt() and 0xFF
                val g = rgba.get().toInt() and 0xFF
                val b = rgba.get().toInt() and 0xFF
                rgba.get()
                out[i] = ((r * 77 + g * 150 + b * 29) shr 8).toByte()
            }
            return out
        }

        fun cut(img: ByteArray, stride: Int, left: Int, top: Int, pw: Int, ph: Int): FloatArray {
            val out = FloatArray(pw * ph)
            for (j in 0 until ph) {
                val row = (top + j) * stride + left
                for (i in 0 until pw) out[j * pw + i] = (img[row + i].toInt() and 0xFF).toFloat()
            }
            return out
        }

        /** Like [cut], from a top-left corner between pixels (bilinear), clamped to the picture. */
        fun cutAt(img: ByteArray, stride: Int, rows: Int, left: Float, top: Float, pw: Int, ph: Int): FloatArray {
            val l = left.coerceIn(0f, (stride - pw).toFloat())
            val t = top.coerceIn(0f, (rows - ph).toFloat())
            val il = l.toInt()
            val it0 = t.toInt()
            val fx = l - il
            val fy = t - it0
            val out = FloatArray(pw * ph)
            fun at(i: Int, j: Int) = (img[min(rows - 1, j) * stride + min(stride - 1, i)].toInt() and 0xFF).toFloat()
            for (j in 0 until ph) for (i in 0 until pw) {
                val a = at(il + i, it0 + j)
                val b = at(il + i + 1, it0 + j)
                val c = at(il + i, it0 + j + 1)
                val d = at(il + i + 1, it0 + j + 1)
                out[j * pw + i] = (a + (b - a) * fx) * (1 - fy) + (c + (d - c) * fx) * fy
            }
            return out
        }

        /** Zero mean, unit length (all zeros for a flat patch). */
        fun normalised(p: FloatArray): FloatArray {
            val mean = p.average().toFloat()
            var sum = 0.0
            val out = FloatArray(p.size) { p[it] - mean }
            for (v in out) sum += v * v
            val len = sqrt(sum).toFloat()
            if (len < 1e-3f) return FloatArray(p.size)
            for (i in out.indices) out[i] /= len
            return out
        }

        private fun blend(now: FloatArray, seen: FloatArray, first: FloatArray) =
            FloatArray(now.size) { .8f * now[it] + .15f * seen[it] + .05f * first[it] }

        /** Normalised cross-correlation of [patch] (from [normalised]) with the window of [img] at [left], [top]. */
        fun score(img: ByteArray, stride: Int, left: Int, top: Int, patch: FloatArray, pw: Int, ph: Int): Float {
            var dot = 0.0
            var sum = 0.0
            var sq = 0.0
            for (j in 0 until ph) {
                val row = (top + j) * stride + left
                val prow = j * pw
                for (i in 0 until pw) {
                    val v = (img[row + i].toInt() and 0xFF).toDouble()
                    dot += v * patch[prow + i]
                    sum += v
                    sq += v * v
                }
            }
            val n = pw * ph
            val variance = sq - sum * sum / n
            if (variance < 1e-3) return 0f
            return (dot / sqrt(variance)).toFloat()
        }
    }
}

/**
 * One tracked point: source ms of the clip, centre as fractions of the canvas (from the top left), and how sure.
 * With size and turn followed, [scale] is the size against the first frame and [rot] the clockwise turn in degrees.
 */
data class TrackSample(val ms: Long, val x: Float, val y: Float, val score: Float, val scale: Float = 1f, val rot: Float = 0f)

/** Runs [MotionTracker] over part of a clip as it shows on the canvas (crop, turn, fit and pan included). */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
object MotionTrack {
    const val MAX_MS = 120_000L
    const val STEP_MS = 30L
    const val LONG_SIDE = 640

    class Result(val samples: List<TrackSample>, val lostAtMs: Long?)

    /** The capture size: the canvas shape, [LONG_SIDE] pixels on its long side, even. */
    fun sizeFor(w: Int, h: Int): Pair<Int, Int> {
        val scale = LONG_SIDE.toFloat() / max(w, h)
        fun even(v: Float) = max(2 * MotionTracker.MIN_SIDE, (v / 2).roundToInt() * 2)
        return if (scale >= 1f) even(w.toFloat()) to even(h.toFloat()) else even(w * scale) to even(h * scale)
    }

    /**
     * Follows the box (centre [boxX], [boxY] and size [boxW] x [boxH], fractions of the canvas, y down) from
     * source ms [startMs] to [endMs]. Stops early, with [Result.lostAtMs], when the tracker loses it. With
     * [shape], each sample also says how much the box grew and turned ([ShapeTracker]).
     */
    fun track(
        context: Context, source: File, transform: Map<String, Any?>?, anim: PropTracks,
        canvasW: Int, canvasH: Int, sourceDurationMs: Long, startMs: Long, endMs: Long,
        boxX: Float, boxY: Float, boxW: Float, boxH: Float,
        cancel: AtomicBoolean, shape: Boolean = false, progress: (Float) -> Unit,
    ): Result {
        require(source.isFile) { "The source video is missing. Reimport it before continuing." }
        require(startMs >= 0 && endMs > startMs) { "Choose a part of the clip." }
        require(endMs - startMs <= MAX_MS) { "Tracking works on up to ${MAX_MS / 1000} seconds at a time." }
        require(listOf(boxX, boxY).all { it.isFinite() && it in 0f..1f } && listOf(boxW, boxH).all { it.isFinite() && it in .005f..1f }) {
            "Choose what to follow."
        }
        val samples = ArrayList<TrackSample>()
        var tracker: MotionTracker? = null
        var shaper: ShapeTracker? = null
        // With size and turn, the shape fit also gives the position; when it misses a frame, the plain
        // tracker's position is used, kept where the fit last was against it so the path does not jump.
        var shapeDx = 0f
        var shapeDy = 0f
        var firstPts = Long.MIN_VALUE
        var lostAt: Long? = null
        var failure: Throwable? = null
        val capture = FrameCapture(::sizeFor, STEP_MS) { w, h, pts, rgba ->
            if (cancel.get() || failure != null || lostAt != null) return@FrameCapture
            try {
                if (firstPts == Long.MIN_VALUE) {
                    firstPts = pts
                    android.util.Log.i("PikoFrames", "track: first frame at ${pts}us for a clip from ${startMs}ms")
                }
                val ms = MatteMaker.sourceMs(pts, firstPts, startMs)
                val frame = MotionTracker.luma(rgba, w, h)
                val t = tracker
                if (t == null) {
                    val made = MotionTracker(w, h, frame, boxX * w, boxY * h, boxW * w, boxH * h)
                    tracker = made
                    if (shape) shaper = ShapeTracker(w, h, frame, boxX * w, boxY * h, boxW * w, boxH * h)
                    samples.add(TrackSample(ms, made.x / w, made.y / h, 1f))
                } else if (samples.isEmpty() || ms > samples.last().ms) {
                    val fromX = t.x
                    val fromY = t.y
                    val score = t.step(frame)
                    val s = shaper?.also { it.step(frame, t.x - fromX, t.y - fromY) }
                    if (s != null && s.found) {
                        shapeDx = s.x - t.x
                        shapeDy = s.y - t.y
                    }
                    if (t.lost) lostAt = ms
                    else if (score >= MotionTracker.LOST_SCORE) {
                        val x = ((t.x + shapeDx) / w).coerceIn(0f, 1f)
                        val y = ((t.y + shapeDy) / h).coerceIn(0f, 1f)
                        samples.add(TrackSample(ms, x, y, score, s?.scale ?: 1f, s?.rotation ?: 0f))
                    }
                }
            } catch (error: Throwable) { failure = error }
        }
        val clip = MediaItem.ClippingConfiguration.Builder().setStartPositionMs(startMs).setEndPositionMs(endMs).build()
        // Frames reach the effects counted from the start of the clipped part, so that is this clock's zero.
        val effects = PikoVisuals.transform(transform, canvasW, canvasH, 0L, startMs, sourceDurationMs, ClipSpeed.NORMAL, 0L, anim) +
            listOf(capture)
        val item = EditedMediaItem.Builder(MediaItem.Builder().setUri(Uri.fromFile(source)).setClippingConfiguration(clip).build())
            .setRemoveAudio(true)
            .setEffects(Effects(emptyList(), effects))
            .build()
        val scratch = File(context.cacheDir, "track-${System.nanoTime()}.mp4")
        try {
            FrameRun.run(context, item, scratch, { cancel.get() || lostAt != null }, "Tracking took too long.") { progress(it * .98f) }
        } catch (stopped: MatteMaker.CancelledException) {
            if (cancel.get() || lostAt == null) throw stopped
        }
        failure?.let { throw IllegalStateException(it.message ?: "Tracking failed.", it) }
        check(samples.isNotEmpty()) { "No frames were found in this clip." }
        progress(1f)
        return Result(samples, lostAt)
    }
}
