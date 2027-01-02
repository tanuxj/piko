package app.piko.piko

import android.app.Activity
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.media.MediaPlayer
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.StatFs
import android.provider.MediaStore
import android.view.View
import androidx.media3.common.MediaItem
import androidx.media3.common.C
import androidx.media3.common.SpeedParameters
import androidx.media3.common.audio.SpeedProvider
import androidx.media3.common.audio.DefaultGainProvider
import androidx.media3.common.audio.GainProcessor
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.ExperimentalApi
import androidx.media3.common.util.UnstableApi
import androidx.media3.common.Effect
import androidx.media3.effect.OverlayEffect
import androidx.media3.effect.ndk.HardwareBufferJni
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.CompositionPlayer
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.VideoEncoderSettings
import androidx.media3.transformer.AudioEncoderSettings
import androidx.media3.ui.PlayerView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.CancellationException
import kotlin.math.abs
import kotlin.math.min

@androidx.annotation.OptIn(markerClass = [UnstableApi::class, ExperimentalApi::class])
class PikoMediaBridge(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private val channel = MethodChannel(messenger, "piko/media")
    private val eventChannel = EventChannel(messenger, "piko/media/events")
    private val handler = Handler(Looper.getMainLooper())
    private val exportThread = HandlerThread("PikoExport").apply { start() }
    private val exportHandler = Handler(exportThread.looper)
    private val worker = Executors.newSingleThreadExecutor()
    /** Speech work is long, so it gets its own thread and never queues behind waveforms or reversing. */
    private val speechWorker = Executors.newSingleThreadExecutor()
    private val synth = SpeechSynth(activity)
    private val speechCancel = java.util.concurrent.atomic.AtomicBoolean(false)
    private val proxyCancel = java.util.concurrent.atomic.AtomicBoolean(false)
    private val matteCancel = java.util.concurrent.atomic.AtomicBoolean(false)
    private val trackCancel = java.util.concurrent.atomic.AtomicBoolean(false)
    private val steadyCancel = java.util.concurrent.atomic.AtomicBoolean(false)
    private val waveforms=WaveformService(activity.cacheDir)
    private var sink: EventChannel.EventSink? = null
    private var player: CompositionPlayer? = null
    private var playerListener: Player.Listener? = null
    private var previewView: PlayerView? = null
    private var transformer: Transformer? = null
    @Volatile private var exportResult: MethodChannel.Result? = null
    private var outputFile: File? = null
    private var hasComposition = false
    private var disposed = false
    private val progressHolder = ProgressHolder()
    private val pendingSeek = LatestPreviewSeek()
    private var previewGeneration = 0L
    private var previewDurationMs = 0L
    private var multiplePreviewInputs = false
    private var firstFrameReady = false
    private var awaitingFrameMs: Long? = null
    private var previewRequestId = 0L
    private val seekRunnable = Runnable { dispatchSeek() }

    private fun emitState() {
        val current = player ?: return
        if (!hasComposition) return
        val ended = hasComposition && (current.playbackState == Player.STATE_ENDED ||
            (previewDurationMs > 1 && current.currentPosition >= previewDurationMs-1))
        emit(mapOf("type" to "state", "requestId" to previewRequestId, "positionMs" to
            (pendingSeek.positionMs ?: if (hasComposition) current.currentPosition.coerceIn(0, previewDurationMs) else 0L),
            "playing" to (current.playWhenReady && !ended), "ended" to ended,
            "loading" to (hasComposition && (pendingSeek.positionMs != null || current.playbackState == Player.STATE_BUFFERING ||
                (multiplePreviewInputs && (!firstFrameReady || awaitingFrameMs != null))))))
    }

    private fun dispatchSeek() {
        handler.removeCallbacks(seekRunnable)
        val target = pendingSeek.take() ?: return
        val current = player ?: return
        if (!hasComposition) return
        awaitingFrameMs = target
        current.seekTo(target.coerceAtMost((previewDurationMs-1).coerceAtLeast(0)))
        android.util.Log.d("PikoMedia", "Preview seek: $target ms")
        emitState()
    }

    private fun onPreviewFrame(generation: Long, timeUs: Long) {
        handler.post {
            if (generation != previewGeneration || disposed || !hasComposition) return@post
            val wasReady = firstFrameReady
            val wasAwaiting = awaitingFrameMs
            firstFrameReady = true
            val target = awaitingFrameMs
            if (target != null && (abs(timeUs/1000-target) <= 300 ||
                    (player?.playWhenReady == true && timeUs/1000 >= target))) awaitingFrameMs = null
            if (!wasReady || wasAwaiting != awaitingFrameMs) emitState()
        }
    }

    val previewFactory = object : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
        override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
            releasePlayer()
            previewBufferSize = null
            val preview = PlayerView(context).apply {
                useController = false
                setBackgroundColor(android.graphics.Color.BLACK)
            }
            // Panels resize the preview but keep its shape. With a fixed buffer size
            // the system scales the picture already shown to the new size; a paused
            // player would otherwise leave it at the old size and offset until the
            // next frame. Only a new shape gets a new buffer size.
            (preview.videoSurfaceView as? android.view.SurfaceView)?.let { view ->
                view.addOnLayoutChangeListener { _, left, top, right, bottom, _, _, _, _ ->
                    fixedPreviewSize(right - left, bottom - top, view.resources.displayMetrics.widthPixels)
                        ?.let { (w, h) -> view.holder.setFixedSize(w, h) }
                }
            }
            previewView = preview
            createPlayer()
            return object : PlatformView {
                override fun getView(): View = preview
                override fun dispose() {
                    if (previewView === preview) {
                        releasePlayer()
                        previewView = null
                    }
                }
            }
        }
    }

    private val ticker = object : Runnable {
        override fun run() {
            if (disposed) return
            emitState()
            exportHandler.post {
                transformer?.let {
                    val available = it.getProgress(progressHolder) == Transformer.PROGRESS_STATE_AVAILABLE
                    val progress = if (available) progressHolder.progress / 100.0 else null
                    handler.post { emit(mapOf("type" to "exportProgress", "progress" to progress)) }
                }
            }
            handler.postDelayed(this, 150)
        }
    }

    init {
        channel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
        TitleFonts.resolver = { ownedFile(it) }
        handler.post(ticker)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) { sink = events }
    override fun onCancel(arguments: Any?) { sink = null }
    private fun emit(event: Map<String, Any?>) { if (!disposed) sink?.success(event) }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "waveform" -> {
                    val file=ownedFile(requireNotNull(call.argument<String>("path")))
                    require(file.isFile)
                    val duration=checkNotNull(call.argument<Number>("durationMs")).toLong()
                    require(duration > 0 && duration <= Long.MAX_VALUE/1000)
                    waveforms.load(file,duration*1000) { outcome -> handler.post {
                        if (!disposed) outcome.fold(
                            onSuccess={ result.success(it) },
                            onFailure={ result.error(if(it is CancellationException) "WAVEFORM_CANCELLED" else "WAVEFORM_ERROR",
                                "Waveform could not be prepared.",null) })
                    } }
                }
                "cancelWaveforms" -> waveforms.cancelAndDrain { handler.post { if(!disposed) result.success(null) } }
                "probe" -> probe(call, result)
                "previewSound" -> {
                    val file = ownedFile(requireNotNull(call.argument<String>("path")))
                    require(file.isFile) { "That sound is not available." }
                    stopSoundPreview()
                    val player = MediaPlayer()
                    try {
                        player.setDataSource(file.path)
                        player.setOnCompletionListener { done -> if (soundPreview === done) stopSoundPreview() }
                        player.setOnErrorListener { failed, _, _ -> if (soundPreview === failed) stopSoundPreview(); true }
                        player.prepare()
                        player.start()
                        soundPreview = player
                    } catch (error: Exception) {
                        player.release()
                        throw error
                    }
                    result.success(null)
                }
                "stopSoundPreview" -> { stopSoundPreview(); result.success(null) }
                "extractAudio" -> {
                    check(exportResult == null) { "Finish export before extracting audio." }
                    val source = ownedFile(requireNotNull(call.argument<String>("path")))
                    val target = ownedFile(requireNotNull(call.argument<String>("targetPath")))
                    worker.execute {
                        try {
                            AudioExtractor.extract(source, target)
                            handler.post { if (!disposed) result.success(null) else target.delete() }
                        } catch (error: Exception) {
                            target.delete()
                            handler.post { if (!disposed) result.error("EXTRACT_ERROR", error.message ?: "Audio extraction failed.", null) }
                        }
                    }
                }
                "ttsVoices" -> {
                    synth.voices { list ->
                        if (disposed) return@voices
                        if (list == null) result.error("TTS_ERROR", "This phone has no text-to-speech engine installed.", null)
                        else result.success(list.map { mapOf("name" to it.name, "tag" to it.tag, "label" to it.label, "offline" to it.offline, "quality" to it.quality) })
                    }
                }
                "ttsSpeak" -> {
                    synth.speak(requireNotNull(call.argument<String>("text")), call.argument<String>("voice"),
                        (call.argument<Number>("rate") ?: 1.0).toFloat(), (call.argument<Number>("pitch") ?: 1.0).toFloat()) { error ->
                        if (!disposed) { if (error == null) result.success(null) else result.error("TTS_ERROR", error.message ?: "The voice could not speak.", null) }
                    }
                }
                "ttsStop" -> { synth.stop(); result.success(null) }
                "ttsSynthesize" -> {
                    check(exportResult == null) { "Finish export before making a voice." }
                    val target = ownedFile(requireNotNull(call.argument<String>("targetPath")))
                    synth.synthesize(requireNotNull(call.argument<String>("text")), call.argument<String>("voice"),
                        (call.argument<Number>("rate") ?: 1.0).toFloat(), (call.argument<Number>("pitch") ?: 1.0).toFloat(), target) { error ->
                        if (disposed) { target.delete(); return@synthesize }
                        if (error == null && target.isFile && target.length() > 44) result.success(null)
                        else { target.delete(); result.error("TTS_ERROR", error?.message ?: "The voice produced no sound.", null) }
                    }
                }
                "speechModels" -> {
                    val root = activity.filesDir
                    result.success(SpeechModels.all.map {
                        mapOf("id" to it.id, "label" to it.label, "bytes" to it.bytes, "installed" to SpeechModels.installed(root, it))
                    })
                }
                "deleteSpeechModel" -> {
                    SpeechModels.delete(activity.filesDir, SpeechModels.find(requireNotNull(call.argument<String>("id"))))
                    result.success(null)
                }
                "cancelSpeech" -> { speechCancel.set(true); result.success(null) }
                "downloadSpeechModel" -> {
                    val model = SpeechModels.find(requireNotNull(call.argument<String>("id")))
                    speechCancel.set(false)
                    speechWorker.execute {
                        try {
                            SpeechModels.download(activity.filesDir, model, speechCancel) { p ->
                                handler.post { emit(mapOf("type" to "speechModel", "id" to model.id, "progress" to p.toDouble())) }
                            }
                            handler.post { if (!disposed) result.success(null) }
                        } catch (error: SpeechDecoder.CancelledException) {
                            handler.post { if (!disposed) result.error("CANCELLED", "Cancelled.", null) }
                        } catch (error: Exception) {
                            handler.post { if (!disposed) result.error("SPEECH_ERROR", error.message ?: "The language pack could not be downloaded.", null) }
                        }
                    }
                }
                "transcribe" -> {
                    check(exportResult == null) { "Finish export before making captions." }
                    val model = SpeechModels.find(requireNotNull(call.argument<String>("id")))
                    check(SpeechModels.installed(activity.filesDir, model)) { "Download the ${model.label} language pack first." }
                    val source = ownedFile(requireNotNull(call.argument<String>("path")))
                    val startMs = requireNotNull(call.argument<Number>("startMs")).toLong()
                    val endMs = requireNotNull(call.argument<Number>("endMs")).toLong()
                    require(startMs >= 0 && endMs > startMs) { "Choose a part of the clip to listen to." }
                    speechCancel.set(false)
                    speechWorker.execute {
                        try {
                            val transcript = SpeechTranscriber.transcribe(
                                SpeechModels.dir(activity.filesDir, model), source,
                                startMs * 1000, endMs * 1000, speechCancel,
                            ) { p -> handler.post { emit(mapOf("type" to "speech", "progress" to p.toDouble())) } }
                            handler.post {
                                if (!disposed) result.success(mapOf("offsetUs" to transcript.offsetUs, "results" to transcript.results))
                            }
                        } catch (error: SpeechDecoder.CancelledException) {
                            handler.post { if (!disposed) result.error("CANCELLED", "Cancelled.", null) }
                        } catch (error: Throwable) {
                            handler.post { if (!disposed) result.error("SPEECH_ERROR", error.message ?: "The speech could not be recognised.", null) }
                        }
                    }
                }
                "reverseClip" -> {
                    check(exportResult == null) { "Finish export before reversing a clip." }
                    val source = ownedFile(requireNotNull(call.argument<String>("path")))
                    val target = ownedFile(requireNotNull(call.argument<String>("targetPath")))
                    val startMs = requireNotNull(call.argument<Number>("startMs")).toLong()
                    val endMs = requireNotNull(call.argument<Number>("endMs")).toLong()
                    val hasVideo = call.argument<Boolean>("video") ?: true
                    require(startMs >= 0 && endMs > startMs) { "Choose a part of the clip to reverse." }
                    worker.execute {
                        try {
                            ClipReverser.reverse(activity, source, target, startMs, endMs, hasVideo)
                            handler.post { if (!disposed) result.success(null) else target.delete() }
                        } catch (error: Exception) {
                            target.delete()
                            handler.post { if (!disposed) result.error("REVERSE_ERROR", error.message ?: "The clip could not be reversed.", null) }
                        }
                    }
                }
                "cancelTrack" -> { trackCancel.set(true); result.success(null) }
                "cancelStabilize" -> { steadyCancel.set(true); result.success(null) }
                "stabilize" -> {
                    check(exportResult == null) { "Finish export before steadying a clip." }
                    val source = ownedFile(requireNotNull(call.argument<String>("path")))
                    val startMs = requireNotNull(call.argument<Number>("startMs")).toLong()
                    val endMs = requireNotNull(call.argument<Number>("endMs")).toLong()
                    steadyCancel.set(false)
                    worker.execute {
                        try {
                            val found = Stabilizer.analyse(activity, source, startMs, endMs, steadyCancel) { p ->
                                handler.post { emit(mapOf("type" to "stabilize", "progress" to p.toDouble())) }
                            }
                            val out = mapOf(
                                "aspect" to found.aspect,
                                "path" to found.path.map { listOf(it.ms, it.x, it.y, it.a) },
                                "zooms" to found.zooms.entries.associate { it.key.id to it.value },
                            )
                            handler.post { if (!disposed) result.success(out) }
                        } catch (error: MatteMaker.CancelledException) {
                            handler.post { if (!disposed) result.error("CANCELLED", "Cancelled.", null) }
                        } catch (error: Throwable) {
                            handler.post { if (!disposed) result.error("STABILIZE_ERROR", error.message ?: "Steadying failed.", null) }
                        }
                    }
                }
                "trackMotion" -> {
                    check(exportResult == null) { "Finish export before tracking." }
                    val source = ownedFile(requireNotNull(call.argument<String>("path")))
                    @Suppress("UNCHECKED_CAST")
                    val transform = call.argument<Map<String, Any?>>("transform")
                    val anim = PropTracks.fromMap(call.argument<Any?>("anim"))
                    val width = requireNotNull(call.argument<Number>("width")).toInt()
                    val height = requireNotNull(call.argument<Number>("height")).toInt()
                    val duration = requireNotNull(call.argument<Number>("sourceDurationMs")).toLong()
                    val startMs = requireNotNull(call.argument<Number>("startMs")).toLong()
                    val endMs = requireNotNull(call.argument<Number>("endMs")).toLong()
                    val box = requireNotNull(call.argument<Map<String, Any?>>("box"))
                    fun side(key: String) = requireNotNull(box[key] as? Number) { "Choose what to follow." }.toFloat()
                    require(width in 16..8192 && height in 16..8192) { "Invalid canvas size." }
                    val shape = call.argument<Boolean>("shape") == true
                    trackCancel.set(false)
                    worker.execute {
                        try {
                            val found = MotionTrack.track(activity, source, transform, anim, width, height, duration, startMs, endMs,
                                side("x"), side("y"), side("w"), side("h"), trackCancel, shape) { p ->
                                handler.post { emit(mapOf("type" to "track", "progress" to p.toDouble())) }
                            }
                            val out = mapOf(
                                "samples" to found.samples.map {
                                    if (shape) listOf(it.ms, it.x.toDouble(), it.y.toDouble(), it.score.toDouble(), it.scale.toDouble(), it.rot.toDouble())
                                    else listOf(it.ms, it.x.toDouble(), it.y.toDouble(), it.score.toDouble())
                                },
                                "shape" to shape,
                                "lostAtMs" to found.lostAtMs,
                            )
                            handler.post { if (!disposed) result.success(out) }
                        } catch (error: MatteMaker.CancelledException) {
                            handler.post { if (!disposed) result.error("CANCELLED", "Cancelled.", null) }
                        } catch (error: Throwable) {
                            handler.post { if (!disposed) result.error("TRACK_ERROR", error.message ?: "Tracking failed.", null) }
                        }
                    }
                }
                "cancelMatte" -> { matteCancel.set(true); result.success(null) }
                "makeMatte" -> {
                    check(exportResult == null) { "Finish export before removing a background." }
                    val source = ownedFile(requireNotNull(call.argument<String>("path")))
                    val target = ownedFile(requireNotNull(call.argument<String>("targetPath")))
                    val startMs = requireNotNull(call.argument<Number>("startMs")).toLong()
                    val endMs = requireNotNull(call.argument<Number>("endMs")).toLong()
                    matteCancel.set(false)
                    worker.execute {
                        try {
                            MatteMaker.make(activity, source, target, startMs, endMs, matteCancel) { p ->
                                handler.post { emit(mapOf("type" to "matte", "progress" to p.toDouble())) }
                            }
                            handler.post { if (!disposed) result.success(null) else target.delete() }
                        } catch (error: MatteMaker.CancelledException) {
                            target.delete()
                            handler.post { if (!disposed) result.error("CANCELLED", "Cancelled.", null) }
                        } catch (error: Throwable) {
                            target.delete()
                            handler.post { if (!disposed) result.error("MATTE_ERROR", error.message ?: "The background could not be removed.", null) }
                        }
                    }
                }
                "cancelProxy" -> { proxyCancel.set(true); result.success(null) }
                "makeProxy" -> {
                    check(exportResult == null) { "Finish export before making preview copies." }
                    val source = ownedFile(requireNotNull(call.argument<String>("path")))
                    val target = ownedFile(requireNotNull(call.argument<String>("targetPath")))
                    proxyCancel.set(false)
                    worker.execute {
                        try {
                            ProxyMaker.make(activity, source, target, proxyCancel) { p ->
                                handler.post { emit(mapOf("type" to "proxy", "progress" to p.toDouble())) }
                            }
                            handler.post { if (!disposed) result.success(null) else target.delete() }
                        } catch (error: ProxyMaker.CancelledException) {
                            handler.post { if (!disposed) result.error("CANCELLED", "Cancelled.", null) }
                        } catch (error: Exception) {
                            handler.post { if (!disposed) result.error("PROXY_ERROR", error.message ?: "The preview copy could not be made.", null) }
                        }
                    }
                }
                "freezeFrame" -> {
                    check(exportResult == null) { "Finish export before freezing a frame." }
                    val source = ownedFile(requireNotNull(call.argument<String>("path")))
                    val target = ownedFile(requireNotNull(call.argument<String>("targetPath")))
                    val rawTime = requireNotNull(call.argument<Number>("sourceMs"))
                    val time = rawTime.toLong()
                    require(rawTime.toDouble().isFinite() && time >= 0 && rawTime.toDouble() == time.toDouble())
                    worker.execute {
                        try {
                            val metadata = FreezeFrameExtractor.extract(source, target, time)
                            handler.post {
                                if (!disposed) result.success(metadata) else target.delete()
                            }
                        } catch (error: Exception) {
                            handler.post { if (!disposed) result.error("FREEZE_ERROR", error.message ?: "Frame extraction failed.", null) }
                        }
                    }
                }
                "load" -> {
                    check(exportResult == null) { "Finish or cancel export before editing." }
                    checkNotNull(previewView) { "Preview is not ready." }
                    previewRequestId = call.argument<Number>("requestId")?.toLong() ?: 0
                    val clips = call.argument<List<Map<String, Any?>>>("clips") ?: emptyList()
                    val nextComposition = if (clips.isEmpty()) null else composition(call)
                    // Keep the last picture while an edited composition prepares.
                    // Clearing the timeline must still clear the picture.
                    previewView?.setKeepContentOnPlayerReset(clips.isNotEmpty())
                    // A revision owns its player. Retired sequence release callbacks
                    // must never turn into errors on the new preview.
                    val current = createPlayer(nextComposition?.let(::requiresCompositor) ?: false)
                    if (nextComposition != null) {
                        previewDurationMs = TransitionTimeline.fromClips(clips).durationMs
                        current.setComposition(nextComposition,
                            (call.argument<Number>("positionMs")?.toLong() ?: 0).coerceIn(0, previewDurationMs.coerceAtLeast(1)-1))
                        hasComposition = true
                        current.prepare()
                    }
                    emitState()
                    result.success(null)
                }
                "play" -> {
                    val current = checkNotNull(player) { "Preview is not ready." }
                    check(hasComposition) { "Import a video before playing." }
                    dispatchSeek()
                    current.setScrubbingModeEnabled(false)
                    if (current.playbackState == Player.STATE_ENDED || current.currentPosition >= previewDurationMs-1) {
                        awaitingFrameMs = 0
                        current.seekTo(0)
                    }
                    current.play()
                    emitState()
                    result.success(null)
                }
                "pause" -> { pause(); result.success(null) }
                "audioLevels" -> result.success(AudioMeter.drain())
                "scopes" -> result.success(ScopeBus.poll(System.currentTimeMillis()))
                "deviceProfile" -> {
                    val manager = activity.getSystemService(android.content.Context.ACTIVITY_SERVICE) as android.app.ActivityManager
                    result.success(mapOf("lowRam" to manager.isLowRamDevice, "memoryClassMb" to manager.memoryClass,
                        "cores" to Runtime.getRuntime().availableProcessors()))
                }
                "exportSupport" -> {
                    val w = requireNotNull(call.argument<Number>("width")).toInt()
                    val h = requireNotNull(call.argument<Number>("height")).toInt()
                    val fps = call.argument<Number>("fps")?.toInt() ?: 30
                    result.success(ExportSupport.resolutions(w, h, fps))
                }
                "seek" -> {
                    if (hasComposition) {
                        val current = checkNotNull(player)
                        val target = (call.argument<Number>("positionMs")?.toLong() ?: 0).coerceIn(0, previewDurationMs)
                        if (pendingSeek.offer(target, current.currentPosition)) {
                            handler.removeCallbacks(seekRunnable)
                            if (current.isScrubbingModeEnabled) dispatchSeek() else handler.postDelayed(seekRunnable, 90)
                        }
                        emitState()
                    }
                    result.success(null)
                }
                "beginScrub" -> {
                    handler.removeCallbacks(seekRunnable)
                    pendingSeek.clear()
                    pause()
                    if (hasComposition) player?.setScrubbingModeEnabled(true)
                    result.success(null)
                }
                "endScrub" -> {
                    if (hasComposition) {
                        val current = checkNotNull(player)
                        val target = (call.argument<Number>("positionMs")?.toLong() ?: 0).coerceIn(0, previewDurationMs)
                        pendingSeek.offer(target, current.currentPosition)
                        dispatchSeek()
                        current.setScrubbingModeEnabled(false)
                        emitState()
                    }
                    result.success(null)
                }
                "export" -> {
                    pause()
                    // A paused preview still owns decoder and surface buffers.
                    // Export gets those resources; Dart reloads preview afterward.
                    releasePlayer()
                    exportHandler.post {
                        try { startExport(call, result) }
                        catch (error: Exception) {
                            handler.post { result.error("EXPORT_ERROR", error.message, null) }
                        }
                    }
                }
                "cancelExport" -> exportHandler.post {
                    try {
                        cancelExport()
                        handler.post { result.success(null) }
                    } catch (error: Exception) {
                        handler.post { result.error("EXPORT_ERROR", error.message, null) }
                    }
                }
                "saveCover" -> {
                    val source = ownedFile(requireNotNull(call.argument<String>("path")))
                    require(source.extension.lowercase() == "png") { "Only a PNG cover can be saved." }
                    val name = requireNotNull(call.argument<String>("name")).replace(Regex("[^A-Za-z0-9 _-]"), "").trim().take(40).ifEmpty { "cover" }
                    worker.execute {
                        try {
                            val displayName = "$name-cover-${System.currentTimeMillis()}.png"
                            val values = ContentValues().apply {
                                put(MediaStore.Images.Media.DISPLAY_NAME, displayName)
                                put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                                put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/Piko")
                                put(MediaStore.Images.Media.IS_PENDING, 1)
                            }
                            val resolver = activity.contentResolver
                            val uri = requireNotNull(resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)) { "Could not create the cover image." }
                            try {
                                requireNotNull(resolver.openOutputStream(uri)).use { out -> source.inputStream().use { it.copyTo(out) } }
                                resolver.update(uri, ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) }, null, null)
                            } catch (error: Exception) { resolver.delete(uri, null, null); throw error }
                            handler.post { if (!disposed) result.success(mapOf("location" to "Pictures/Piko/$displayName")) }
                        } catch (error: Exception) {
                            handler.post { if (!disposed) result.error("COVER_ERROR", error.message ?: "Cover could not be saved.", null) }
                        }
                    }
                }
                "share" -> {
                    val uri = Uri.parse(requireNotNull(call.argument<String>("uri")))
                    require(uri.scheme == "content" && uri.authority == "media") { "Invalid exported video." }
                    activity.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).apply {
                        type = if (call.argument<Boolean>("audio") == true) "audio/*" else "video/mp4"
                        putExtra(Intent.EXTRA_STREAM, uri)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }, if (call.argument<Boolean>("audio") == true) "Share your Piko audio" else "Share your Piko video"))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (error: Exception) {
            result.error("MEDIA_ERROR", error.message ?: "Media operation failed.", null)
        }
    }

    private fun ownedFile(path: String): File {
        val file = File(path).canonicalFile
        val root = File(activity.applicationInfo.dataDir).canonicalFile
        require(file.path.startsWith(root.path + File.separator)) { "Media must be imported into Piko first." }
        return file
    }

    /** The short player behind the sound-effects library's preview button; separate from the timeline player. */
    private var soundPreview: MediaPlayer? = null

    private fun stopSoundPreview() {
        val player = soundPreview ?: return
        soundPreview = null
        try { player.stop() } catch (_: Exception) { }
        player.release()
    }

    private fun probe(call: MethodCall, result: MethodChannel.Result) {
        val file = ownedFile(requireNotNull(call.argument<String>("path")))
        val thumbnail = ownedFile(requireNotNull(call.argument<String>("thumbnailPath")))
        val audioOnly = call.argument<String>("kind") == "audio"
        if (call.argument<String>("kind") == "image") {
            worker.execute {
                try {
                    val details = PhotoProbe.read(file, thumbnail)
                    handler.post { if (!disposed) result.success(details) }
                } catch (error: Exception) {
                    handler.post { if (!disposed) result.error("UNSUPPORTED_MEDIA", error.message ?: "This picture could not be read.", null) }
                }
            }
            return
        }
        worker.execute {
            try {
                val metadata = MediaMetadataRetriever()
                val details = try {
                    metadata.setDataSource(file.path)
                    val duration = metadata.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0
                    val width = metadata.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
                    val height = metadata.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
                    val rotation = metadata.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
                    if (audioOnly) {
                        require(duration > 0 && metadata.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO) == "yes") {
                            "No supported audio track was found."
                        }
                    } else {
                        require(duration > 0 && width > 0 && height > 0) { "No supported video track was found." }
                    }
                    val frame = if (audioOnly) null else metadata.getScaledFrameAtTime(0, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, 480, 480)
                    frame?.let {
                        try { thumbnail.outputStream().use { stream -> it.compress(Bitmap.CompressFormat.JPEG, 80, stream) } }
                        finally { it.recycle() }
                    }
                    mapOf("durationMs" to duration, "width" to if (rotation % 180 == 0) width else height,
                        "height" to if (rotation % 180 == 0) height else width)
                } finally { metadata.release() }
                handler.post { if (!disposed) result.success(details) }
            } catch (error: Exception) {
                handler.post { if (!disposed) result.error("UNSUPPORTED_MEDIA", error.message, null) }
            }
        }
    }

    // Preview and export share this builder, including source trim and output framing.
    private fun composition(call: MethodCall): Composition {
        val exporting = call.method == "export"
        val options = ExportOptions.fromMap(if (exporting) call.argument<Any?>("exportOptions") else null)
        val audioOnly = exporting && options.audioOnly
        val canvas = PreviewCanvas.forOutput(requireNotNull(call.argument<Number>("width")).toInt(),
            requireNotNull(call.argument<Number>("height")).toInt(), preview = !exporting,
            quality = call.argument<String>("previewQuality") ?: "clear", resolution = options.resolution)
        val width = canvas.width
        val height = canvas.height
        val clips = requireNotNull(call.argument<List<Map<String, Any?>>>("clips"))
        require(clips.isNotEmpty()) { "There are no clips to export." }
        val askedVolume = (call.argument<Number>("originalAudioVolume")?.toFloat() ?: 1f)
        require(askedVolume.isFinite() && askedVolume in 0f..1f) { "Invalid original audio volume." }
        // A stem keeps one group of sounds: the others are left out after the mix is planned, so music
        // stays ducked under the voice-over even in a music-only stem.
        val stemOptions = if (audioOnly) options else ExportOptions()
        val originalVolume = if (stemOptions.hears("clips")) askedVolume else 0f
        val timing = TransitionTimeline.fromClips(clips)
        val overlays = OverlayPlan.readAll(call.argument<Any?>("overlays"), width, height, timing.durationUs)
            .filter { it.visibleUs > 0 && (it.opacity > 0 || it.volume > 0) }
            // An audio-only mix has no use for a layer that makes no sound.
            .filter { !audioOnly || (stemOptions.hears("layers") && it.volume > 0f && hasAudioTrack(ownedFile(it.path))) }
        val videoDurationMs = timing.durationMs
        val audioTracks = listOf("audioClips", "voiceClips").associateWith {
            AudioSequencePlan.read(call.argument<Any?>(it), videoDurationMs)
        }
        audioTracks.values.flatten().forEach {
            require(ownedFile(it.path).isFile) { "An audio source is missing. Reimport it before continuing." }
        }
        val ducking = DuckingPlan.create(DuckingSettings.fromMap(call.argument<Any?>("ducking")),
            audioTracks.getValue("voiceClips"), videoDurationMs)
        val titles = mutableListOf<TitleSpec>()
        val items = clips.mapIndexed { index, clip ->
            val file = ownedFile(clip["path"] as String)
            require(file.isFile) { "A source video is missing. Reimport it before continuing." }
            val source = VideoSourceSpec.fromMap(clip)
            val sourceIn = source.sourceInMs
            val sourceOut = source.sourceOutMs
            val duration = source.sourceDurationMs
            val clipStartMs = timing.startsMs[index]
            val clipStartUs = timing.startsUs[index]
            val speed = ClipTime.fromClip(clip)
            val clipTitles = mutableListOf<TitleSpec>()
            val clock = ClipClock(clipStartUs, sourceIn, speed)
            @Suppress("UNCHECKED_CAST")
            val transform = clip["transform"] as? Map<String, Any?>
            @Suppress("UNCHECKED_CAST")
            val color = clip["color"] as? Map<String, Any?>
            @Suppress("UNCHECKED_CAST")
            (clip["title"] as? Map<String, Any?>)?.let { title ->
                val titleIn = (title["sourceInMs"] as Number).toLong()
                val titleOut = (title["sourceOutMs"] as Number).toLong()
                require(titleIn >= 0 && titleOut > titleIn && titleOut <= duration)
                TitleTiming.intersect(clipStartMs, sourceIn, sourceOut, titleIn, titleOut, speed, clipStartUs)?.let { window ->
                    val spec = TextPlan.spec(title, window) { t -> clock.sourceMs(t) }
                    if (timing.hasDissolves || overlays.isNotEmpty()) clipTitles.add(spec) else titles.add(spec)
                }
            }
            val mediaBuilder = MediaItem.Builder().setUri(Uri.fromFile(file))
            if (source.image) mediaBuilder.setImageDurationMs(source.selectedDurationMs).setMimeType(PhotoProbe.mimeFor(file))
            else mediaBuilder.setClippingConfiguration(MediaItem.ClippingConfiguration.Builder()
                .setStartPositionMs(sourceIn).setEndPositionMs(sourceOut).build())
            val media = mediaBuilder.build()
            @Suppress("UNCHECKED_CAST")
            val fx = ClipFx.fromMap(clip["fx"] as? Map<String, Any?>)
            @Suppress("UNCHECKED_CAST")
            val grade = ClipGrade.fromMap(clip["grade"] as? Map<String, Any?>) { ownedFile(it).path }
            val gradeKeys = GradeKeys.read(clip["gradeKeys"]) { ownedFile(it).path }
            val anim = PropTracks.fromMap(clip["anim"])
            val steady = Stabilizer.read(clip["steady"])?.let { listOf(Stabilizer.effect(it, clock)) } ?: emptyList()
            val videoEffects = (steady + PikoVisuals.color(color, anim, clock) + PikoFx.look(fx) + PikoFx.grade(grade, anim, clock, gradeKeys) + Compositing.qualifier(ClipQualifier.fromMap(clip["qual"])) + PikoVisuals.transform(transform, width, height,
                clipStartMs, sourceIn, duration, speed, clipStartUs, anim, motionBlur = true) +
                PikoFx.finish(fx, width, height, 1000L + index, EffectInstance.listFromJson(clip["stack"]), anim, clock)).toMutableList()
            // The matte was made from the source picture, so it goes before crop, rotation, fit and pan.
            Cutout.fromMap(clip["cutout"]) { ownedFile(it) }?.let { videoEffects.add(0, MatteFx(it, clock, premultiply = true)) }
            videoEffects.addAll(Compositing.effects(ClipMask.fromMap(clip["mask"]), ChromaKey.fromMap(clip["key"]), anim, clock))
            if (clipTitles.isNotEmpty()) videoEffects.add(OverlayEffect(listOf(PikoTitleOverlay(clipTitles, width, height, canvas.scale))))
            // Last in the chain, so titles are wiped, blurred or split along with the picture.
            if (timing.hasDissolves && timing.usesShader(index))
                videoEffects.add(ParamFx(TransitionShaders.BODY) { t -> timing.shaderParams(index, t) ?: TransitionShaders.NEUTRAL })
            val audioChain = AudioChain.fromMap(clip["afx"])
            val clipAudioFx = AudioChain.processors(audioChain, anim, sourceIn, speed) +
                (if (exporting) emptyList() else listOf(MeterProcessor("orig")))
            val audioProcessors = if (source.image) emptyList() else if (timing.hasDissolves) transitionAudio(originalVolume, timing.durationsUs[index],
                timing.overlapsMs[index], timing.fadeOutMs(index)) + clipAudioFx else
                (if (speed.isIdentity) emptyList() else listOf(ClipDurationAudioProcessor(timing.durationsUs[index]))) + volumeEffects(originalVolume).audioProcessors + clipAudioFx
            val item = EditedMediaItem.Builder(media).setDurationUs(source.itemDurationUs)
                .setRemoveAudio(source.image || originalVolume == 0f || clip["muted"] == true)
                // Media3 refuses an item with neither track; those items are skipped in audio-only sequences instead.
                .setRemoveVideo(audioOnly && !(source.image || originalVolume == 0f || clip["muted"] == true || !hasAudioTrack(file)))
                .setEffects(Effects(audioProcessors, if (audioOnly) emptyList() else videoEffects))
            if (source.image) item.setFrameRate(30)
            if (speed is SpeedCurveTime) item.setSpeed(SpeedParameters(speed.provider(), true))
            else if (speed is ClipSpeed && !speed.isIdentity) item.setSpeed(SpeedParameters(object : SpeedProvider {
                override fun getSpeed(timeUs: Long): Float = speed.multiplier
                override fun getNextSpeedChangeTimeUs(timeUs: Long): Long = C.TIME_UNSET
            }, true))
            item.build()
        }
        val laneTracks = if (audioOnly) setOf(C.TRACK_TYPE_AUDIO) else setOf(C.TRACK_TYPE_AUDIO, C.TRACK_TYPE_VIDEO)
        // A still, or a clip with its own sound turned off, adds no sound, so an audio-only export treats it as silence.
        val silent = clips.map { VideoSourceSpec.fromMap(it).image || originalVolume == 0f || it["muted"] == true ||
            (audioOnly && !hasAudioTrack(ownedFile(it["path"] as String))) }
        val sequences = if (!timing.hasDissolves && !timing.hasGaps && !audioOnly) mutableListOf(EditedMediaItemSequence.withAudioAndVideoFrom(items))
        else (if (timing.hasDissolves) 0..1 else 0..0).map { lane ->
            val builder = EditedMediaItemSequence.Builder(laneTracks)
            var cursor = 0L
            var added = 0
            for (index in items.indices.filter { !timing.hasDissolves || it % 2 == lane }) {
                val start = timing.startsUs[index]
                if (audioOnly && silent[index]) continue // cursor stays put, so the next sound's gap covers this stretch
                if (start > cursor) builder.addGap(start-cursor)
                builder.addItem(items[index]); added++
                cursor = start + timing.durationsUs[index]
            }
            if (cursor < timing.durationUs) builder.addGap(timing.durationUs-cursor)
            // A sequence of nothing but silence would be rejected, so it is left out of an audio-only mix.
            if (audioOnly && added == 0) null else builder.build()
        }.filterNotNull().toMutableList()
        val overlayRows = OverlayPlan.rows(overlays)
        val positioningId = if (exporting) null else call.argument<String>("positioningOverlayId")
        for ((position, row) in overlayRows.withIndex()) {
            // A row of nothing but photos has no sound, and a sequence of nothing but gaps is rejected.
            if (audioOnly && row.all { it.image }) continue
            val sequence = EditedMediaItemSequence.Builder(laneTracks)
            var cursor = 0L
            for (layer in row) {
                val file = ownedFile(layer.path)
                require(file.isFile) { "An overlay video is missing. Reimport it before continuing." }
                if (layer.startUs > cursor) sequence.addGap(layer.startUs - cursor)
                if (layer.image) {
                    // A photo or PNG sticker: shown for exactly the time the layer is visible, with no sound.
                    if (audioOnly) { cursor = layer.endUs; continue }
                    val still = MediaItem.Builder().setUri(Uri.fromFile(file)).setImageDurationMs(layer.visibleUs / 1000)
                        .setMimeType(PhotoProbe.mimeFor(file)).build()
                    sequence.addItem(EditedMediaItem.Builder(still).setDurationUs(layer.visibleUs).setFrameRate(30)
                        .setRemoveAudio(true)
                        .setEffects(Effects(emptyList(),
                            layerCutout(layer) + Compositing.effects(layer.mask, layer.key, layer.keys, layer.clock, premultiply = false) +
                                listOf<Effect>(Presentation.createForHeight(height)) + layerBlur(layer, width, height, positioningId))).build())
                    cursor = layer.endUs
                    continue
                }
                val media = MediaItem.Builder().setUri(Uri.fromFile(file))
                    .setClippingConfiguration(MediaItem.ClippingConfiguration.Builder()
                        .setStartPositionUs(layer.sourceInMs*1000)
                        .setEndPositionUs(layer.sourceInMs*1000+layer.visibleUs).build()).build()
                sequence.addItem(EditedMediaItem.Builder(media).setDurationUs(layer.sourceDurationMs*1000)
                    .setRemoveAudio(layer.volume == 0f)
                    .setRemoveVideo(audioOnly)
                    .setEffects(Effects(listOf(ClipDurationAudioProcessor(layer.visibleUs)) +
                        volumeEffects(layer.volume).audioProcessors,
                        if (audioOnly) emptyList() else
                        layerCutout(layer) + Compositing.effects(layer.mask, layer.key, layer.keys, layer.clock, premultiply = false) +
                            listOf<Effect>(Presentation.createForHeight(height)) + layerBlur(layer, width, height, positioningId))).build())
                cursor = layer.endUs
            }
            if (cursor < timing.durationUs) sequence.addGap(timing.durationUs - cursor)
            // Topmost layer first: the first input is drawn over the later ones.
            sequences.add(minOf(position, sequences.size), sequence.build())
        }
        for (track in listOf("audioClips", "voiceClips")) {
            if (!stemOptions.hears(if (track == "audioClips") "music" else "voice")) continue
            val sounds = audioTracks.getValue(track)
            for (row in AudioSequencePlan.pack(sounds)) {
                val sequence = EditedMediaItemSequence.Builder(setOf(C.TRACK_TYPE_AUDIO))
                var cursor = 0L
                for (sound in row) {
                    if (sound.startMs > cursor) sequence.addGap((sound.startMs-cursor)*1000)
                    val media = MediaItem.Builder().setUri(Uri.fromFile(ownedFile(sound.path)))
                        .setClippingConfiguration(MediaItem.ClippingConfiguration.Builder()
                            .setStartPositionMs(sound.sourceInMs).setEndPositionMs(sound.sourceInMs+sound.audibleMs).build())
                        .build()
                    sequence.addItem(EditedMediaItem.Builder(media).setDurationUs(sound.sourceDurationMs*1000)
                        .setRemoveVideo(true).setEffects(Effects(soundProcessors(sound,
                            if (track == "audioClips") ducking else null) +
                            (if (exporting) emptyList() else listOf(MeterProcessor(if (track == "audioClips") "music" else "voice"))),
                            emptyList())).build())
                    cursor = sound.endMs
                }
                if (cursor < videoDurationMs) sequence.addGap((videoDurationMs-cursor)*1000)
                sequences.add(sequence.build())
            }
        }
        if (audioOnly) require(sequences.any { seq -> seq.editedMediaItems.isNotEmpty() }) {
            if (stemOptions.stem != null) "This part of the mix has no sound."
            else "There is no sound to export. Add music or a voice-over, or use a video clip that has its own sound."
        }
        val finalEffects = mutableListOf<Effect>(Presentation.createForWidthAndHeight(width, height, Presentation.LAYOUT_SCALE_TO_FIT))
        finalEffects.addAll(Adjustments.effects(AdjustmentLayer.listFromMap(call.argument<Any?>("adjustments"))))
        if (timing.hasFlashes) finalEffects.add(OverlayEffect(listOf(
            TransitionFlashOverlay(timing, TransitionFx.FLASH_BURN, width, height),
            TransitionFlashOverlay(timing, TransitionFx.FLASH_MAGENTA, width, height),
            TransitionFlashOverlay(timing, TransitionFx.FLASH_CYAN, width, height),
            TransitionFlashOverlay(timing, TransitionFx.FLASH_COLOR, width, height))))
        @Suppress("UNCHECKED_CAST")
        LogoSpec.fromMap(call.argument<Map<String, Any?>>("logo"))?.let { logo ->
            finalEffects.add(OverlayEffect(listOf(PikoLogoOverlay(logo, width, height))))
        }
        if (titles.isNotEmpty()) finalEffects.add(OverlayEffect(listOf(PikoTitleOverlay(titles, width, height, canvas.scale))))
        val captions = CaptionPlan.read(call.argument<Any?>("captions"), timing.durationUs)
        if (captions.isNotEmpty()) finalEffects.add(OverlayEffect(listOf(PikoTitleOverlay(captions, width, height, canvas.scale))))
        val secondLines = CaptionPlan.readTranslations(call.argument<Any?>("captions"), timing.durationUs, width, height, canvas.scale)
        if (secondLines.isNotEmpty()) finalEffects.add(OverlayEffect(listOf(PikoTitleOverlay(secondLines, width, height, canvas.scale))))
        val stickerRows = StickerPlan.read(call.argument<Any?>("stickers"), timing.durationUs)
        if (stickerRows.isNotEmpty()) finalEffects.add(OverlayEffect(stickerRows.map { PikoTitleOverlay(it, width, height, canvas.scale) }))
        // Text items draw over stickers, in timeline lane order.
        val textRows = TextPlan.read(call.argument<Any?>("texts"), timing.durationUs)
        if (textRows.isNotEmpty()) finalEffects.add(OverlayEffect(textRows.map { PikoTitleOverlay(it, width, height, canvas.scale) }))
        if (!exporting) finalEffects.add(ScopeTap())
        val masterChain = AudioChain.fromMap(call.argument<Any?>("masterAudio"))
        val builder = Composition.Builder(sequences).setEffects(Effects(
            // Stems leave out the master effects, so together they add up to the mix before the master.
            (if (stemOptions.stem != null) StemFormat.processors() else AudioChain.processors(masterChain, PropTracks(emptyMap()), 0, 1f)) +
                (if (exporting) emptyList() else listOf(MeterProcessor("master"))), if (audioOnly) emptyList() else finalEffects))
        if (audioOnly) Unit
        else if (overlayRows.isNotEmpty()) builder.setVideoCompositorSettings(PikoOverlayCompositor(overlayRows, timing, width, height,
            positioningId))
        else if (timing.hasDissolves || timing.hasGaps) builder.setVideoCompositorSettings(PikoTransitionCompositor(timing, width, height))
        return builder
            .setHdrMode(Composition.HDR_MODE_TONE_MAP_HDR_TO_SDR_USING_OPEN_GL)
            .build()
    }

    /** The background removal pass of an overlay layer, if it has one. */
    /** With motion blur on, the layer's last pass places it on a canvas-sized frame (see [LayerBlur]). */
    private fun layerBlur(layer: VideoOverlaySpec, width: Int, height: Int, positioningId: String?): List<Effect> {
        if (!layer.blurred) return emptyList()
        val aspect = width.toDouble() / height
        val positioning = layer.id == positioningId
        return listOf(LayerBlurFx({ t -> layer.matrix(t, aspect, positioning) }, MotionBlur.shutterUs(layer.blur.toDouble()), width, height))
    }

    private fun layerCutout(layer: VideoOverlaySpec): List<Effect> =
        Cutout.fromMap(layer.cutout) { ownedFile(it) }?.let { listOf(MatteFx(it, layer.clock, premultiply = false)) } ?: emptyList()

    private fun soundProcessors(sound: AudioClipSpec, ducking: DuckingPlan? = null): List<androidx.media3.common.audio.AudioProcessor> {
        val gain = DefaultGainProvider.Builder(sound.volume)
        val envelope = sound.envelope
        val fades = AudioFadeTimes.fit(sound.audibleMs,sound.fadeInMs,sound.fadeOutMs)
        if (envelope != null) {
            gain.addFadeAt(0,sound.audibleMs*1000) { index,frames ->
                sound.volume*envelope.gainAtSourceUs(sound.sourceInMs*1000.0+
                    index.toDouble()/frames*sound.audibleMs*1000)
            }
        } else {
            if (fades.fadeInMs > 0) gain.addFadeAt(0,fades.fadeInMs*1000) { index,frames ->
                sound.volume*AudioCurves.fadeIn(sound.fadeCurve,index.toFloat()/frames)
            }
            if (fades.fadeOutMs > 0) gain.addFadeAt((sound.audibleMs-fades.fadeOutMs)*1000,fades.fadeOutMs*1000) { index,frames ->
                sound.volume*AudioCurves.fadeOut(sound.fadeCurve,index.toFloat()/frames)
            }
        }
        val duck = ducking?.hasEffect == true
        val provider = if (duck) DuckedGainProvider(gain.build(), requireNotNull(ducking), sound.startMs) else gain.build()
        return listOf(ClipDurationAudioProcessor(sound.audibleMs*1000))+
            (if (!duck && sound.volume == 1f && envelope == null && fades.fadeInMs == 0L && fades.fadeOutMs == 0L)
                emptyList() else listOf(GainProcessor(provider))) +
            AudioChain.processors(sound.chain, sound.anim, sound.sourceInMs, 1f)
    }

    private fun transitionAudio(volume: Float, durationUs: Long, fadeInMs: Long, fadeOutMs: Long): List<androidx.media3.common.audio.AudioProcessor> {
        val gain = DefaultGainProvider.Builder(volume)
        if (fadeInMs > 0) gain.addFadeAt(0L, fadeInMs*1000) { index, frames ->
            volume * DefaultGainProvider.FADE_IN_LINEAR.getGainFactorAt(index, frames)
        }
        if (fadeOutMs > 0) gain.addFadeAt(durationUs-fadeOutMs*1000, fadeOutMs*1000) { index, frames ->
            volume * DefaultGainProvider.FADE_OUT_LINEAR.getGainFactorAt(index, frames)
        }
        return listOf(ClipDurationAudioProcessor(durationUs)) +
            if (volume == 1f && fadeInMs == 0L && fadeOutMs == 0L) emptyList() else listOf(GainProcessor(gain.build()))
    }

    /** True when the file has at least one audio track (screen recordings and stills often do not). */
    private fun hasAudioTrack(file: File): Boolean {
        val extractor = MediaExtractor()
        return try {
            extractor.setDataSource(file.path)
            (0 until extractor.trackCount).any { extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true }
        } catch (_: Exception) { false } finally { extractor.release() }
    }

    private fun volumeEffects(volume: Float): Effects = Effects(
        if (volume == 1f || volume == 0f) emptyList() else
            listOf(GainProcessor(DefaultGainProvider.Builder(volume).build())),
        emptyList()
    )

    private fun startExport(call: MethodCall, result: MethodChannel.Result) {
        check(exportResult == null) { "An export is already running." }
        val composition = composition(call)
        val asked = ExportOptions.fromMap(call.argument<Any?>("exportOptions"))
        val outputWidth = asked.width(requireNotNull(call.argument<Number>("width")).toInt())
        val outputHeight = asked.height(requireNotNull(call.argument<Number>("height")).toInt())
        val fps = asked.maxFrameRate ?: 30
        // A render kept inside the project (a group) asks for high quality, not a quality the user chose, so
        // it steps down to what this phone's encoder takes instead of failing.
        val options = if (call.argument<String>("keepPath") != null && !asked.audioOnly)
            ExportSupport.fitQuality(asked) { ExportSupport.problem(it, outputWidth, outputHeight, fps) == null } else asked
        if (!options.audioOnly) ExportSupport.problem(options, outputWidth, outputHeight, fps)?.let { throw IllegalArgumentException(it) }
        val fullDurationMs = TransitionTimeline.fromClips(requireNotNull(call.argument<List<Map<String, Any?>>>("clips"))).durationMs
        val rangeMs = options.rangeStartMs?.let { it to options.rangeEndMs!! }
        require(rangeMs == null || rangeMs.second <= fullDurationMs + 50) { "The export range runs past the end of the project." }
        // With a range, the whole project is rendered once and then cut to the range by a second, trim-only pass.
        val expectedDurationMs = rangeMs?.let { (it.second.coerceAtMost(fullDurationMs)) - it.first } ?: fullDurationMs
        require(StatFs(activity.cacheDir.path).availableBytes > 250L * 1024 * 1024) {
            "Free at least 250 MB of device storage before exporting."
        }
        val keep = call.argument<String>("keepPath")?.let { ownedFile(it) }
        require(keep == null || !options.audioOnly) { "Only a picture render can be kept in the project." }
        val name = (call.argument<String>("name") ?: "Piko").replace(Regex("[^a-zA-Z0-9 _-]"), "").take(60).ifBlank { "Piko" }
        val stamp = System.currentTimeMillis()
        val extension = if (options.audioOnly) "m4a" else "mp4"
        val file = File(activity.cacheDir, "piko-$stamp.$extension")
        val first = if (rangeMs != null) File(activity.cacheDir, "piko-$stamp-full.$extension") else file
        var stage = 0
        val transformerBuilder = Transformer.Builder(activity)
        // One global timestamp limiter serves both cut-only and dissolve exports.
        // Packed keep-source single-video exports retain the legacy graph.
        if (!options.audioOnly && (options.maxFrameRate != null || requiresCompositor(composition))) {
            transformerBuilder.setFrameProcessorFactory(PikoFrameProcessorFactory(activity, encoderOutput = true, maxFrameRate = options.maxFrameRate))
                .setNativeHardwareBufferHelpers(HardwareBufferJni.INSTANCE)
        }
        val nativeTransformer = transformerBuilder
            .setLooper(exportThread.looper)
            .setEncoderFactory(DefaultEncoderFactory.Builder(activity)
                .setRequestedVideoEncoderSettings(VideoEncoderSettings.Builder().setBitrate(options.bitrate(outputWidth, outputHeight)).build())
                .setRequestedAudioEncoderSettings(AudioEncoderSettings.Builder().setBitrate(128000).build())
                .setEnableFormatFallback(false).build())
            .setVideoMimeType(if (options.codec == "h265") MimeTypes.VIDEO_H265 else MimeTypes.VIDEO_H264)
            .setAudioMimeType(MimeTypes.AUDIO_AAC)
            .addListener(object : Transformer.Listener {
                override fun onCompleted(composition: Composition, export: ExportResult) {
                    transformer = null
                    if (disposed) {
                        failExport("CANCELLED", "The editor closed.")
                        return
                    }
                    val pending = exportResult ?: return
                    if (rangeMs != null && stage == 0) {
                        stage = 1
                        outputFile = file
                        try {
                            val clip = MediaItem.ClippingConfiguration.Builder()
                                .setStartPositionMs(rangeMs.first).setEndPositionMs(rangeMs.first + expectedDurationMs).build()
                            val item = EditedMediaItem.Builder(MediaItem.Builder().setUri(Uri.fromFile(first)).setClippingConfiguration(clip).build()).build()
                            val trimmer = Transformer.Builder(activity).setLooper(exportThread.looper)
                                .setVideoMimeType(if (options.codec == "h265") MimeTypes.VIDEO_H265 else MimeTypes.VIDEO_H264)
                                .setAudioMimeType(MimeTypes.AUDIO_AAC)
                                .experimentalSetTrimOptimizationEnabled(true)
                                .addListener(this).build()
                            transformer = trimmer
                            trimmer.start(item, file.path)
                        } catch (error: Exception) {
                            first.delete()
                            failExport("EXPORT_ERROR", error.message)
                        }
                        return
                    }
                    if (first != file) first.delete() // the full-length render is no longer needed once it has been cut
                    worker.execute {
                        var published: Uri? = null
                        try {
                            val inspector = MediaMetadataRetriever()
                            val outputMetadata = try {
                                inspector.setDataSource(file.path)
                                val duration = inspector.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0
                                val width = inspector.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
                                val height = inspector.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
                                val rotation = inspector.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
                                if (options.audioOnly) {
                                    require(duration > 0 && abs(duration - expectedDurationMs) <= 500) {
                                        "The audio did not pass the output duration check."
                                    }
                                    mapOf("durationMs" to duration, "width" to 0, "height" to 0, "audioOnly" to true)
                                } else {
                                require((if (rotation%180 == 0) width else height) == outputWidth &&
                                    (if (rotation%180 == 0) height else width) == outputHeight) { "The encoder could not produce the selected resolution." }
                                require(duration > 0 && width > 0 && height > 0 && abs(duration - expectedDurationMs) <= 500) {
                                    "The encoded video did not pass output duration and dimensions checks."
                                }
                                mapOf("durationMs" to duration,
                                    "width" to if (rotation % 180 == 0) width else height,
                                    "height" to if (rotation % 180 == 0) height else width)
                                }
                            } finally { inspector.release() }
                            // Container duration can be extended by audio even when video
                            // encoding ended early. Validate the actual video track too.
                            if (!options.audioOnly) {
                            val extractor = MediaExtractor()
                            try {
                                extractor.setDataSource(file.path)
                                val videoFormat = (0 until extractor.trackCount).map { extractor.getTrackFormat(it) }
                                    .firstOrNull { it.getString(MediaFormat.KEY_MIME)?.startsWith("video/") == true }
                                val videoDurationUs = videoFormat?.let {
                                    if (it.containsKey(MediaFormat.KEY_DURATION)) it.getLong(MediaFormat.KEY_DURATION) else 0L
                                } ?: 0L
                                require(videoDurationUs > 0 && abs(videoDurationUs - expectedDurationMs * 1000) <= 500_000) {
                                    "The encoded video track ended early. Export again before sharing."
                                }
                            } finally { extractor.release() }
                            }
                            if (keep != null) {
                                // A render kept inside the project (a clip group), not published to the gallery.
                                keep.parentFile?.mkdirs()
                                file.copyTo(keep, overwrite = true)
                                file.delete()
                                exportHandler.post {
                                    if (exportResult !== pending || disposed) keep.delete()
                                    else {
                                        exportResult = null
                                        handler.post { pending.success(outputMetadata + mapOf("path" to keep.path)) }
                                    }
                                    if (outputFile == file) outputFile = null
                                }
                                return@execute
                            }
                            val audio = options.audioOnly
                            val wav = audio && options.audioFormat == "wav"
                            val publishFile = if (wav) File(activity.cacheDir, "piko-$stamp.wav").also { WavExport.convert(file, it) } else file
                            val displayName = "$name-${System.currentTimeMillis()}.${if (wav) "wav" else if (audio) "m4a" else "mp4"}"
                            val folder = if (audio) "Music/Piko" else "Movies/Piko"
                            val values = ContentValues().apply {
                                put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
                                put(MediaStore.MediaColumns.MIME_TYPE, if (wav) "audio/x-wav" else if (audio) "audio/mp4" else "video/mp4")
                                put(MediaStore.MediaColumns.RELATIVE_PATH, folder)
                                put(MediaStore.MediaColumns.IS_PENDING, 1)
                            }
                            val resolver = activity.contentResolver
                            val uri = requireNotNull(resolver.insert(
                                if (audio) MediaStore.Audio.Media.EXTERNAL_CONTENT_URI else MediaStore.Video.Media.EXTERNAL_CONTENT_URI, values)) { "Could not create the output file." }
                            published = uri
                            requireNotNull(resolver.openOutputStream(uri)).use { stream -> publishFile.inputStream().use { it.copyTo(stream) } }
                            exportHandler.post {
                                if (exportResult !== pending || disposed) {
                                    resolver.delete(uri, null, null)
                                } else {
                                    try {
                                        resolver.update(uri, ContentValues().apply { put(MediaStore.Video.Media.IS_PENDING, 0) }, null, null)
                                        exportResult = null
                                        handler.post {
                                            pending.success(outputMetadata + mapOf("uri" to uri.toString(), "location" to "$folder/$displayName"))
                                        }
                                    } catch (error: Exception) {
                                        resolver.delete(uri, null, null)
                                        failExport("EXPORT_ERROR", error.message)
                                    }
                                }
                                file.delete(); publishFile.delete()
                                if (outputFile == file) outputFile = null
                            }
                        } catch (error: Exception) {
                            published?.let { activity.contentResolver.delete(it, null, null) }
                            exportHandler.post {
                                if (exportResult === pending) failExport("EXPORT_ERROR", error.message)
                                file.delete(); File(activity.cacheDir, "piko-$stamp.wav").delete()
                            }
                        }
                    }
                }

                override fun onError(composition: Composition, export: ExportResult, exception: ExportException) {
                    android.util.Log.e("PikoMedia", "Export failed", exception)
                    if (first != file) first.delete()
                    failExport("EXPORT_ERROR", "This device could not encode the project: ${exception.message}")
                }
            }).build()
        outputFile = first
        exportResult = result
        transformer = nativeTransformer
        try { nativeTransformer.start(composition, first.path) }
        catch (error: Exception) { failExport("EXPORT_ERROR", error.message) }
    }

    private fun failExport(code: String, message: String?) {
        val pending = exportResult
        exportResult = null
        transformer = null
        outputFile?.delete()
        outputFile = null
        handler.post { pending?.error(code, message ?: "Export failed.", null) }
    }

    private fun cancelExport() {
        transformer?.cancel()
        failExport("CANCELLED", "Export cancelled. Your source videos were kept.")
    }

    fun pause() { player?.pause(); emitState() }
    // One input can still need composition: gaps must keep a fixed canvas.
    // SingleInputVideoGraph cannot apply custom VideoCompositorSettings.
    private fun requiresCompositor(composition: Composition): Boolean =
        composition.sequences.count { C.TRACK_TYPE_VIDEO in it.trackTypes } > 1 ||
            composition.videoCompositorSettings !== androidx.media3.common.VideoCompositorSettings.DEFAULT

    /** The buffer size last given to the preview surface, or null before the first layout. */
    private var previewBufferSize: Pair<Int, Int>? = null

    /** A new buffer size for a preview laid out at [w]x[h], or null to keep the current one. */
    private fun fixedPreviewSize(w: Int, h: Int, screenWidth: Int): Pair<Int, Int>? {
        val next = PreviewBuffer.sizeFor(previewBufferSize, w, h, screenWidth) ?: return null
        previewBufferSize = next
        return next
    }

    private fun createPlayer(multipleVideoInputs: Boolean = false): CompositionPlayer {
        releasePlayer()
        val generation = previewGeneration
        multiplePreviewInputs = multipleVideoInputs
        val builder = CompositionPlayer.Builder(activity)
        if (multipleVideoInputs) {
            builder.setFrameProcessorFactory(PikoFrameProcessorFactory(activity, onPreviewFrame = { onPreviewFrame(generation, it) }))
                .setNativeHardwareBufferHelpers(HardwareBufferJni.INSTANCE)
        }
        val current = builder.build()
        val listener = object : Player.Listener {
            override fun onPlaybackStateChanged(state: Int) {
                if (player !== current || disposed) return
                if (!multiplePreviewInputs && state == Player.STATE_READY) { firstFrameReady = true; awaitingFrameMs = null }
                if (state == Player.STATE_ENDED) awaitingFrameMs = null
                emitState()
            }
            override fun onPlayerError(error: PlaybackException) {
                if (player !== current || disposed) return
                val cause = generateSequence<Throwable>(error) { it.cause }.last()
                firstFrameReady = true
                awaitingFrameMs = null
                emit(mapOf("type" to "error", "requestId" to previewRequestId, "message" to
                    "This device could not preview the video: ${cause.message ?: error.errorCodeName}"))
            }
        }
        player = current
        playerListener = listener
        current.addListener(listener)
        previewView?.player = current
        return current
    }

    private fun releasePlayer() {
        previewGeneration++
        handler.removeCallbacks(seekRunnable)
        pendingSeek.clear()
        awaitingFrameMs = null
        firstFrameReady = false
        previewDurationMs = 0
        val retired = player
        player = null
        playerListener?.let { retired?.removeListener(it) }
        playerListener = null
        previewView?.player = null
        hasComposition = false
        retired?.release()
    }
    fun dispose() {
        disposed = true
        matteCancel.set(true)
        trackCancel.set(true)
        steadyCancel.set(true)
        stopSoundPreview()
        waveforms.close()
        handler.removeCallbacks(ticker)
        releasePlayer()
        channel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
        sink = null
        exportHandler.post {
            try { cancelExport() }
            finally {
                worker.shutdown()
                speechCancel.set(true)
                proxyCancel.set(true)
                speechWorker.shutdown()
                handler.post { synth.shutdown() }
                exportThread.quitSafely()
            }
        }
    }
}
