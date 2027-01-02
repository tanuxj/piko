package app.piko.piko

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Shader
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Typeface
import android.text.Layout
import android.text.Spannable
import android.text.SpannableString
import android.text.TextPaint
import android.text.style.AbsoluteSizeSpan
import android.text.style.AlignmentSpan
import android.text.style.BackgroundColorSpan
import android.text.style.ForegroundColorSpan
import android.text.style.StyleSpan
import android.text.style.LineHeightSpan
import android.text.style.MetricAffectingSpan
import android.text.style.ReplacementSpan
import android.text.style.TypefaceSpan
import android.text.style.RelativeSizeSpan
import android.text.style.UnderlineSpan
import androidx.media3.common.Effect
import kotlin.math.min
import androidx.media3.common.OverlaySettings
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.Crop
import androidx.media3.effect.Contrast
import androidx.media3.effect.HslAdjustment
import androidx.media3.effect.RgbAdjustment
import androidx.media3.effect.MatrixTransformation
import androidx.media3.effect.Presentation
import androidx.media3.effect.ScaleAndRotateTransformation
import androidx.media3.effect.StaticOverlaySettings
import androidx.media3.effect.TextOverlay

@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
object PikoVisuals {
    fun color(values: Map<String, Any?>?, anim: PropTracks = PropTracks.NONE, clock: ClipClock? = null): List<Effect> {
        val color = ClipColor.fromMap(values)
        if (clock != null && ClipColor.PROPS.any(anim::has)) {
            // Animated: one pass with the same maths as the fixed effects below, fed each frame.
            return listOf(ParamFx(ShaderLib.COLOR_ADJUST) { t -> color.at(anim, clock.sourceMs(t)).params() })
        }
        val effects = mutableListOf<Effect>()
        if (color.exposure != 0f || color.warmth != 0f) {
            effects.add(RgbAdjustment.Builder().setRedScale(color.redScale)
                .setGreenScale(color.greenScale).setBlueScale(color.blueScale).build())
        }
        if (color.contrast != 0f) effects.add(Contrast(color.mediaContrast))
        if (color.saturation != 0f) {
            effects.add(HslAdjustment.Builder().adjustSaturation(color.saturation * 100f).build())
        }
        return effects
    }

    fun transform(values: Map<String, Any?>?, width: Int, height: Int,
        clipStartMs: Long, sourceInMs: Long, sourceDurationMs: Long,
        speed: ClipTime = ClipSpeed.NORMAL, clipStartUs: Long = clipStartMs * 1000,
        anim: PropTracks = PropTracks.NONE,
        /** Honour the clip's motion blur; off for analysis passes that need sharp frames. */
        motionBlur: Boolean = false): List<Effect> {
        val clock = ClipClock(clipStartUs, sourceInMs, speed)
        fun value(key: String, fallback: Float = 0f) = (values?.get(key) as? Number)?.toFloat() ?: fallback
        val rotation = (values?.get("rotation") as? Number)?.toInt() ?: 0
        val zoom = value("zoom", 1f)
        val x = value("x")
        val y = value("y")
        val left = value("left")
        val right = value("right")
        val top = value("top")
        val bottom = value("bottom")
        require(rotation in listOf(0, 90, 180, 270))
        require(zoom.isFinite() && zoom in 0.5f..3f)
        require(listOf(x, y).all { it.isFinite() && it in -1f..1f })
        require(listOf(left, right, top, bottom).all { it.isFinite() && it in 0f..0.45f })
        val blur = value("blur")
        require(blur.isFinite() && blur in 0f..1f)
        val effects = mutableListOf<Effect>()
        if (listOf(left, right, top, bottom).any { it > 0f }) {
            effects.add(Crop(-1f + 2 * left, 1f - 2 * right, -1f + 2 * bottom, 1f - 2 * top))
        }
        if (rotation != 0) effects.add(ScaleAndRotateTransformation.Builder().setRotationDegrees(-rotation.toFloat()).build())
        effects.add(Presentation.createForWidthAndHeight(width, height, Presentation.LAYOUT_SCALE_TO_FIT))
        val flip = values?.get("flipHorizontal") == true
        val motion = ClipMotion.fromMap(values?.get("motion"), sourceDurationMs)
        val animatesPose = anim.has("x") || anim.has("y") || anim.has("scale") || anim.has("rotation")
        if (zoom != 1f || x != 0f || y != 0f || flip || motion != null || animatesPose) {
            val aspect = width.toDouble() / height
            val pose = { presentationTimeUs: Long ->
                val at = motion?.atCompositionTime(presentationTimeUs, clipStartMs, sourceInMs, speed, clipStartUs)
                    ?: MotionPose(zoom, x, y)
                val ms = clock.sourceMs(presentationTimeUs)
                // Animated scale multiplies the clip's zoom (so Fill frame still holds under a slow zoom).
                val z = if (anim.has("scale")) anim.at("scale", ms, 1f) * at.zoom else at.zoom
                MotionBlur.pose(z.toDouble(), flip, anim.at("rotation", ms, 0f).toDouble(),
                    anim.at("x", ms, at.x).toDouble(), anim.at("y", ms, at.y).toDouble(), aspect)
            }
            if (motionBlur && blur > 0f && (motion != null || animatesPose)) {
                effects.add(MotionBlurFx(pose, MotionBlur.shutterUs(blur.toDouble())))
            } else {
                effects.add(MatrixTransformation { us ->
                    val m = pose(us)
                    Matrix().apply { setValues(FloatArray(9) { m[it].toFloat() }) }
                })
            }
        }
        if (anim.has("opacity")) {
            effects.add(ShaderFx("opacity", { t -> anim.at("opacity", clock.sourceMs(t), 1f) }, { .5f }))
        }
        return effects
    }
}

data class TitleSpec(val window: TitleWindow, val text: String, val size: Float,
    val x: Float, val y: Float, val color: String, val bold: Boolean, val background: Boolean,
    val look: TitleLook = TitleLook.DEFAULT, val marks: List<WordMark> = emptyList(), val rotation: Float = 0f,
    /** True for stickers: x and y are the centre of the item (-1..1 across the frame), not an edge-hugging anchor. */
    val centered: Boolean = false,
    /** Keyframes for x, y, scale, rotation and opacity; [keyMs] turns composition time into their time base. */
    val keys: PropTracks = PropTracks.NONE, val keyMs: ((Long) -> Double)? = null,
    /** Letters with their own colour, weight, slant, underline or size (indexes into [text]). */
    val runs: List<TextRun> = emptyList()) {
    init {
        require(keys.isEmpty || keyMs != null) { "Keyframes need a clock." }
        require(runs.all { it.end <= text.length }) { "Text runs must be inside the text." }
    }
}

/** Words [from] until [to] (indexes of the whitespace-separated words) drawn in [argb]; alpha 0 hides them. */
data class WordMark(val from: Int, val to: Int, val argb: Int)

/** Letter spacing that also counts when text is measured and wrapped. */
private class SpacingSpan(private val em: Float) : MetricAffectingSpan() {
    override fun updateMeasureState(p: TextPaint) { p.letterSpacing = em }
    override fun updateDrawState(p: TextPaint) { p.letterSpacing = em }
}

/** Where a gradient fill runs: [lineWidth] is the whole line's width, so a partly revealed line keeps stable colours. */
class TitleGradient(val toColor: Int, val angleDeg: Float, val lineWidth: Float)

/** Draws text with a gradient fill, two outlines, a glow and/or a soft shadow; skips letters faded out by a reveal. */
private class OutlineSpan(
    private val fillColor: Int, private val strokeWidth: Float, private val strokeColor: Int, private val shadow: Float,
    private val gradient: TitleGradient? = null, private val stroke2Width: Float = 0f, private val stroke2Color: Int = 0,
    private val glow: Float = 0f, private val glowColor: Int = 0,
    /** Room around the text for outlines and glow, so the overlay bitmap does not clip them. */
    private val pad: Int = 0,
    /** Side room: a line split into coloured pieces pads only its outer ends, so the pieces butt together. */
    private val padLeft: Int = pad, private val padRight: Int = pad,
    /** A replacement run is not drawn with an underline span, so it draws its own. */
    private val underline: Boolean = false,
) : ReplacementSpan() {
    override fun getSize(paint: Paint, text: CharSequence, start: Int, end: Int, fm: Paint.FontMetricsInt?): Int {
        fm?.let { val m = paint.fontMetricsInt; it.ascent = m.ascent - pad; it.descent = m.descent + pad; it.top = m.top - pad; it.bottom = m.bottom + pad }
        return Math.ceil(paint.measureText(text, start, end).toDouble()).toInt() + padLeft + padRight
    }
    override fun draw(canvas: Canvas, text: CharSequence, start: Int, end: Int, x0: Float, top0: Int, y: Int, bottom0: Int, paint: Paint) {
        val x = x0 + padLeft
        val top = top0 + pad
        val bottom = bottom0 - pad
        // The paint handed to a replacement span does not carry the foreground
        // colour span, so the fill colour is passed in explicitly.
        val fill = fillColor
        val alpha = Color.alpha(fill)
        val saved = Paint(paint)
        if (glow > 0f) {
            // Two stacked halos read as a glow rather than a drop shadow.
            paint.style = Paint.Style.FILL
            paint.color = fill
            for (pass in 0..1) {
                paint.setShadowLayer(6f + 26f * glow * (1 + pass), 0f, 0f, (glowColor and 0x00FFFFFF) or ((alpha * (0.55f + 0.45f * glow)).toInt().coerceIn(0, 255) shl 24))
                canvas.drawText(text, start, end, x, y.toFloat(), paint)
            }
            paint.clearShadowLayer()
        }
        if (stroke2Width > 0f) {
            paint.style = Paint.Style.STROKE
            paint.strokeWidth = (strokeWidth + stroke2Width) * 2
            paint.strokeJoin = Paint.Join.ROUND
            paint.color = (stroke2Color and 0x00FFFFFF) or (alpha shl 24)
            canvas.drawText(text, start, end, x, y.toFloat(), paint)
        }
        if (strokeWidth > 0f) {
            paint.style = Paint.Style.STROKE
            paint.strokeWidth = strokeWidth * 2
            paint.strokeJoin = Paint.Join.ROUND
            paint.color = (strokeColor and 0x00FFFFFF) or (alpha shl 24)
            canvas.drawText(text, start, end, x, y.toFloat(), paint)
        }
        paint.style = Paint.Style.FILL
        paint.color = fill
        if (gradient != null) {
            val a = Math.toRadians(gradient.angleDeg.toDouble())
            val dx = Math.cos(a).toFloat(); val dy = Math.sin(a).toFloat()
            val h = (bottom - top).toFloat()
            val half = Math.abs(gradient.lineWidth / 2 * dx) + Math.abs(h / 2 * dy)
            val cx = x + gradient.lineWidth / 2; val cy = (top + bottom) / 2f
            val to = (gradient.toColor and 0x00FFFFFF) or (alpha shl 24)
            paint.shader = LinearGradient(cx - dx * half, cy - dy * half, cx + dx * half, cy + dy * half, fill, to, Shader.TileMode.CLAMP)
        }
        if (shadow > 0f) paint.setShadowLayer(4f + 10f * shadow, 0f, 3f + 4f * shadow, Color.argb((200 * shadow).toInt().coerceIn(0, 255), 0, 0, 0))
        canvas.drawText(text, start, end, x, y.toFloat(), paint)
        if (underline) {
            val thick = (paint.textSize / 14f).coerceAtLeast(1f)
            val under = y + paint.textSize * 0.12f
            canvas.drawRect(x, under, x + paint.measureText(text, start, end), under + thick, paint)
        }
        paint.set(saved)
    }
}

/** Imported font files, loaded once. The bridge supplies [resolver] so only files inside the app's own storage load. */
object TitleFonts {
    @Volatile var resolver: ((String) -> java.io.File)? = null
    private val cache = java.util.concurrent.ConcurrentHashMap<String, Typeface>()
    /** The typeface for an imported font, or null when it is missing, outside the app, or not a valid font. */
    fun load(path: String): Typeface? {
        cache[path]?.let { return it }
        return try {
            val file = (resolver ?: return null)(path)
            if (!file.isFile || file.length() > 20_000_000L) return null
            Typeface.createFromFile(file).also { cache[path] = it }
        } catch (_: Exception) { null }
    }
}

/** One texture for all titles, rather than one GPU sampler for every clip. */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
private val REVEALING = setOf("typewriter", "letterByLetter", "wipe", "wordByWord", "kinetic")

class PikoTitleOverlay(private val specs: List<TitleSpec>, width: Int, height: Int, renderScale: Float = 1f) : TextOverlay() {
    init { require(renderScale.isFinite() && renderScale > 0f && renderScale <= 1f) }
    private val frameW = width
    private val frameH = height
    private val timing = TitleTiming(specs.map { it.window })

    private class Base(val wrapped: String, val sizePx: Int, val lineHeight: Int, val typeface: Typeface, val units: Int, val byWord: Boolean, val lineWidths: FloatArray,
        val wordRanges: List<IntRange>, val weight: Int, val indexMap: IntArray)

    private val bases = specs.map { spec ->
        require(spec.text.isNotBlank() && spec.text.length <= 120 && spec.text.lines().size <= 3)
        require(spec.size.isFinite() && spec.size in 24f..600f && spec.rotation.isFinite() && spec.rotation in -180f..180f)
        require(listOf(spec.x, spec.y).all { it.isFinite() && it in -1f..1f })
        val look = spec.look
        val typeface = typefaceFor(look, spec.bold)
        val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            textSize = spec.size * renderScale
            this.typeface = typeface
            letterSpacing = look.letterSpacing
        }
        var wrapped = wrap(spec.text, paint, width * 0.88f)
        while (wrapped.lines().size * (paint.fontMetrics.descent - paint.fontMetrics.ascent) * look.lineSpacing > height * 0.85f
            && paint.textSize > 24f * renderScale) {
            paint.textSize = (paint.textSize * 0.9f).coerceAtLeast(24f * renderScale)
            wrapped = wrap(spec.text, paint, width * 0.88f)
        }
        val byWord = look.animIn == "wordByWord" || look.animIn == "kinetic"
        // Widths of each full line, so a gradient stays put while the line is being revealed.
        val widths = wrapped.lines().map { paint.measureText(it) }.toFloatArray()
        Base(wrapped, paint.textSize.toInt(), ((paint.fontMetrics.descent - paint.fontMetrics.ascent) * look.lineSpacing).toInt(),
            typeface, TitleReveal.units(wrapped, byWord), byWord, widths,
            Regex("\\S+").findAll(wrapped).map { it.range }.toList(), look.weight ?: if (spec.bold) 700 else 400,
            TitleIndexMap.of(spec.text, wrapped))
    }

    private val cache = HashMap<Long, SpannableString>()

    private fun typefaceFor(look: TitleLook, bold: Boolean): Typeface {
        val family = look.fontFile?.let { TitleFonts.load(it) } ?: Typeface.create(TitleLook.FAMILIES.getValue(look.font), Typeface.NORMAL)
        return Typeface.create(family, look.weight ?: if (bold) 700 else 400, false)
    }

    /** Pixels an outline or glow reaches past the glyphs. None while letters are revealed one by one, since that would shift the line. */
    private fun padFor(look: TitleLook, stroke: Float, spec: TitleSpec, base: Base): Int {
        if (look.animIn in REVEALING) return 0
        val scale = (base.sizePx / spec.size.coerceAtLeast(1f)).coerceAtMost(1f)
        val strokeReach = stroke + look.stroke2Width * scale
        val glowReach = if (look.glow > 0f) 6f + 52f * look.glow else 0f
        val shadowReach = if (look.shadow > 0f) 8f + 14f * look.shadow else 0f
        return Math.ceil(maxOf(strokeReach, glowReach, shadowReach).toDouble()).toInt().coerceIn(0, 64)
    }

    private fun colorOf(spec: TitleSpec): Int = spec.look.colorArgb?.toInt() ?: when (spec.color) {
        "white" -> Color.WHITE
        "yellow" -> Color.rgb(255, 218, 105)
        "black" -> Color.rgb(16, 16, 16)
        else -> throw IllegalArgumentException("Invalid title color")
    }

    /** [visibleEnd] hides the tail (reveal); [trackingExtra] widens spacing (tracking animation). */
    private fun build(index: Int, visibleEnd: Int, trackingExtra: Float): SpannableString {
        val spec = specs[index]; val base = bases[index]; val look = spec.look
        return SpannableString(base.wrapped).apply {
            val flags = Spannable.SPAN_EXCLUSIVE_EXCLUSIVE
            val fill = colorOf(spec)
            setSpan(AbsoluteSizeSpan(base.sizePx), 0, length, flags)
            setSpan(TypefaceSpan(base.typeface), 0, length, flags)
            setSpan(ForegroundColorSpan(fill), 0, length, flags)
            if (look.letterSpacing != 0f || trackingExtra != 0f) setSpan(SpacingSpan(look.letterSpacing + trackingExtra), 0, length, flags)
            if (look.lineSpacing != 1f) setSpan(LineHeightSpan.Standard(base.lineHeight), 0, length, flags)
            setSpan(AlignmentSpan.Standard(Layout.Alignment.ALIGN_CENTER), 0, length, flags)
            if (spec.background) setSpan(BackgroundColorSpan(look.boxArgb?.toInt() ?: 0xB8000000.toInt()), 0, length, flags)
            // Styled letters: their own colour, weight and slant, size and underline.
            val runRanges = spec.runs.map { base.indexMap[it.start] until base.indexMap[it.end] }
            for ((n, r) in spec.runs.withIndex()) {
                val range = runRanges[n]
                if (range.isEmpty()) continue
                val a = range.first; val b = range.last + 1
                if (r.weight != null || r.italic) {
                    setSpan(TypefaceSpan(Typeface.create(base.typeface, r.weight ?: base.weight, r.italic)), a, b, flags)
                }
                if (r.scale != 1f) setSpan(RelativeSizeSpan(r.scale), a, b, flags)
                if (r.underline) setSpan(UnderlineSpan(), a, b, flags)
            }
            fun runAt(i: Int): Int = runRanges.indexOfFirst { i in it }
            // Per-word colours (karaoke and friends): later marks win. A transparent mark hides the word.
            val overrides = ArrayList<Triple<Int, Int, Int>>()
            for ((n, r) in spec.runs.withIndex()) {
                val range = runRanges[n]
                if (r.argb != null && !range.isEmpty()) overrides.add(Triple(range.first, range.last + 1, r.argb))
            }
            for (mark in spec.marks) for (w in mark.from until mark.to) {
                val r = base.wordRanges.getOrNull(w) ?: continue
                overrides.add(Triple(r.first, r.last + 1, mark.argb))
            }
            for ((a, b, c) in overrides) setSpan(ForegroundColorSpan(c), a, b, flags)
            fun colourAt(i: Int): Int? {
                var result: Int? = fill
                for ((a, b, c) in overrides) if (i in a until b) result = if (Color.alpha(c) == 0) null else c
                return result
            }
            if (look.strokeWidth > 0f || look.shadow > 0f || look.hasFinish) {
                // One span per line (a replacement run cannot contain a line break),
                // and only over the revealed text: a replacement draws itself regardless of colour spans.
                val stroke = look.strokeWidth * (base.sizePx / spec.size.coerceAtLeast(1f)).coerceAtMost(1f)
                var lineStart = 0
                var lineNo = 0
                while (lineStart < length) {
                    val lineEnd = base.wrapped.indexOf('\n', lineStart).let { if (it < 0) length else it }
                    val end = min(lineEnd, visibleEnd)
                    if (end > lineStart) {
                        val gradient = look.gradientArgb?.let { TitleGradient(it.toInt(), look.gradientAngle, base.lineWidths.getOrElse(lineNo) { 0f }) }
                        // Split where the colour or the letter style changes, so each piece is drawn in its own.
                        var segStart = lineStart
                        while (segStart < end) {
                            val colour = colourAt(segStart)
                            val run = runAt(segStart)
                            var segEnd = segStart + 1
                            while (segEnd < end && colourAt(segEnd) == colour && runAt(segEnd) == run) segEnd++
                            if (colour != null) {
                                val pad = padFor(look, stroke, spec, base)
                                setSpan(OutlineSpan(colour, stroke, look.strokeArgb.toInt(), look.shadow, gradient,
                                    look.stroke2Width * (base.sizePx / spec.size.coerceAtLeast(1f)).coerceAtMost(1f), look.stroke2Argb.toInt(),
                                    look.glow, look.glowArgb.toInt(), pad,
                                    if (segStart == lineStart) pad else 0, if (segEnd >= end) pad else 0,
                                    spec.runs.getOrNull(run)?.underline == true), segStart, segEnd, flags)
                            }
                            segStart = segEnd
                        }
                    }
                    lineNo++
                    lineStart = lineEnd + 1
                }
            }
            if (visibleEnd < length) setSpan(ForegroundColorSpan(Color.TRANSPARENT), visibleEnd, length, flags)
        }
    }

    private fun poseAt(index: Int, presentationTimeUs: Long): TitlePose {
        val w = specs[index].window
        return TitlePose.at(specs[index].look, (presentationTimeUs - w.startUs) / 1000, (w.endUs - w.startUs) / 1000,
            if (bases[index].byWord) bases[index].units else bases[index].units)
    }

    override fun getText(presentationTimeUs: Long): SpannableString {
        val index = timing.activeAt(presentationTimeUs).coerceAtLeast(0)
        val look = specs[index].look
        if (look.plain) return cache.getOrPut(index.toLong() shl 32) { build(index, Int.MAX_VALUE, 0f) }
        val pose = poseAt(index, presentationTimeUs)
        val base = bases[index]
        val reveals = look.animIn == "typewriter" || look.animIn == "letterByLetter" || look.animIn == "wipe" ||
            look.animIn == "wordByWord" || look.animIn == "kinetic"
        val end = if (reveals && pose.reveal < 1f)
            TitleReveal.endIndex(base.wrapped, TitleReveal.shown(pose.reveal, base.units), base.byWord) else Int.MAX_VALUE
        // Quantise tracking so a few cached variants serve the whole animation.
        val step = (pose.tracking / .35f * 8).toInt().coerceIn(0, 8)
        val key = (index.toLong() shl 32) or (step.toLong() shl 20) or end.coerceAtMost(0xFFFFF).toLong()
        return cache.getOrPut(key) { build(index, end, step / 8f * .35f) }
    }

    private var lastStraight: Bitmap? = null
    private var lastCurve = 0f
    private var lastPath: List<Float>? = null
    private var lastCurved: Bitmap? = null

    /**
     * A curved title is the straight picture bent onto an arc, and one on a drawn path is run along it; one bent
     * copy is kept while the text stays the same.
     */
    override fun getBitmap(presentationTimeUs: Long): Bitmap {
        val straight = super.getBitmap(presentationTimeUs)
        val index = timing.activeAt(presentationTimeUs).coerceAtLeast(0)
        val look = specs[index].look
        val path = look.path
        val curve = if (path != null) 0f else look.curve
        if (path == null && curve == 0f) return straight
        lastCurved?.let { if (straight === lastStraight && curve == lastCurve && path === lastPath) return it }
        val bent = if (path != null) TitlePath.bend(straight, path, frameW, frameH) else TitleCurve.bend(straight, curve)
        return bent.also { lastStraight = straight; lastCurve = curve; lastPath = path; lastCurved = it }
    }

    override fun getOverlaySettings(presentationTimeUs: Long): OverlaySettings {
        val index = timing.activeAt(presentationTimeUs)
        if (index < 0) return hidden
        val spec = specs[index]
        val keyed = !spec.keys.isEmpty
        if (spec.look.plain && !keyed) return plainSettings[index]
        val pose = poseAt(index, presentationTimeUs)
        var x = spec.x; var y = spec.y; var rotation = spec.rotation; var scale = pose.scale; var alpha = pose.alpha
        if (keyed) {
            val ms = spec.keyMs!!(presentationTimeUs)
            x = spec.keys.at("x", ms, x).coerceIn(-1f, 1f)
            y = spec.keys.at("y", ms, y).coerceIn(-1f, 1f)
            rotation = spec.keys.at("rotation", ms, rotation)
            scale *= spec.keys.at("scale", ms, 1f).coerceAtLeast(.01f)
            alpha *= spec.keys.at("opacity", ms, 1f)
        }
        return StaticOverlaySettings.Builder()
            .setBackgroundFrameAnchor((anchorX(spec, x) + pose.dx * 2f).coerceIn(-1f, 1f), (anchorY(spec, y) - pose.dy * 2f).coerceIn(-1f, 1f))
            .setOverlayFrameAnchor(if (spec.centered) 0f else x, if (spec.centered) 0f else -y)
            .setScale(scale, scale)
            .setRotationDegrees(-rotation)
            .setAlphaScale(alpha.coerceIn(0f, 1f)).build()
    }

    private fun anchorX(spec: TitleSpec, x: Float = spec.x) = if (spec.centered) x else x * 0.9f
    private fun anchorY(spec: TitleSpec, y: Float = spec.y) = if (spec.centered) -y else -y * 0.9f

    private val plainSettings = specs.map {
        StaticOverlaySettings.Builder().setBackgroundFrameAnchor(anchorX(it), anchorY(it))
            .setOverlayFrameAnchor(if (it.centered) 0f else it.x, if (it.centered) 0f else -it.y).setRotationDegrees(-it.rotation).build()
    }
    private val hidden = StaticOverlaySettings.Builder().setAlphaScale(0f).build()

    private fun wrap(value: String, paint: TextPaint, width: Float): String = value.lines().joinToString("\n") { line ->
        val output = mutableListOf<String>()
        var rest = line
        while (rest.isNotEmpty()) {
            var count = paint.breakText(rest, true, width, null).coerceAtLeast(1)
            if (count < rest.length) {
                if (Character.isHighSurrogate(rest[count - 1])) count = (count - 1).coerceAtLeast(2)
                val space = rest.lastIndexOf(' ', count - 1)
                if (space > 0) count = space
            }
            output.add(rest.take(count))
            rest = rest.drop(count).trimStart()
        }
        output.joinToString("\n")
    }
}
