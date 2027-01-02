import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../application/editor_controller.dart';
import '../data/project_repository.dart';
import '../domain/item_keys.dart';
import '../domain/project.dart';
import '../media/native_media.dart';
import '../media/proxies.dart';
import '../media/preview_scrubber.dart';
import '../media/waveforms.dart';
import '../domain/export_options.dart';
import '../domain/freeze_frame.dart';
import 'theme.dart';
import 'auto_captions_sheet.dart';
import 'sticker_guide.dart';
import 'text_to_speech_sheet.dart';
import 'sticker_panel.dart';
import 'captions_sheet.dart';
import 'silence_sheet.dart';
import '../domain/silence.dart';
import '../domain/beats.dart';
import 'freeze_sheet.dart';
import 'sound_library_sheet.dart';
import '../domain/sound_library.dart';
import 'overlay_guide.dart';
import 'timeline.dart';
import 'voice_recorder.dart';
import 'kit.dart';
import 'studio_components.dart';
import 'studio_workspace.dart';
import 'panels.dart';
import 'pick_bar.dart';
import 'preview_copies_sheet.dart';
import 'group_clips_sheet.dart';
import 'audio_fx_panel.dart';
import 'composite_panel.dart';
import 'cutout_panel.dart';
import 'steady_panel.dart';
import 'mask_guide.dart';
import 'track_guide.dart';
import '../domain/motion_track.dart';
import 'canvas_layer.dart';
import 'export_sheet.dart';
import 'brand_kit_screen.dart';
import 'ai_edit_sheet.dart';
import 'instagram_sheet.dart';
import '../domain/clip_cut.dart';
import 'grade_panel.dart';
import 'keyframe_panel.dart';
import 'markers_sheet.dart';
import 'adjustment_sheet.dart';
import 'slideshow_sheet.dart';
import 'relink_sheet.dart';
import '../domain/relink.dart';
import '../media/photo_import.dart';
import '../domain/instagram.dart';
import '../ai/edit_plan.dart';
import '../data/brand_store.dart';
import '../data/look_store.dart';
import '../media/brand_cards.dart';
import '../domain/title_path.dart';
import 'title_path_guide.dart';

/// Tools that open as an inline panel in the editing workspace.
enum Tool {
  speed,
  motion,
  transform,
  crop,
  adjust,
  grade,
  keyframes,
  clipAudio,
  mask,
  chromaKey,
  cutout,
  steady,
  qualifier,
  filters,
  effects,
  transition,
  text,
  overlay,
  sound,
  mixer,
  trim,
  canvas,
  audioMenu,
  record,
  tools,
  stickers,
  textItem,
}

class EditorScreen extends StatefulWidget {
  const EditorScreen({
    super.key,
    required this.project,
    required this.repository,
  });
  final PikoProject project;
  final ProjectRepository repository;
  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen>
    with WidgetsBindingObserver {
  late final EditorController _editor;
  final _media = NativeMedia();
  late final _waveforms = WaveformStore(
    _media.waveform,
    _media.cancelWaveforms,
  );
  bool _foreground = true;
  StreamSubscription<Map<String, dynamic>>? _subscription;
  PikoProject? _loaded;
  bool _nativeReady = false;
  bool _playing = false;
  bool _importing = false;
  bool _freezing = false;
  bool _extracting = false;
  bool _reversing = false;
  bool _positionOverlay = false;
  bool _exporting = false;

  /// "Stem 2 of 3 · Music" while stems are being saved.
  String? _stemStatus;
  bool _cancelExportRequested = false;
  bool _seeking = false;

  /// The playhead. Playback moves it several times a second, so it lives in a
  /// notifier: only the timecode, the playhead and panels that show it listen,
  /// and the rest of the screen is not rebuilt for every tick.
  final _positionNotifier = ValueNotifier<int>(0);
  final _stickerSel = ValueNotifier<String?>(null);

  /// The text item the Text panel is editing (items on the timeline's text row).
  final _textItemSel = ValueNotifier<String?>(null);
  int get _positionMs => _positionNotifier.value;
  set _positionMs(int value) => _positionNotifier.value = value;
  bool _safeZones = false;
  bool _grouping = false;
  double? _progress;
  String? _previewError;
  bool _previewLoading = false;
  bool _ended = false;
  int _transportCommands = 0;
  PreviewQuality _previewQuality = PreviewQuality.clear;

  /// Set once the user picks a quality; until then it follows the phone and the project.
  bool _qualityChosen = false;
  DeviceProfile _device = const DeviceProfile();
  bool _deviceKnown = false;

  /// Picks the preview quality the phone can play smoothly, unless the user chose.
  void _autoQuality() {
    if (_qualityChosen || !_deviceKnown) return;
    final want = _device.previewFor(_editor.project.peakVideoLayers);
    if (want != _previewQuality) {
      _previewQuality = want;
      _loaded = null;
    }
  }

  // Interaction model.
  TimelineSelection _sel = TimelineSelection.none;

  /// Main-track clips ticked while picking several (in the order they were picked); null when not picking.
  Set<String>? _picked;

  /// How many refused edits have been reported, so each one is said once.
  int _refusalsShown = 0;
  Tool? _tool;
  TextTab _textTab = TextTab.text;
  int _overlayTab = 1;

  /// The overlay panel's tab on screen (the panel keeps its own; this follows it).
  int _overlayShownTab = 1;

  /// What is being made to follow the picture, with its box on the preview (null when not tracking).
  _TrackJob? _track;

  /// The clip whose text is getting a drawn path, while the finger draws it on the preview.
  String? _pathFor;

  /// Progress (0..1) of Remove background while it runs, and the clip or layer it is for.
  final _cutoutProgress = ValueNotifier<double?>(null);
  String? _cutoutFor;

  /// Progress (0..1) of Stabilize's measuring while it runs, and the clip it is for.
  final _steadyProgress = ValueNotifier<double?>(null);
  String? _steadyFor;
  String? _selSoundId;
  String? _selOverlayId;
  String? _positionedId;
  bool _selVoice = false;
  String? _selTransitionFrom;
  bool _fullscreen = false;
  bool _snapping = true;
  bool _lifting = false; // a clip is being carried between tracks
  bool _doubleTapCut = true; // double-tap the preview to cut at the playhead
  final _timelineViewport = TimelineViewportController();
  bool _renaming = false;
  final _nameController = TextEditingController();
  final _motionEnd = ValueNotifier<bool>(false);
  final _autoKey = ValueNotifier<bool>(false);
  Timer? _reloadTimer, _replayTimer, _rangeTimer;
  Future<void>? _loadFuture;
  int _recordStartMs = 0;
  bool _recording = false;
  ExportOptions _exportOptions = const ExportOptions();
  late final PreviewScrubber _scrubber = PreviewScrubber(
    (value) => _run(() => _media.seek(value)),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _waveforms.addListener(_onWaveforms);
    _editor = EditorController(widget.project, widget.repository)
      ..addListener(_onEdit);
    _stickerSel.addListener(() {
      if (mounted) setState(() {});
    });
    _textItemSel.addListener(() {
      if (mounted) setState(() {});
    });
    _checkMissing();
    if (_media.supported) {
      _subscription = _media.events.listen(
        _onEvent,
        onError: (Object error) {
          if (mounted) {
            setState(
              () => _previewError = 'The media connection failed: $error',
            );
          }
        },
      );
    }
  }

  /// Media the project uses whose file is gone (deleted, or the folder was cleaned).
  List<MediaAsset> _missing = const [];

  void _checkMissing() {
    final now = MediaRelink.missing(
      _editor.project,
      (p) => File(p).existsSync(),
    );
    if (now.length != _missing.length ||
        now.any((a) => !_missing.any((b) => b.id == a.id))) {
      setState(() => _missing = now);
    }
  }

  Future<String?> _relinkOne(MediaAsset old) async {
    final picked = await FilePicker.pickFiles(
      type: switch (old.kind) {
        MediaKind.video => FileType.video,
        MediaKind.audio => FileType.audio,
        MediaKind.image => FileType.image,
      },
    );
    if (picked.isEmpty) return 'cancelled';
    final file = picked.first;
    if (file.path == null) return 'This file is not available on the device.';
    final dir = widget.repository.directoryFor(_editor.project.id);
    final candidate = old.kind == MediaKind.image
        ? await PhotoImport.importPhoto(
            sourcePath: file.path!,
            name: file.name,
            projectDirectory: dir,
          )
        : await _media.importMedia(
            sourcePath: file.path!,
            name: file.name,
            projectDirectory: dir,
            kind: old.kind,
          );
    final problem = _editor.relinkAsset(old.id, candidate);
    if (problem != null) {
      // The copy was made for nothing; remove it so the project folder stays tidy.
      for (final path in [candidate.path, candidate.thumbnailPath]) {
        if (path == null) continue;
        try {
          await File(path).delete();
        } on FileSystemException {
          // Already gone.
        }
      }
      return problem;
    }
    await _editor.flush();
    _checkMissing();
    _loaded = null;
    _onEdit();
    final warn = MediaRelink.warning(old, candidate);
    return warn == null ? null : '!$warn';
  }

  Future<void> _relink() async {
    await _run(_media.pause);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => SingleChildScrollView(
        child: RelinkSheet(missing: _missing, onRelink: _relinkOne),
      ),
    );
    if (mounted) _checkMissing();
  }

  void _onWaveforms() {
    if (mounted) setState(() {});
  }

  void _onEdit() {
    if (!mounted) return;
    if (_editor.refusals != _refusalsShown) {
      _refusalsShown = _editor.refusals;
      showMessage(context, _editor.refusal ?? 'That row is locked.');
    }
    setState(() {});
    // Sliders and drags change the project many times a second. Reload the
    // preview at most every ~220 ms while a tool is open.
    if (_editor.inTransaction && _nativeReady) {
      _reloadSoon();
      return;
    }
    _reloadNow();
  }

  void _reloadNow() {
    _autoQuality();
    if (_nativeReady && !identical(_loaded, _editor.project)) {
      _waveforms.pause();
      _loaded = _editor.project;
      _positionMs = _positionMs.clamp(0, _editor.project.durationMs);
      _playing = false;
      _previewError = null;
      _previewLoading = true;
      _ended = false;
      final revision = _editor.project;
      final load = _loadFuture = _media.load(
        revision,
        _positionMs,
        quality: _previewQuality,
        positioningOverlayId: _positionOverlay ? _selOverlayId : null,
        proxies: Proxies.existing(revision, _projectDirectory),
      );
      final requestId = _media.loadRequestId;
      load.catchError((Object error) {
        if (mounted &&
            _media.loadRequestId == requestId &&
            identical(_loaded, revision)) {
          setState(() {
            _previewError = 'The timeline could not be loaded: $error';
            _previewLoading = false;
          });
        }
      });
    }
  }

  void _onEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    if ((event['type'] == 'state' || event['type'] == 'error') &&
        event['requestId'] != _media.loadRequestId) {
      return;
    }
    if (event['type'] == 'state') {
      final position = _seeking
          ? _positionMs
          : (event['positionMs'] as int? ?? 0).clamp(
              0,
              _editor.project.durationMs,
            );
      final playing = _transportCommands > 0
          ? _playing
          : event['playing'] == true;
      final ended = _transportCommands > 0 ? _ended : event['ended'] == true;
      final loading = event['loading'] == true;
      if (playing == _playing &&
          ended == _ended &&
          loading == _previewLoading) {
        // Only the playhead moved: update it without rebuilding the screen.
        if (position != _positionMs) _positionMs = position;
        return;
      }
      setState(() {
        _positionMs = position;
        _playing = playing;
        _ended = ended;
        _previewLoading = loading;
      });
      return;
    }
    setState(() {
      if (event['type'] == 'exportProgress') {
        _progress = (event['progress'] as num?)?.toDouble();
      } else if (event['type'] == 'error') {
        _previewLoading = false;
        _previewError =
            event['message'] as String? ?? 'The video could not be played.';
      }
    });
  }

  Future<void> _togglePlayback() async {
    final play = !_playing;
    _rangeTimer?.cancel();
    if (play && _positionOverlay) _setOverlayPositioning(false);
    if (play) _waveforms.pause();
    _transportCommands++;
    setState(() {
      _playing = play;
      _ended = false;
    });
    try {
      await (play ? _media.play() : _media.pause());
    } catch (error) {
      if (mounted) {
        setState(() => _playing = false);
        showMessage(context, 'Playback failed: $error');
      }
    } finally {
      _transportCommands--;
    }
    if (!play && mounted) _syncPositioning();
  }

  Directory get _projectDirectory =>
      widget.repository.directoryFor(_editor.project.id);

  /// Makes lighter preview copies of the big videos, or removes them.
  Future<void> _previewCopies() async {
    await _run(_media.pause);
    if (!mounted) return;
    final dir = _projectDirectory;
    final all = Proxies.candidates(_editor.project);
    final made = Proxies.existing(_editor.project, dir);
    final missing = [
      for (final a in all)
        if (!made.containsKey(a.id)) a,
    ];
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => PreviewCopiesSheet(
        bigVideos: all.length,
        made: made.length,
        bytesOnDisk: Proxies.sizeOnDisk(dir),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'remove') {
      final freed = await Proxies.removeAll(dir);
      if (!mounted) return;
      _loaded = null;
      _onEdit();
      showMessage(
        context,
        'Preview copies removed (${formatBytes(freed)} freed). The preview plays the originals.',
      );
      return;
    }
    if (missing.isEmpty) return;
    final progress = ValueNotifier<(int, double)>((0, 0));
    final sub = _media.events
        .where((e) => e['type'] == 'proxy')
        .listen(
          (e) => progress.value = (
            progress.value.$1,
            (e['progress'] as num).toDouble(),
          ),
        );
    var cancelled = false;
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialog) => ValueListenableBuilder<(int, double)>(
          valueListenable: progress,
          builder: (_, v, _) => AlertDialog(
            title: const Text('Making preview copies'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Video ${v.$1 + 1} of ${missing.length}'),
                const SizedBox(height: sp12),
                LinearProgressIndicator(value: v.$2 <= 0 ? null : v.$2),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () {
                  cancelled = true;
                  _media.cancelProxy();
                },
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    );
    var done = 0;
    String? failure;
    try {
      for (final asset in missing) {
        if (cancelled) break;
        progress.value = (done, 0);
        await _media.makeProxy(
          source: asset,
          target: Proxies.fileFor(dir, asset.id),
        );
        done++;
      }
    } catch (error) {
      if (!cancelled) failure = _plain(error);
    } finally {
      await sub.cancel();
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      progress.dispose();
    }
    if (!mounted) return;
    _loaded = null;
    _onEdit();
    showMessage(
      context,
      failure != null
          ? 'A preview copy could not be made: $failure'
          : cancelled
          ? 'Stopped. $done of ${missing.length} preview copies made.'
          : 'Preview copies ready. Editing uses them; export still uses your originals.',
    );
  }

  void _setPreviewQuality(PreviewQuality quality) {
    if (quality == _previewQuality) return;
    _scrubber.cancel();
    _qualityChosen = true;
    _previewQuality = quality;
    _loaded = null;
    _onEdit();
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      if (mounted) showMessage(context, 'Media operation failed: $error');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    setState(() => _foreground = state == AppLifecycleState.resumed);
    if (_foreground) _checkMissing();
    if (!_foreground && _nativeReady) {
      _waveforms.pause();
      _run(_media.cancelWaveforms);
      _run(_media.pause);
    }
  }

  @override
  void dispose() {
    _waveforms.removeListener(_onWaveforms);
    _waveforms.dispose();
    _stickerSel.dispose();
    _textItemSel.dispose();
    if (_cutoutProgress.value != null) unawaited(_media.cancelMatte());
    if (_steadyProgress.value != null) unawaited(_media.cancelStabilize());
    if (_track?.progress != null) unawaited(_media.cancelTrack());
    _cutoutProgress.dispose();
    _steadyProgress.dispose();
    _scrubber.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _subscription?.cancel();
    _editor.removeListener(_onEdit);
    _editor.dispose();
    _reloadTimer?.cancel();
    _replayTimer?.cancel();
    _rangeTimer?.cancel();
    _nameController.dispose();
    _timelineViewport.dispose();
    _positionNotifier.dispose();
    _motionEnd.dispose();
    _autoKey.dispose();
    super.dispose();
  }

  Future<void> _leave() async {
    if (_exporting || _importing || _freezing) return;
    try {
      _scrubber.cancel();
      if (_nativeReady) await _media.pause();
      await _editor.flush();
      // Undo history ends here, so unreferenced imports can go.
      await widget.repository.pruneUnusedMedia(_editor.project);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        showMessage(
          context,
          'The project could not be saved. Use Retry save before leaving.',
        );
      }
    }
  }

  Future<void> _import() async {
    if (_editor.project.lockedTracks.contains(TrackLock.video)) {
      showMessage(
        context,
        'V1 is locked. Tap V1 at the left of the timeline to unlock it, then add media.',
      );
      return;
    }
    setState(() => _importing = true);
    final imported = <MediaAsset>[];
    final failures = <String>[];
    try {
      if (_nativeReady) await _media.pause();
      final files = await FilePicker.pickFiles(type: FileType.media);
      if (files.isEmpty) return;
      for (final file in files) {
        try {
          if (file.path == null) {
            throw StateError('This file is not available on the device.');
          }
          imported.add(
            await _media.importVisual(
              sourcePath: file.path!,
              name: file.name,
              projectDirectory: widget.repository.directoryFor(
                _editor.project.id,
              ),
            ),
          );
        } catch (error) {
          failures.add('${file.name}: $error');
        }
      }
      if (!mounted) return;
      _editor.addAssets(imported);
      await _editor.flush();
      if (mounted &&
          imported.where((a) => a.kind == MediaKind.image).length >= 2) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Several photos added.'),
            action: SnackBarAction(
              label: 'Make a slideshow',
              onPressed: _slideshow,
            ),
          ),
        );
      }
      if (mounted && failures.isNotEmpty) {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Some videos could not be imported'),
            content: SingleChildScrollView(child: Text(failures.join('\n\n'))),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Got it'),
              ),
            ],
          ),
        );
      }
    } catch (error) {
      if (mounted) showMessage(context, 'Import could not finish: $error');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  /// Groups the selected clip and the ones after it into one clip, by
  /// rendering them into a new video kept in the project.
  /// Groups clips into one, starting at the selected clip and asking how many; [run] (first index,
  /// count) skips the question, for clips picked together.
  Future<void> _groupClips({(int, int)? run}) async {
    final base = _editor.project;
    final clip = run == null ? _editor.selected : base.clips[run.$1];
    if (clip == null) return;
    final first = base.clips.indexOf(clip);
    final most = Compounds.maxGroup(base, first);
    if (most < CompoundSource.minClips) return;
    FocusManager.instance.primaryFocus?.unfocus();
    await _run(_media.pause);
    if (!mounted) return;
    final count =
        run?.$2 ??
        await showModalBottomSheet<int>(
          context: context,
          showDragHandle: true,
          isScrollControlled: true,
          builder: (_) => GroupClipsSheet(
            most: most,
            durationMsFor: (n) => Compounds.groupDurationMs(base, first, n),
          ),
        );
    if (count == null || !mounted || !identical(base, _editor.project)) return;
    // Close the tools panel so the new group is seen on the timeline.
    if (_tool != null) _endTool(commit: true);
    // What is rendered; the group is only applied if nothing changes meanwhile.
    final source = _editor.project;
    if (!Compounds.canGroup(source, first, count) ||
        source.clips[first].id != clip.id) {
      return;
    }
    _waveforms.pause();
    setState(() {
      _exporting = true;
      _grouping = true;
      _cancelExportRequested = false;
      _progress = null;
    });
    MediaAsset? rendered;
    var committed = false;
    try {
      await _editor.flush();
      if (_cancelExportRequested) return;
      final support = await _media
          .exportSupport(source)
          .then<ExportSupport?>((s) => s)
          .catchError((_) => null);
      rendered = await _media.renderGroup(
        renderProject: Compounds.renderProject(source, first, count),
        projectDirectory: _projectDirectory,
        options: ExportOptions(
          resolution: Compounds.renderResolution(support),
          quality: ExportQuality.higher,
        ),
      );
      if (!mounted || !identical(source, _editor.project)) return;
      _editor.groupClips(first, count, rendered);
      committed = true;
      await _editor.flush();
      if (mounted) {
        showMessage(
          context,
          '$count clips are now one. Cut it, speed it up or add effects; Break apart brings them back.',
        );
      }
    } on PlatformException catch (error) {
      if (mounted && error.code != 'CANCELLED') {
        showMessage(context, 'Could not group the clips: ${error.message}');
      }
    } catch (error) {
      if (mounted) {
        showMessage(context, 'Could not group the clips: ${_plain(error)}');
      }
    } finally {
      if (!committed && rendered != null) {
        for (final path in [rendered.path, rendered.thumbnailPath]) {
          if (path != null && await File(path).exists()) {
            await File(path).delete();
          }
        }
      }
      if (mounted) {
        setState(() => _exporting = _grouping = false);
        if (_nativeReady) {
          _loaded = null;
          _onEdit();
        }
      }
    }
  }

  /// The dock caption for the selected sound; a linked one names its clip.
  String _soundLabel(PikoProject project) {
    if (_selVoice) return 'Voice clip';
    final sound = _selectedSound;
    if (sound == null || linkedPlacement(project, sound) == null) {
      return 'Music clip';
    }
    final n = project.clips.indexWhere((c) => c.id == sound.link!.clipId) + 1;
    return 'Sound of clip $n · moves and trims with it';
  }

  // ---------------------------------------------------- picking several ----

  void _startPicking() {
    if (_tool != null) _endTool(commit: true);
    final id = _editor.selectedId;
    setState(() => _picked = {?id});
  }

  /// Whether what is selected sits on the row [key].
  bool _selectionOn(String key) {
    final p = _editor.project;
    return switch (_sel) {
      TimelineSelection.clip ||
      TimelineSelection.transition => key == TrackLock.video,
      TimelineSelection.overlay =>
        key ==
            TrackLock.overlay(p.overlayById(_selOverlayId ?? '')?.track ?? -1),
      TimelineSelection.sound =>
        key == TrackLock.sound(_selVoice, _selectedSound?.track ?? -1),
      _ => false,
    };
  }

  void _toggleLock(String key) {
    final label = TrackLock.label(_editor.project, key);
    if (_picked != null && key == TrackLock.video) _stopPicking();
    final wasOn = _selectionOn(key);
    final locked = _editor.toggleTrackLock(key);
    if (locked && wasOn) _deselect();
    showMessage(
      context,
      locked
          ? '$label locked: nothing on it can be picked, moved or changed. Tap $label again to unlock.'
          : '$label unlocked.',
    );
  }

  void _stopPicking() {
    if (_picked == null) return;
    setState(() => _picked = null);
  }

  /// The picked clips that still exist, in the order they were picked.
  List<String> get _pickedIds {
    final live = {for (final c in _editor.project.clips) c.id};
    return [...?_picked?.where(live.contains)];
  }

  Widget _pickDock(PikoProject project, bool ready) {
    final ids = _pickedIds;
    final picked = [
      for (final c in project.clips)
        if (ids.contains(c.id)) c,
    ];
    final videos = picked.where(
      (c) => project.assetFor(c).kind == MediaKind.video,
    );
    final allMuted = videos.isNotEmpty && videos.every((c) => c.muted);
    String clips(int n) => n == 1 ? '1 clip' : '$n clips';
    return PickBar(
      count: ids.length,
      total: project.clips.length,
      allMuted: allMuted,
      canGroup: _editor.groupRun(ids) != null,
      enabled: ready,
      onAll: () => setState(
        () => _picked = {...ids, for (final c in project.clips) c.id},
      ),
      onDone: _stopPicking,
      onDuplicate: () {
        final copies = _editor.duplicateClips(ids);
        setState(() => _picked = copies.toSet());
        showMessage(
          context,
          'Copied ${clips(copies.length)} after the last one picked. The copies are picked now.',
        );
      },
      onMove: () async {
        await _run(_media.pause);
        if (!mounted) return;
        final moved = _editor.moveClips(_pickedIds, _positionMs);
        showMessage(
          context,
          moved
              ? 'Moved ${clips(ids.length)} to the cut nearest the playhead, in the same order.'
              : 'They are already there. Put the playhead on another cut, then tap Move here.',
        );
      },
      onSpeed: () async {
        final photos = picked.length - videos.length;
        final speed = await showPickSpeed(context, photos: photos);
        if (speed == null || !mounted) return;
        final n = _editor.setClipsSpeed(_pickedIds, speed);
        showMessage(
          context,
          n == 0
              ? (videos.isEmpty
                    ? 'Photos have no speed; change their length with Trim.'
                    : 'They already play at ${speed.label}.')
              : '${clips(n)} now play at ${speed.label}.',
        );
      },
      onMute: () {
        if (videos.isEmpty) {
          showMessage(context, 'Photos have no sound.');
          return;
        }
        final n = _editor.setClipsMuted(ids, !allMuted);
        showMessage(
          context,
          allMuted ? 'Sound back on for ${clips(n)}.' : 'Muted ${clips(n)}.',
        );
      },
      onMatchLook: () {
        final from = ids.first;
        final n = _editor.matchLook(from, ids);
        final number = project.clips.indexWhere((c) => c.id == from) + 1;
        showMessage(
          context,
          n == 0
              ? 'They already look like clip $number.'
              : '${clips(n)} now ${n == 1 ? 'looks' : 'look'} like clip $number, the first one picked.',
        );
      },
      onGroup: () {
        final run = _editor.groupRun(ids);
        if (run == null) return;
        _stopPicking();
        _groupClips(run: run);
      },
      onDelete: () {
        final n = _editor.removeClips(ids);
        setState(() {
          _picked = null;
          _sel = TimelineSelection.none;
        });
        showMessage(context, 'Deleted ${clips(n)}. Undo brings them back.');
      },
    );
  }

  void _breakApart() {
    final clip = _editor.selected;
    if (clip?.compound == null) return;
    final n = clip!.compound!.clips.length;
    FocusManager.instance.primaryFocus?.unfocus();
    // Close the tools panel first so the clips are seen on the timeline and the
    // break is its own undo step.
    if (_tool != null) _endTool(commit: true);
    if (_editor.breakApart(clip.id)) {
      showMessage(context, 'The $n clips are back. Undo puts the group back.');
    }
  }

  /// Asks how the photos should be joined, then applies it as one undo step.
  Future<void> _slideshow() async {
    final photos = _editor.slideshowPhotoCount;
    if (photos == 0) {
      showMessage(context, 'Put two or more photos next to each other first.');
      return;
    }
    await _run(_media.pause);
    if (!mounted) return;
    final request = await showModalBottomSheet<SlideshowRequest>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => SlideshowSheet(photos: photos),
    );
    if (request == null || !mounted) return;
    try {
      final n = _editor.applySlideshow(
        kind: request.kind,
        transitionMs: request.transitionMs,
        moves: request.moves,
      );
      await _editor.flush();
      if (mounted) showMessage(context, 'Slideshow made from $n photos.');
    } catch (error) {
      if (mounted) showMessage(context, 'Could not make the slideshow: $error');
    }
  }

  int mathMaxOverlayStart() => max(0, _editor.project.durationMs - 1);

  Future<void> _importOverlay() async {
    final start = _positionMs;
    setState(() => _importing = true);
    try {
      await _media.pause();
      final files = await FilePicker.pickFiles(type: FileType.media);
      if (files.isEmpty || !mounted) return;
      final file = files.first;
      if (file.path == null) {
        throw StateError('This file is not available on the device.');
      }
      final asset = await _media.importVisual(
        sourcePath: file.path!,
        name: file.name,
        projectDirectory: widget.repository.directoryFor(_editor.project.id),
      );
      if (!mounted) return;
      _positionMs = start.clamp(0, mathMaxOverlayStart());
      final layer = _editor.addOverlay(asset, _positionMs);
      _selectOverlay(layer.id);
      await _editor.flush();
    } catch (error) {
      if (mounted) {
        showMessage(context, 'Overlay import could not finish: $error');
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  /// Swaps the video or picture of the selected layer for another one, keeping its place and look.
  Future<void> _replaceOverlay() async {
    final id = _selOverlayId;
    if (id == null) return;
    setState(() => _importing = true);
    try {
      await _media.pause();
      final files = await FilePicker.pickFiles(type: FileType.media);
      if (files.isEmpty || !mounted) return;
      final file = files.first;
      if (file.path == null) {
        throw StateError('This file is not available on the device.');
      }
      final asset = await _media.importVisual(
        sourcePath: file.path!,
        name: file.name,
        projectDirectory: widget.repository.directoryFor(_editor.project.id),
      );
      if (!mounted) return;
      if (!_editor.replaceOverlayAsset(id, asset)) {
        showMessage(
          context,
          asset.kind == MediaKind.image
              ? 'That picture does not fit here. Free the space after this layer.'
              : 'That video does not fit here. Try a longer one or free the space after this layer.',
        );
      }
      await _editor.flush();
    } catch (error) {
      if (mounted) {
        showMessage(context, 'Replacing the overlay could not finish: $error');
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  void _setOverlayPositioning(bool value) {
    if (_positionOverlay == value) return;
    _positionOverlay = value;
    _positionedId = value ? _selOverlayId : null;
    _loaded = null;
    _onEdit();
  }

  Future<void> _importAudio() async {
    final start = _positionMs;
    setState(() => _importing = true);
    try {
      await _media.pause();
      final files = await FilePicker.pickFiles(type: FileType.audio);
      if (files.isEmpty || !mounted) return;
      if (files.length != 1) {
        throw ArgumentError('Choose one audio file to add.');
      }
      final file = files.single;
      if (file.path == null) {
        throw StateError('This file is not available on the device.');
      }
      final asset = await _media.importMedia(
        sourcePath: file.path!,
        name: file.name,
        projectDirectory: widget.repository.directoryFor(_editor.project.id),
        kind: MediaKind.audio,
      );
      if (!mounted) return;
      _editor.addAudio(asset, startMs: start);
      await _editor.flush();
    } catch (error) {
      if (mounted) showMessage(context, 'Audio could not be imported: $error');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  /// The bundled sound-effects library. Sounds are added at the playhead and the sheet stays open.
  Future<void> _openSoundLibrary() async {
    _scrubber.cancel();
    await _run(_media.pause);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => SoundLibrarySheet(media: _media, onAdd: _addSoundEffect),
    );
  }

  Future<String?> _addSoundEffect(SoundEffect effect) async {
    final start = _positionMs;
    try {
      final asset = await _media.importSoundEffect(
        effect,
        widget.repository.directoryFor(_editor.project.id),
      );
      if (!mounted) return null;
      _editor.addAudio(asset, startMs: start);
      await _editor.flush();
      return null;
    } catch (error) {
      return 'Could not add ${effect.label}: ${_plain(error)}';
    }
  }

  void _recordVoice() {
    if (_positionMs >= _editor.project.durationMs - 100) {
      showMessage(
        context,
        'Move the playhead before the end of the video to record.',
      );
      return;
    }
    _recordStartMs = _positionMs;
    _openTool(Tool.record);
  }

  Future<void> _finishRecording(String? path) async {
    final start = _recordStartMs;
    _recording = false;
    _endTool(commit: false);
    if (path != null && mounted) {
      await _addVoiceFile(
        path,
        'Voice take ${_editor.project.voiceClips.length + 1}.m4a',
        start,
        temporary: true,
      );
    }
  }

  Future<void> _importVoice() async {
    setState(() => _importing = true);
    final start = _positionMs;
    try {
      await _media.pause();
      final files = await FilePicker.pickFiles(type: FileType.audio);
      if (files.isEmpty || !mounted) return;
      if (files.length != 1 || files.single.path == null) {
        throw StateError('Choose one local audio file.');
      }
      await _addVoiceFile(files.single.path!, files.single.name, start);
    } catch (error) {
      if (mounted) showMessage(context, 'Voice import failed: $error');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  /// Opens the text-to-speech sheet, then makes the voice and places it as a voiceover at the playhead.
  Future<void> _textToSpeech() async {
    final start = _positionMs;
    await _run(_media.pause);
    if (!mounted) return;
    final request = await showModalBottomSheet<VoiceRequest>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => TextToSpeechSheet(engine: NativeVoiceEngine(_media)),
    );
    if (request == null || !mounted) return;
    setState(() => _importing = true);
    try {
      final asset = await _media.synthesizeVoice(
        text: request.text,
        name: 'AI voice ${_editor.project.voiceClips.length + 1}.wav',
        projectDirectory: widget.repository.directoryFor(_editor.project.id),
        voice: request.voice,
        rate: request.rate,
        pitch: request.pitch,
      );
      if (!mounted) return;
      _editor.addVoice(asset, start);
      await _editor.flush();
    } catch (error) {
      if (mounted) showMessage(context, 'Could not make the voice: $error');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _addVoiceFile(
    String path,
    String name,
    int start, {
    bool temporary = false,
  }) async {
    setState(() => _importing = true);
    try {
      final asset = await _media.importMedia(
        sourcePath: path,
        name: name,
        projectDirectory: widget.repository.directoryFor(_editor.project.id),
        kind: MediaKind.audio,
      );
      if (!mounted) return;
      _editor.addVoice(asset, start);
      await _editor.flush();
      if (temporary && await File(path).exists()) await File(path).delete();
    } catch (error) {
      if (mounted) {
        showMessage(
          context,
          'Could not add voice: $error${temporary ? " ? Take kept at $path" : ""}',
        );
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _aiEdit() async {
    await _run(_media.pause);
    if (!mounted) return;
    final plan = await showModalBottomSheet<EditPlan>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => AiEditSheet(project: _editor.project),
    );
    if (plan == null || !mounted) return;
    try {
      final changed = _editor.applyEditPlan(plan);
      if (plan.wantsBeatSync) {
        await _syncToBeat();
      } else if (mounted) {
        showMessage(
          context,
          changed
              ? 'Done. Undo reverts every change in one step.'
              : 'Nothing needed changing.',
        );
      }
    } catch (e) {
      if (mounted) {
        showMessage(
          context,
          'Those edits could not be applied. Your video is unchanged.',
        );
      }
    }
  }

  TimelineClip? _clipAtPlayhead() {
    final p = _editor.project;
    for (var i = 0; i < p.clips.length; i++) {
      final start = p.timeline.startsUs[i] ~/ 1000;
      if (_positionMs >= start &&
          _positionMs < start + p.clips[i].durationUs ~/ 1000) {
        return p.clips[i];
      }
    }
    return null;
  }

  Future<void> _saveCover() async {
    final base = _editor.project;
    final clip = _clipAtPlayhead();
    if (clip == null) return;
    final asset = base.assetFor(clip);
    File? temp;
    try {
      String path;
      if (asset.kind == MediaKind.image) {
        if (!asset.path.toLowerCase().endsWith('.png')) {
          showMessage(
            context,
            'Covers can be saved from video frames or PNG images.',
          );
          return;
        }
        path = asset.path;
      } else {
        final cut =
            ClipCut.at(base, clip, _positionMs) ?? ClipCut(clip.sourceInMs, 0);
        final still = await _media.freezeFrame(
          source: asset,
          sourceMs: cut.sourceMs.clamp(0, asset.durationMs - 1),
          projectDirectory: widget.repository.directoryFor(base.id),
        );
        temp = File(still.path);
        path = still.path;
      }
      final where = await _media.saveCover(path, base.name);
      if (mounted) showMessage(context, 'Cover saved to $where.');
    } catch (error) {
      if (mounted) showMessage(context, 'Could not save the cover: $error');
    } finally {
      if (temp != null && await temp.exists()) await temp.delete();
    }
  }

  Future<void> _brandKit() async {
    final store = BrandStore.forProjects(widget.repository.root);
    await store.load();
    if (!mounted) return;
    await _run(_media.pause);
    if (!mounted) return;
    var kit = store.kit;
    if (kit == null) {
      kit = await Navigator.of(context).push<BrandKit>(
        MaterialPageRoute(builder: (_) => BrandKitScreen(store: store)),
      );
      if (kit == null || !mounted) return;
    }
    final choice = await showModalBottomSheet<BrandApplyChoice>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => BrandApplySheet(
        kit: kit!,
        onEdit: () async {
          Navigator.pop(sheet);
          await Navigator.of(context).push<BrandKit>(
            MaterialPageRoute(builder: (_) => BrandKitScreen(store: store)),
          );
          if (mounted) _brandKit();
        },
      ),
    );
    if (choice == null || !mounted) return;
    try {
      final directory = widget.repository.directoryFor(_editor.project.id);
      final frame = _editor.project.frame;
      final intro = choice.intro
          ? await BrandCards.render(
              kit: kit,
              frame: frame,
              projectDirectory: directory,
              intro: true,
            )
          : null;
      final outro = choice.outro
          ? await BrandCards.render(
              kit: kit,
              frame: frame,
              projectDirectory: directory,
              intro: false,
            )
          : null;
      _editor.applyBrandKit(
        kit,
        intro: intro,
        outro: outro,
        titles: choice.titles,
        logo: choice.logo,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'The brand kit could not be applied. Your video is unchanged.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _adjustments() async {
    await _run(_media.pause);
    if (!mounted) return;
    // One undo step for everything done in the sheet; the preview follows live.
    _editor.beginTransaction();
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      // Keep the preview above the sheet visible and undimmed while keying the look.
      barrierColor: Colors.transparent,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .55,
      ),
      builder: (sheet) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
        child: SingleChildScrollView(
          child: AdjustmentSheet(
            editor: _editor,
            playheadMs: _positionMs,
            position: _positionNotifier,
            onSeek: _seekTo,
          ),
        ),
      ),
    );
    if (_editor.inTransaction) _editor.commitTransaction();
    if (mounted) _onEdit();
  }

  Future<void> _markers() async {
    await _run(_media.pause);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
        child: MarkersSheet(
          editor: _editor,
          playheadMs: _positionMs,
          onSeek: (ms) {
            setState(
              () => _positionMs = ms.clamp(0, _editor.project.durationMs),
            );
            _run(() => _media.seek(_positionMs));
          },
        ),
      ),
    );
  }

  Future<void> _captions() async {
    await _run(_media.pause);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => CaptionsSheet(
        editor: _editor,
        playheadMs: _positionMs,
        onImportSrt: _importSrt,
        onAutoCaptions: _media.supported ? _autoCaptions : null,
        onImportTranslation: () => _importSrt(translation: true),
        onSeek: (ms) {
          setState(() => _positionMs = ms.clamp(0, _editor.project.durationMs));
          _run(() => _media.seek(_positionMs));
        },
      ),
    );
  }

  Future<void> _autoCaptions() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      builder: (_) => AutoCaptionsSheet(
        editor: _editor,
        engine: NativeSpeechEngine(_media),
      ),
    );
  }

  Future<void> _importSrt({bool translation = false}) async {
    try {
      final files = await FilePicker.pickFiles(type: FileType.any);
      if (files.isEmpty || !mounted) return;
      final path = files.single.path;
      if (path == null) throw StateError('This file is not available.');
      final file = File(path);
      if (await file.length() > 2 * 1024 * 1024) {
        throw StateError('Subtitle files over 2 MB are not supported.');
      }
      if (translation) {
        final matched = _editor.importTranslationSrt(await file.readAsString());
        if (!mounted) return;
        showMessage(
          context,
          matched == 0
              ? 'No cue in that file lines up with a caption.'
              : 'Added a second line to $matched captions.',
        );
        return;
      }
      final skipped = _editor.importSrt(await file.readAsString(), offsetMs: 0);
      if (!mounted) return;
      showMessage(
        context,
        _editor.project.captions.isEmpty
            ? 'No usable captions were found in that file.'
            : 'Imported ${_editor.project.captions.captions.length} captions'
                  '${skipped > 0 ? ' ($skipped skipped)' : ''}.',
      );
    } catch (error) {
      if (mounted) {
        showMessage(context, 'Captions could not be imported: $error');
      }
    }
  }

  Future<void> _syncToBeat() async {
    final base = _editor.project;
    final music = base.audioClips.firstOrNull;
    if (music == null) return;
    await _run(_media.pause);
    _waveforms.pause();
    if (!mounted) return;
    setState(() => _importing = true);
    BeatGrid? grid;
    try {
      final wave =
          _waveforms.entries[music.assetId]?.data ??
          await _media.waveform(base.soundAsset(music));
      grid = BeatDetector.detect(wave);
    } catch (error) {
      if (mounted) {
        showMessage(context, 'The music could not be analysed: $error');
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
    if (grid == null || !mounted) return;
    if (!grid.usable) {
      showMessage(
        context,
        'No steady beat was found in this music. Try a track with clear drums or a pulse.',
      );
      return;
    }
    // The music file's beats, placed where the clip actually plays.
    final timelineGrid = grid.shifted(music.startMs - music.sourceInMs);
    final moved = _editor.syncCutsToBeats(timelineGrid);
    if (!mounted) return;
    showMessage(
      context,
      moved < 0
          ? 'Reset clip speeds to 1× first, then sync again.'
          : moved == 0
          ? 'Your cuts already sit on the beat (about ${grid.bpm.round()} BPM).'
          : 'Moved $moved cut${moved == 1 ? '' : 's'} to the beat (about ${grid.bpm.round()} BPM). Undo restores them.',
    );
  }

  Future<void> _removeSilence() async {
    final clip = _editor.selected;
    if (clip == null) return;
    final base = _editor.project;
    await _run(_media.pause);
    _waveforms.pause();
    if (!mounted) return;
    setState(() => _importing = true);
    WaveformData? wave;
    try {
      wave = await _media.waveform(base.assetFor(clip));
    } catch (error) {
      if (mounted) {
        showMessage(
          context,
          'This clip has no audio that can be analysed: $error',
        );
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
    if (wave == null || !mounted) return;
    final keeps = await showModalBottomSheet<List<SourceRange>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => SilenceSheet(clip: clip, wave: wave!),
    );
    if (keeps == null || !mounted || !identical(base, _editor.project)) return;
    _positionMs = base.startOf(clip.id);
    if (!_editor.keepOnly(clip.id, keeps)) {
      showMessage(context, 'There was nothing to remove.');
    }
  }

  Future<void> _freezeClip() async {
    final clip = _editor.selected;
    if (clip == null) return;
    final base = _editor.project;
    final asset = base.assetFor(clip);
    final editing = asset.kind == MediaKind.image;
    final position = _positionMs;
    final cut = editing ? null : FreezeFrame.cutAt(base, clip, position);
    if (!editing && cut == null) {
      showMessage(
        context,
        'Place the playhead inside the selected clip, outside dissolves, with at least 0.1 seconds on either side.',
      );
      return;
    }
    _scrubber.cancel();
    await _run(_media.pause);
    if (!mounted) return;
    final duration = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => FreezeSheet(
        editing: editing,
        initialMs: editing
            ? clip.sourceDurationMs
            : FreezeFrame.defaultDurationMs,
        maximumMs: editing
            ? asset.durationMs - clip.sourceInMs
            : FreezeFrame.maxDurationMs,
      ),
    );
    if (duration == null || !mounted || !identical(base, _editor.project)) {
      return;
    }
    if (editing) {
      _editor.updateFreezeDuration(clip.id, duration);
      return;
    }
    setState(() => _freezing = true);
    _waveforms.pause();
    MediaAsset? frame;
    var committed = false;
    try {
      frame = await _media.freezeFrame(
        source: asset,
        sourceMs: cut!.sourceMs,
        projectDirectory: widget.repository.directoryFor(base.id),
      );
      if (!mounted || !identical(base, _editor.project)) return;
      _positionMs =
          (base.timeline.startsUs[base.clips.indexOf(clip)] +
              cut.leftUs +
              500) ~/
          1000;
      _editor.insertFreeze(clip.id, position, duration, frame);
      committed = true;
      await _editor.flush();
    } catch (error) {
      if (mounted) showMessage(context, 'Could not freeze this frame: $error');
    } finally {
      // Committed images belong to history even if autosave fails.
      if (!committed && frame != null && await File(frame.path).exists()) {
        await File(frame.path).delete();
      }
      if (mounted) setState(() => _freezing = false);
    }
  }

  /// Moves the selected clip's sound onto its own music track (one undo step), or
  /// gives the sound back when the clip has already been silenced.
  Future<void> _extractAudio() async {
    final clip = _editor.selected;
    if (clip == null) return;
    if (clip.muted) {
      final gone = _editor.restoreClipSound(clip.id);
      if (gone > 0) {
        showMessage(
          context,
          'The clip plays its own sound again, and the sound taken out of it was removed. Undo brings it back.',
        );
      }
      return;
    }
    final problem = _editor.extractAudioProblem(clip);
    if (problem != null) {
      showMessage(context, problem);
      return;
    }
    final base = _editor.project;
    final asset = base.assetFor(clip);
    _scrubber.cancel();
    await _run(_media.pause);
    if (!mounted) return;
    setState(() {
      _freezing = true;
      _extracting = true;
    });
    _waveforms.pause();
    MediaAsset? audio;
    var committed = false;
    try {
      audio = await _media.extractAudio(
        source: asset,
        projectDirectory: widget.repository.directoryFor(base.id),
      );
      if (!mounted || !identical(base, _editor.project)) return;
      _editor.extractAudio(clip.id, audio);
      committed = true;
      await _editor.flush();
      if (mounted) {
        showMessage(
          context,
          'Sound moved to a music track, linked to the clip: it moves, trims and splits with it. Unlink it to edit it on its own.',
        );
      }
    } catch (error) {
      if (mounted) {
        showMessage(context, 'Could not extract the sound: ${_plain(error)}');
      }
    } finally {
      if (!committed && audio != null && await File(audio.path).exists()) {
        await File(audio.path).delete();
      }
      if (mounted) {
        setState(() {
          _freezing = false;
          _extracting = false;
        });
      }
    }
  }

  /// Swaps the footage of the selected clip for another video or photo, keeping its place and look.
  Future<void> _replaceClipMedia() async {
    final clip = _editor.selected;
    if (clip == null) return;
    final base = _editor.project;
    final old = base.assetFor(clip);
    if (old.kind == MediaKind.audio) return;
    setState(() => _importing = true);
    MediaAsset? imported;
    var committed = false;
    try {
      await _run(_media.pause);
      final files = await FilePicker.pickFiles(
        type: old.kind == MediaKind.image ? FileType.image : FileType.video,
      );
      if (files.isEmpty || !mounted) return;
      final file = files.first;
      if (file.path == null) {
        throw StateError('This file is not available on the device.');
      }
      final directory = widget.repository.directoryFor(base.id);
      imported = old.kind == MediaKind.image
          ? await PhotoImport.importPhoto(
              sourcePath: file.path!,
              name: file.name,
              projectDirectory: directory,
            )
          : await _media.importVideo(
              sourcePath: file.path!,
              name: file.name,
              projectDirectory: directory,
            );
      if (!mounted || !identical(base, _editor.project)) return;
      _editor.replaceClipMedia(clip.id, imported);
      committed = true;
      await _editor.flush();
      if (mounted) {
        showMessage(
          context,
          'Clip replaced. It starts at the beginning of the new ${old.kind == MediaKind.image ? 'photo' : 'video'}; use Trim to pick a part.',
        );
      }
    } catch (error) {
      if (mounted) {
        showMessage(context, 'Could not replace the clip: ${_plain(error)}');
      }
    } finally {
      if (!committed && imported != null) {
        for (final path in [imported.path, imported.thumbnailPath]) {
          if (path != null && await File(path).exists()) {
            await File(path).delete();
          }
        }
      }
      if (mounted) setState(() => _importing = false);
    }
  }

  /// Swaps the selected video clip onto a reversed copy of the part it uses (one undo step).
  Future<void> _reverseClip() async {
    final clip = _editor.selected;
    if (clip == null) return;
    final problem = _editor.reverseProblem(clip);
    if (problem != null) {
      showMessage(context, problem);
      return;
    }
    final base = _editor.project;
    final asset = base.assetFor(clip);
    _scrubber.cancel();
    await _run(_media.pause);
    if (!mounted) return;
    setState(() {
      _freezing = true;
      _reversing = true;
    });
    _waveforms.pause();
    MediaAsset? reversed;
    var committed = false;
    try {
      reversed = await _media.reverseClip(
        source: asset,
        startMs: clip.sourceInMs,
        endMs: clip.sourceOutMs,
        projectDirectory: widget.repository.directoryFor(base.id),
      );
      if (!mounted || !identical(base, _editor.project)) return;
      _editor.reverseClip(clip.id, reversed);
      committed = true;
      await _editor.flush();
      if (mounted) {
        showMessage(
          context,
          'Clip reversed. Tap Reverse again to play it forwards.',
        );
      }
    } catch (error) {
      if (mounted) {
        showMessage(context, 'Could not reverse the clip: ${_plain(error)}');
      }
    } finally {
      if (!committed &&
          reversed != null &&
          await File(reversed.path).exists()) {
        await File(reversed.path).delete();
      }
      if (mounted) {
        setState(() {
          _freezing = false;
          _reversing = false;
        });
      }
    }
  }

  /// Finds the people in a clip or overlay layer on the phone and turns background removal on,
  /// keeping the current background settings when it is run again.
  // ---- motion tracking: a sticker, layer or mask follows something in the main clip.

  /// Why tracking can't start now, or null.
  String? _trackProblem(_TrackKind kind, String id) {
    final p = _editor.project;
    final clip = _clipAtPlayhead();
    if (clip == null) return 'Move the playhead onto a video clip first.';
    if (p.assetFor(clip).kind != MediaKind.video) {
      return 'Tracking follows something in a video, not a photo.';
    }
    final i = p.clips.indexWhere((c) => c.id == clip.id);
    final clipEnd = p.timeline.startsMs[i] + clip.durationMs;
    if (clipEnd - _positionMs < 200) {
      return 'Move the playhead back a little: tracking runs from the playhead to the end.';
    }
    switch (kind) {
      case _TrackKind.sticker:
        final s = p.stickers.where((s) => s.id == id).firstOrNull;
        if (s == null) return 'Pick a sticker first.';
        if (_positionMs < s.startMs || _positionMs >= s.endMs - 100) {
          return 'Move the playhead to where the sticker shows.';
        }
      case _TrackKind.layer:
        final o = p.overlayById(id);
        if (o == null) return 'Pick a layer first.';
        if (_positionMs < o.startMs ||
            _positionMs >= o.startMs + o.visibleMs(p.durationMs) - 100) {
          return 'Move the playhead to where the layer shows.';
        }
      case _TrackKind.mask:
        final c = p.clips.where((c) => c.id == id).firstOrNull;
        if (c?.mask == null) return 'Turn on a mask first.';
        if (c!.id != clip.id) return 'Move the playhead onto this clip.';
      case _TrackKind.title:
        final c = p.clips.where((c) => c.id == id).firstOrNull;
        final t = c?.title;
        if (t == null) return 'Add text to this clip first.';
        if (c!.id != clip.id) return 'Move the playhead onto this clip.';
        final at = _sourceMsAtPlayhead(c);
        if (at < t.sourceInMs || at >= t.sourceOutMs - 100) {
          return 'Move the playhead to where the text shows.';
        }
    }
    return null;
  }

  /// The clip title's box as a share of the frame, measured at the export size.
  (double, double) _titleShare(ClipTitle t) {
    final f = _editor.project.frame;
    final (w, h) = titleGuideBox(
      t,
      Size(f.width.toDouble(), f.height.toDouble()),
    );
    return (w / f.width, h / f.height);
  }

  /// Lets the finger draw the path a clip's text runs along, on the preview.
  Future<void> _beginPathDraw(String clipId) async {
    if (_track != null) return;
    _scrubber.cancel();
    await _run(_media.pause);
    if (mounted) setState(() => _pathFor = clipId);
  }

  void _applyTitlePath(String clipId, List<(double, double)> stroke) {
    final path = titlePathFromStroke(stroke);
    if (path == null) {
      showMessage(context, 'Draw a longer line for the text to run along.');
      return;
    }
    final c = _editor.project.clips.where((c) => c.id == clipId).firstOrNull;
    final t = c?.title;
    if (c != null && t != null) {
      final f = _editor.project.frame;
      _editor.updateTitle(
        c.id,
        titleOnPath(
          t,
          path,
          Size(f.width.toDouble(), f.height.toDouble()),
          _sourceMsAtPlayhead(c),
        ),
      );
    }
    setState(() => _pathFor = null);
  }

  Widget _pathBar() => Container(
    key: const ValueKey('title-path-bar'),
    padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: .72),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: [
        const Expanded(
          child: Text(
            'Draw the path with one finger, starting where the text should begin.',
            style: TextStyle(fontSize: 12),
          ),
        ),
        TextButton(
          key: const ValueKey('title-path-cancel'),
          onPressed: () => setState(() => _pathFor = null),
          child: const Text('Cancel'),
        ),
      ],
    ),
  );

  /// Puts the box on the preview where the item is now, ready to be moved onto what it should follow.
  Future<void> _beginTracking(_TrackKind kind, String id) async {
    if (_track?.progress != null) return;
    final problem = _trackProblem(kind, id);
    if (problem != null) {
      showMessage(context, problem);
      return;
    }
    _scrubber.cancel();
    await _run(_media.pause);
    if (!mounted) return;
    final p = _editor.project;
    final pa = p.frame.width / p.frame.height;
    var cx = .5, cy = .5;
    switch (kind) {
      case _TrackKind.sticker:
        final s = p.stickers.firstWhere((s) => s.id == id);
        final shown = s.at(_positionMs - s.startMs);
        cx = (shown.x + 1) / 2;
        cy = (shown.y + 1) / 2;
      case _TrackKind.layer:
        final o = p.overlayById(id)!;
        final asset = p.assetOfOverlay(o);
        final sa = asset.width / max(1, asset.height);
        final t = (o.sourceInMs + _positionMs - o.startMs).toDouble();
        cx = (o.keys.valueAt('x', t, o.centerX()) + 1) / 2;
        cy = (o.keys.valueAt('y', t, o.centerY(pa, sa)) + 1) / 2;
      case _TrackKind.mask:
        final c = p.clips.firstWhere((c) => c.id == id);
        final m = maskAt(c.mask!, c.anim, _sourceMsAtPlayhead(c).toDouble());
        cx = m.x;
        cy = 1 - m.y;
      case _TrackKind.title:
        final c = p.clips.firstWhere((c) => c.id == id);
        final t = c.title!;
        final at = _sourceMsAtPlayhead(c).toDouble();
        final (bw, bh) = _titleShare(t);
        // Start on the text's centre (see FollowPlan.title).
        cx = (t.keys.valueAt('x', at, t.x) * max(.05, .9 - bw) + 1) / 2;
        cy = (t.keys.valueAt('y', at, t.y) * max(.05, .9 - bh) + 1) / 2;
    }
    // A square of a quarter of the canvas's short side: big enough to grab on a small preview.
    const side = 1 / 4;
    setState(
      () => _track = _TrackJob(
        kind,
        id,
        TrackBox(
          cx,
          cy,
          side * min(1.0, 1 / pa),
          side * min(1.0, pa),
        ).clamped(),
      ),
    );
  }

  void _stopTracking() {
    final job = _track;
    if (job == null) return;
    if (job.progress != null) {
      unawaited(_media.cancelTrack());
      return;
    }
    setState(() => _track = null);
  }

  Future<void> _runTracking() async {
    final job = _track;
    if (job == null || job.progress != null) return;
    final problem = _trackProblem(job.kind, job.id);
    if (problem != null) {
      showMessage(context, problem);
      return;
    }
    final base = _editor.project;
    final clip = _clipAtPlayhead()!;
    final i = base.clips.indexWhere((c) => c.id == clip.id);
    final clipStart = base.timeline.startsMs[i];
    var endTimeline = clipStart + clip.durationMs;
    switch (job.kind) {
      case _TrackKind.sticker:
        endTimeline = min(
          endTimeline,
          base.stickers.firstWhere((s) => s.id == job.id).endMs,
        );
      case _TrackKind.layer:
        final o = base.overlayById(job.id)!;
        endTimeline = min(
          endTimeline,
          o.startMs + o.visibleMs(base.durationMs),
        );
      case _TrackKind.mask:
        break;
      case _TrackKind.title:
        endTimeline = min(
          endTimeline,
          FollowPlan.timelineMs(clip, clipStart, clip.title!.sourceOutMs),
        );
    }
    final startMs = _sourceMsAtPlayhead(clip);
    final endMs = min(
      startMs + 120000,
      clip.sourceInMs + clip.sourceOffsetMsAt((endTimeline - clipStart) * 1000),
    );
    setState(() => job.progress = 0);
    final sub = _media.events.where((e) => e['type'] == 'track').listen((e) {
      if (mounted && identical(_track, job)) {
        setState(() => job.progress = (e['progress'] as num).toDouble());
      }
    });
    try {
      final result = await _media.trackMotion(
        project: base,
        clip: clip,
        startMs: startMs,
        endMs: endMs,
        box: job.box,
        shape: job.shape,
      );
      if (!mounted) return;
      final now = _editor.project;
      final c = now.clips.where((c) => c.id == clip.id).firstOrNull;
      if (c == null) return;
      final ci = now.clips.indexOf(c);
      final start = now.timeline.startsMs[ci];
      final aspect = now.frame.width / now.frame.height;
      switch (job.kind) {
        case _TrackKind.sticker:
          final s = now.stickers.where((s) => s.id == job.id).firstOrNull;
          if (s == null) return;
          _editor.updateSticker(
            FollowPlan.sticker(s, result, c, start, aspect: aspect),
          );
        case _TrackKind.layer:
          final o = now.overlayById(job.id);
          if (o == null) return;
          final asset = now.assetOfOverlay(o);
          _editor.updateOverlay(
            FollowPlan.layer(
              o,
              result,
              c,
              start,
              aspect,
              asset.width / max(1, asset.height),
            ),
          );
        case _TrackKind.mask:
          _editor.updateAnim(
            c.id,
            FollowPlan.mask(c, result, aspect: aspect).anim,
          );
        case _TrackKind.title:
          final t = c.title;
          if (t == null) return;
          _editor.updateTitle(
            c.id,
            FollowPlan.title(c, result, _titleShare(t), aspect: aspect).title,
          );
      }
      await _editor.flush();
      if (!mounted) return;
      final from = FollowPlan.timelineMs(c, start, result.samples.first.ms);
      final to = FollowPlan.timelineMs(c, start, result.samples.last.ms);
      String s(int ms) => '${(ms / 1000).toStringAsFixed(1)} s';
      showMessage(
        context,
        result.lostAtMs != null
            ? 'Lost it at ${s(FollowPlan.timelineMs(c, start, result.lostAtMs!))}. It follows from ${s(from)} to ${s(to)}; after that it stays as it was.'
            : result.shape
            ? 'It now follows the picture, growing and turning with it, from ${s(from)} to ${s(to)}. Fine-tune it in Keyframes.'
            : 'It now follows the picture from ${s(from)} to ${s(to)}. Fine-tune it in Keyframes.',
      );
    } on PlatformException catch (error) {
      if (mounted && error.code != 'CANCELLED') {
        showMessage(context, error.message ?? 'Tracking failed.');
      }
    } on FormatException catch (error) {
      if (mounted) showMessage(context, error.message);
    } finally {
      await sub.cancel();
      if (mounted && identical(_track, job)) {
        setState(() => _track = null);
        _flushReload();
      }
    }
  }

  Widget _trackBar(_TrackJob job) {
    final busy = job.progress != null;
    return Container(
      key: const ValueKey('track-bar'),
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: .72),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: busy
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Following… ${((job.progress ?? 0) * 100).round()}%',
                        style: const TextStyle(fontSize: 12),
                      ),
                      const SizedBox(height: 4),
                      LinearProgressIndicator(
                        value: job.progress,
                        color: pikoLime,
                      ),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Put the box on what to follow. Drag its corner to size it.',
                        style: TextStyle(fontSize: 12),
                      ),
                      const SizedBox(height: 4),
                      FilterChip(
                        key: const ValueKey('track-shape'),
                        label: const Text('Size & turn too'),
                        selected: job.shape,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onSelected: (on) => setState(() => job.shape = on),
                      ),
                    ],
                  ),
          ),
          TextButton(
            key: const ValueKey('track-cancel'),
            onPressed: _stopTracking,
            child: const Text('Cancel'),
          ),
          if (!busy)
            FilledButton(
              key: const ValueKey('track-go'),
              onPressed: _runTracking,
              child: const Text('Track'),
            ),
        ],
      ),
    );
  }

  Future<void> _removeBackground({String? clipId, String? overlayId}) async {
    if (_cutoutProgress.value != null) {
      showMessage(
        context,
        'Already removing a background. Wait for it or cancel it.',
      );
      return;
    }
    final base = _editor.project;
    final clip = clipId == null
        ? null
        : base.clips.where((c) => c.id == clipId).firstOrNull;
    final layer = overlayId == null ? null : base.overlayById(overlayId);
    if (clip == null && layer == null) return;
    final asset = clip != null
        ? base.assetFor(clip)
        : base.assetOfOverlay(layer!);
    final inMs = clip?.sourceInMs ?? layer!.sourceInMs;
    final outMs = clip?.sourceOutMs ?? layer!.sourceOutMs;
    final problem = _editor.cutoutProblem(asset, inMs, outMs);
    if (problem != null) {
      showMessage(context, problem);
      return;
    }
    _scrubber.cancel();
    await _run(_media.pause);
    if (!mounted) return;
    _cutoutFor = clipId ?? overlayId;
    _cutoutProgress.value = 0;
    final sub = _media.events.where((e) => e['type'] == 'matte').listen((e) {
      if (mounted) {
        _cutoutProgress.value = (e['progress'] as num).toDouble();
      }
    });
    File? made;
    var committed = false;
    try {
      made = await _media.makeMatte(
        source: asset,
        startMs: inMs,
        endMs: outMs,
        projectDirectory: widget.repository.directoryFor(base.id),
      );
      if (!mounted) return;
      final now = _editor.project;
      final old = clipId != null
          ? now.clips.where((c) => c.id == clipId).firstOrNull?.cutout
          : now.overlayById(overlayId!)?.cutout;
      final next = ClipCutout(
        matte: made.path,
        fromMs: inMs,
        toMs: outMs,
        background: old?.background ?? CutoutBackground.none,
        color: old?.color ?? cutoutColors.first,
        feather: old?.feather ?? .3,
        invert: old?.invert ?? false,
      );
      if (clipId != null) {
        if (!now.clips.any((c) => c.id == clipId)) return;
        _editor.updateCutout(clipId, next);
      } else {
        if (now.overlayById(overlayId!) == null) return;
        _editor.updateOverlayCutout(overlayId, next);
      }
      committed = true;
      await _editor.flush();
      if (mounted) {
        showMessage(
          context,
          clipId != null
              ? 'Background removed. Choose what shows behind the person.'
              : 'Background removed. The clip underneath now shows around the person.',
        );
      }
    } on PlatformException catch (error) {
      if (mounted && error.code != 'CANCELLED') {
        showMessage(
          context,
          'Could not remove the background: ${error.message ?? error.code}',
        );
      }
    } catch (error) {
      if (mounted) {
        showMessage(
          context,
          'Could not remove the background: ${_plain(error)}',
        );
      }
    } finally {
      await sub.cancel();
      if (mounted) _cutoutProgress.value = null;
      _cutoutFor = null;
      if (!committed && made != null && await made.exists()) {
        await made.delete();
      }
    }
  }

  /// Measures the shake of clip [clipId] and turns Stabilize on for it (keeping a chosen strength).
  Future<void> _stabilize(String clipId) async {
    if (_steadyProgress.value != null) {
      showMessage(
        context,
        'Already measuring a clip. Wait for it or cancel it.',
      );
      return;
    }
    final base = _editor.project;
    final clip = base.clips.where((c) => c.id == clipId).firstOrNull;
    if (clip == null) return;
    final problem = _editor.steadyProblem(clip);
    if (problem != null) {
      showMessage(context, problem);
      return;
    }
    _scrubber.cancel();
    await _run(_media.pause);
    if (!mounted) return;
    _steadyFor = clipId;
    _steadyProgress.value = 0;
    final sub = _media.events.where((e) => e['type'] == 'stabilize').listen((
      e,
    ) {
      if (mounted) _steadyProgress.value = (e['progress'] as num).toDouble();
    });
    try {
      final made = await _media.stabilize(
        project: base,
        clip: clip,
        level: clip.steady?.level ?? SteadyLevel.smooth,
      );
      if (!mounted) return;
      final now = _editor.project.clips
          .where((c) => c.id == clipId)
          .firstOrNull;
      if (now == null) return;
      _editor.updateSteady(clipId, made);
      if (mounted) {
        showMessage(
          context,
          'Steadied. It zooms in ${((made.zoom - 1) * 100).round()}% to hide the edges; choose how steady below.',
        );
      }
    } on PlatformException catch (error) {
      if (mounted && error.code != 'CANCELLED') {
        showMessage(
          context,
          'Could not stabilize: ${error.message ?? error.code}',
        );
      }
    } catch (error) {
      if (mounted) {
        showMessage(context, 'Could not stabilize: ${_plain(error)}');
      }
    } finally {
      await sub.cancel();
      if (mounted) _steadyProgress.value = null;
      _steadyFor = null;
    }
  }

  String _plain(Object error) =>
      error is PlatformException ? (error.message ?? '$error') : '$error';

  Future<void> _export() async {
    if (_positionOverlay) _setOverlayPositioning(false);
    _scrubber.cancel();
    await _run(_media.pause);
    if (!mounted) return;
    final options = await showModalBottomSheet<ExportOptions>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => ExportSheet(
        project: _editor.project,
        initial: _exportOptions,
        support: _media.supported
            ? _media
                  .exportSupport(_editor.project)
                  .then<ExportSupport?>((s) => s)
                  .catchError((_) => null)
            : null,
      ),
    );
    if (options == null || !mounted) return;
    _exportOptions = options;
    _waveforms.pause();
    setState(() {
      _exporting = true;
      _cancelExportRequested = false;
      _progress = null;
    });
    try {
      await _media.pause();
      await _editor.flush();
      if (_cancelExportRequested) return;
      if (options.audioOnly && options.stems) {
        await _exportStems(options);
        return;
      }
      final output = await _media.export(_editor.project, options: options);
      if (!mounted) return;
      setState(() => _exporting = false);
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(
            Icons.check_circle_outline_rounded,
            color: pikoLime,
            size: 40,
          ),
          title: Text(
            options.audioOnly
                ? 'Your audio is ready.'
                : 'One story, ready to go.',
          ),
          content: Text(
            options.audioOnly
                ? 'Your ${options.audioFormat.label} was saved to ${output['location']}. Open it in your music app or share it now.'
                : 'Your ${output['width']} × ${output['height']} MP4 was saved to ${output['location']}. Open it in your gallery or share it now.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Done'),
            ),
            FilledButton.icon(
              onPressed: () => _run(
                () => _media.share(
                  output['uri'] as String,
                  audio: options.audioOnly,
                ),
              ),
              icon: const Icon(Icons.ios_share_rounded, size: 17),
              label: Text(options.audioOnly ? 'Share audio' : 'Share video'),
            ),
          ],
        ),
      );
    } on PlatformException catch (error) {
      if (mounted && error.code != 'CANCELLED') {
        showMessage(context, 'Export failed: ${error.message}');
      }
    } catch (error) {
      if (mounted) showMessage(context, 'Export failed: $error');
    } finally {
      if (mounted) {
        setState(() => _exporting = false);
        if (_nativeReady) {
          _loaded = null;
          _onEdit();
        }
      }
    }
  }

  /// Saves each group of sounds as its own file, one after another.
  Future<void> _exportStems(ExportOptions options) async {
    final project = _editor.project;
    final stems = stemsWithSound(project);
    final saved = <(AudioStem, String)>[];
    final silent = <AudioStem>[];
    try {
      for (final (i, stem) in stems.indexed) {
        if (_cancelExportRequested || !mounted) return;
        setState(() {
          _stemStatus = 'Stem ${i + 1} of ${stems.length} · ${stem.label}';
          _progress = null;
        });
        try {
          final output = await _media.export(
            project.copyWith(name: '${project.name} ${stem.label}'),
            options: options.copyWith(stem: stem),
          );
          saved.add((stem, output['location'] as String));
        } on PlatformException catch (error) {
          // A video clip without its own sound track only shows up as silent here.
          if (error.code != 'CANCELLED' &&
              (error.message ?? '').contains('has no sound')) {
            silent.add(stem);
            continue;
          }
          rethrow;
        }
      }
    } finally {
      if (mounted) setState(() => _stemStatus = null);
    }
    if (!mounted) return;
    setState(() => _exporting = false);
    if (saved.isEmpty) {
      showMessage(context, 'None of the stems had any sound.');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(
          Icons.check_circle_outline_rounded,
          color: pikoLime,
          size: 40,
        ),
        title: Text('${saved.length} stems are ready.'),
        content: Text(
          [
            'Saved as ${options.audioFormat.label} files in Music/Piko:',
            for (final (stem, location) in saved)
              '• ${stem.label}: ${location.split('/').last}',
            if (silent.isNotEmpty)
              'Skipped (no sound): ${silent.map((s) => s.label).join(', ')}.',
          ].join('\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> _cancelExport() async {
    setState(() => _cancelExportRequested = true);
    await _run(_media.cancelExport);
  }

  // ===================================================================
  // Editor interaction model: one selection, one active tool, one
  // transaction. Back exits the tool, then the selection, then the screen.
  // ===================================================================

  void _reloadSoon() {
    if (_reloadTimer?.isActive ?? false) return;
    _reloadTimer = Timer(const Duration(milliseconds: 220), () {
      _reloadTimer = null;
      if (mounted) _reloadNow();
    });
  }

  void _flushReload() {
    _reloadTimer?.cancel();
    _reloadTimer = null;
    if (mounted) _reloadNow();
  }

  void _select(
    TimelineSelection sel, {
    String? id,
    bool voice = false,
    String? from,
  }) {
    if (_tool != null) _endTool(commit: true);
    setState(() {
      _picked = null;
      _sel = sel;
      _selSoundId = sel == TimelineSelection.sound ? id : null;
      _selOverlayId = sel == TimelineSelection.overlay ? id : null;
      _selVoice = voice;
      _selTransitionFrom = sel == TimelineSelection.transition ? from : null;
    });
    if (id != null &&
        (sel == TimelineSelection.clip || sel == TimelineSelection.text)) {
      _editor.select(id);
    }
    _syncPositioning();
  }

  void _deselect() {
    // While picking, a tap on an empty part of the timeline leaves the picks alone.
    if (_picked != null) return;
    if (_tool != null) _endTool(commit: true);
    if (_sel == TimelineSelection.none) return;
    setState(() => _sel = TimelineSelection.none);
    _syncPositioning();
  }

  void _syncPositioning() {
    final want =
        (_sel == TimelineSelection.overlay || _tool == Tool.overlay) &&
        _selOverlayId != null;
    final id = want ? _selOverlayId : null;
    if (want != _positionOverlay || id != _positionedId) {
      _positionOverlay = want;
      _positionedId = id;
      _loaded = null;
      _onEdit();
    }
  }

  Future<void> _back() async {
    if (_fullscreen) {
      setState(() => _fullscreen = false);
    } else if (_picked != null) {
      _stopPicking();
    } else if (_tool != null) {
      _endTool(commit: false);
    } else if (_sel != TimelineSelection.none) {
      _deselect();
    } else {
      await _leave();
    }
  }

  /// First and last moments at which [id] is on screen without a dissolve
  /// partner, so edits to it are visible there.
  (int, int) _visibleSpan(String id) {
    final p = _editor.project;
    final i = p.clips.indexWhere((c) => c.id == id);
    if (i < 0) return (0, 0);
    final start = p.timeline.startsMs[i] + p.timeline.overlapsMs[i];
    final tail = i + 1 < p.clips.length ? p.timeline.overlapsMs[i + 1] : 0;
    final end = max(
      start,
      p.timeline.startsMs[i] + p.clips[i].durationMs - tail - 40,
    );
    return (start, end);
  }

  void _selectClip(String id) {
    final picked = _picked;
    if (picked != null) {
      setState(() {
        if (!picked.remove(id)) picked.add(id);
      });
      return;
    }
    final (start, end) = _visibleSpan(id);
    final inside = _positionMs >= start && _positionMs <= end;
    _select(TimelineSelection.clip, id: id);
    if (!inside) _seekTo(start);
  }

  void _selectOverlay(String id) {
    final layer = _editor.project.overlayById(id);
    if (layer == null) return;
    _select(TimelineSelection.overlay, id: id);
    final inside =
        _positionMs >= layer.startMs &&
        _positionMs <
            layer.startMs + layer.visibleMs(_editor.project.durationMs);
    if (!inside) _seekTo(layer.startMs);
  }

  void _seekTo(int ms) {
    final clamped = ms.clamp(0, _editor.project.durationMs);
    setState(() => _positionMs = clamped);
    if (_nativeReady) _run(() => _media.seek(clamped));
  }

  void _openTool(
    Tool tool, {
    TextTab textTab = TextTab.text,
    int overlayTab = 1,
  }) {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_tool != null) _endTool(commit: true);
    _scrubber.cancel();
    _run(_media.pause);
    final clip = _editor.selected;
    final needsClip = const {
      Tool.speed,
      Tool.motion,
      Tool.transform,
      Tool.crop,
      Tool.adjust,
      Tool.grade,
      Tool.keyframes,
      Tool.clipAudio,
      Tool.mask,
      Tool.chromaKey,
      Tool.cutout,
      Tool.steady,
      Tool.qualifier,
      Tool.filters,
      Tool.effects,
      Tool.text,
      Tool.trim,
      Tool.tools,
    }.contains(tool);
    if (needsClip && clip == null) return;
    final editing =
        tool != Tool.audioMenu && tool != Tool.record && tool != Tool.tools;
    if (editing) _editor.beginTransaction();
    setState(() {
      _tool = tool;
      _textTab = textTab;
      _overlayTab = overlayTab;
      _overlayShownTab = overlayTab;
    });
    switch (tool) {
      case Tool.motion:
        // Start from a sensible preset so the first frame is already visible.
        if (clip!.transform.motion == null) {
          _editor.updateMotion(clip.id, MotionPreset.zoomIn.build(clip));
        }
        _motionEnd.value = false;
        _seekTo(_visibleSpan(clip.id).$1);
      case Tool.text:
        final title = clip!.title;
        if (title != null) {
          final p = _editor.project;
          final off =
              clip.timelineUsFor((title.sourceInMs - clip.sourceInMs) * 1000) ~/
              1000;
          final start = p.startOf(clip.id) + off;
          final end =
              start +
              clip.timelineUsSpan(title.sourceInMs, title.sourceOutMs) ~/ 1000;
          if (_positionMs < start || _positionMs >= end) _seekTo(start);
        }
      case Tool.keyframes:
        final (a, b) = _visibleSpan(clip!.id);
        if (_positionMs < a || _positionMs > b) _seekTo(a);
      case Tool.textItem:
        _seekIntoTextItem();
      case Tool.speed:
      case Tool.trim:
        final (a, b) = _visibleSpan(clip!.id);
        if (_positionMs < a || _positionMs > b) _seekTo(a);
      default:
    }
    _syncPositioning();
  }

  /// Done keeps the edits as ONE undo step; Cancel restores the project.
  void _endTool({required bool commit}) {
    final tool = _tool;
    if (tool == null) return;
    // A tracking box belongs to the panel that opened it; a run in progress is stopped.
    if (_track?.progress != null) unawaited(_media.cancelTrack());
    _track = null;
    _replayTimer?.cancel();
    _rangeTimer?.cancel();
    if (commit) {
      _editor.commitTransaction();
    } else {
      _editor.cancelTransaction();
    }
    setState(() => _tool = null);
    _flushReload();
    _syncPositioning();
    if (_sel == TimelineSelection.transition) {
      setState(() => _sel = TimelineSelection.none);
    }
  }

  // ---- gestures that may or may not already be inside a tool transaction.
  bool _ownsTx = false;
  void _gestureBegin() {
    _run(_media.pause);
    _ownsTx = !_editor.inTransaction;
    if (_ownsTx) _editor.beginTransaction();
  }

  void _gestureEnd() {
    if (_ownsTx) _editor.commitTransaction();
    _ownsTx = false;
  }

  // ---- playing a stretch of the timeline while a panel stays open.
  Future<void> _playRange(int fromMs, int toMs) async {
    _rangeTimer?.cancel();
    _flushReload();
    try {
      await _loadFuture;
    } catch (_) {}
    for (
      var i = 0;
      i < 60 && (_previewLoading || !identical(_loaded, _editor.project));
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (!mounted) return;
    }
    final end = min(toMs, _editor.project.durationMs);
    final start = fromMs.clamp(0, max(0, end - 50)).toInt();
    await _run(() => _media.seek(start));
    _transportCommands++;
    setState(() {
      _positionMs = start;
      _playing = true;
      _ended = false;
    });
    try {
      await _media.play();
    } catch (_) {
      if (mounted) setState(() => _playing = false);
    } finally {
      _transportCommands--;
    }
    _rangeTimer = Timer(
      Duration(milliseconds: max(100, end - start)),
      () async {
        await _run(_media.pause);
        if (mounted) setState(() => _playing = false);
      },
    );
  }

  void _playClip(TimelineClip clip) {
    final (start, end) = _visibleSpan(clip.id);
    _playRange(start, end);
  }

  void _replayTransition(String fromId) {
    _replayTimer?.cancel();
    _replayTimer = Timer(const Duration(milliseconds: 420), () {
      final p = _editor.project;
      final i = p.clips.indexWhere((c) => c.id == fromId);
      if (i < 0 || i + 1 >= p.clips.length) return;
      final start = p.timeline.startsMs[i + 1];
      final overlap = p.timeline.overlapsMs[i + 1];
      _playRange(start - 600, start + overlap + 600);
    });
  }

  void _selectTransition(String fromId) {
    final p = _editor.project;
    final i = p.clips.indexWhere((c) => c.id == fromId);
    if (i < 0 || i + 1 >= p.clips.length) return;
    _select(TimelineSelection.transition, from: fromId);
    _openTool(Tool.transition);
    final start = p.timeline.startsMs[i + 1];
    _seekTo(start + p.timeline.overlapsMs[i + 1] ~/ 2);
  }

  // ---- timeline scrubbing
  void _onScrub(DragPhase phase, int ms) {
    if (!_nativeReady) return;
    switch (phase) {
      case DragPhase.start:
        _seeking = true;
        _scrubber.cancel();
        _run(_media.beginScrub);
        setState(() => _positionMs = ms);
        _scrubber.request(ms);
      case DragPhase.update:
        setState(() => _positionMs = ms);
        _scrubber.request(ms);
      case DragPhase.end:
        _scrubber.cancel();
        _run(() => _media.endScrub(ms)).then((_) {
          if (mounted) setState(() => _seeking = false);
        });
    }
  }

  // ---- trimming by dragging handles on the timeline
  TimelineClip? _edgeBase;
  void _onClipEdge(String id, bool leading, DragPhase phase, double deltaMs) {
    final p = _editor.project;
    final clip = p.clips.where((c) => c.id == id).firstOrNull;
    if (phase == DragPhase.start) {
      if (clip == null) return;
      _edgeBase = clip;
      _gestureBegin();
      return;
    }
    final base = _edgeBase;
    if (base == null) return;
    final asset = p.assetFor(base);
    final delta =
        (deltaMs *
                base.speedAtSourceMs(
                  leading ? base.sourceInMs : base.sourceOutMs,
                ))
            .round();
    if (leading) {
      final next = (base.sourceInMs + delta)
          .clamp(0, base.sourceOutMs - 100)
          .toInt();
      _editor.trim(id, next, base.sourceOutMs);
    } else {
      final next = (base.sourceOutMs + delta)
          .clamp(base.sourceInMs + 100, asset.durationMs)
          .toInt();
      _editor.trim(id, base.sourceInMs, next);
    }
    if (phase == DragPhase.end) {
      _gestureEnd();
      _edgeBase = null;
      _flushReload();
    }
  }

  Sticker? _stickerBase;
  void _onStickerDrag(String id, String kind, DragPhase phase, double deltaMs) {
    if (phase == DragPhase.start) {
      _stickerBase = _editor.project.stickers
          .where((s) => s.id == id)
          .firstOrNull;
      if (_stickerBase != null) _gestureBegin();
      return;
    }
    final base = _stickerBase;
    if (base == null) return;
    _editor.dragSticker(base, kind, deltaMs.round());
    if (phase == DragPhase.end) {
      _gestureEnd();
      _stickerBase = null;
      _flushReload();
      final s = _editor.project.stickers.where((s) => s.id == id).firstOrNull;
      if (s != null) {
        // Show the frame at the edge that moved.
        _seekTo(kind == 'right' ? max(s.startMs, s.endMs - 1) : s.startMs);
      }
    }
  }

  TextItem? _textItemBase;
  void _onTextItemDrag(
    String id,
    String kind,
    DragPhase phase,
    double deltaMs,
  ) {
    if (phase == DragPhase.start) {
      _textItemBase = _editor.textItem(id);
      if (_textItemBase != null) _gestureBegin();
      return;
    }
    final base = _textItemBase;
    if (base == null) return;
    _editor.dragTextItem(base, kind, deltaMs.round());
    if (phase == DragPhase.end) {
      _gestureEnd();
      _textItemBase = null;
      _flushReload();
      final t = _editor.textItem(id);
      if (t != null) {
        // Show the frame at the edge that moved.
        _seekTo(kind == 'right' ? max(t.startMs, t.endMs - 1) : t.startMs);
      }
    }
  }

  /// The text item being edited, when the Text panel for items is open.
  TextItem? get _openTextItem =>
      _tool == Tool.textItem ? _editor.textItem(_textItemSel.value) : null;

  /// Puts the playhead inside the text item being edited (a little in, past a quick in-animation).
  void _seekIntoTextItem() {
    final t = _editor.textItem(_textItemSel.value);
    if (t == null) return;
    if (_positionMs < t.startMs || _positionMs >= t.endMs) {
      _seekTo(min(t.startMs + 600, t.endMs - 1));
    }
  }

  void _selectTextItem(String id) {
    if (_editor.textItem(id) == null) return;
    // Clear first so picking the one already open still shows it.
    _textItemSel.value = null;
    _textItemSel.value = id;
    if (_tool != Tool.textItem) {
      _openTool(Tool.textItem);
    } else {
      _seekIntoTextItem();
    }
  }

  void _onTextItemMove(double dx, double dy) {
    final t = _openTextItem;
    if (t == null) return;
    final local = (_positionMs - t.startMs).clamp(0, t.durationMs).toInt();
    final shown = t.at(local);
    _editor.updateTitle(
      t.id,
      t.title.movedTo(
        (shown.x + dx / .9).clamp(-1.0, 1.0).toDouble(),
        (shown.y + dy / .9).clamp(-1.0, 1.0).toDouble(),
        local,
        _autoKey.value,
      ),
    );
  }

  void _onTitleEdge(String id, bool leading, DragPhase phase, double deltaMs) {
    final p = _editor.project;
    final clip = p.clips.where((c) => c.id == id).firstOrNull;
    if (phase == DragPhase.start) {
      if (clip?.title == null) return;
      _edgeBase = clip;
      _gestureBegin();
      return;
    }
    final base = _edgeBase;
    final title = base?.title;
    if (base == null || title == null) return;
    final delta =
        (deltaMs *
                base.speedAtSourceMs(
                  leading ? title.sourceInMs : title.sourceOutMs,
                ))
            .round();
    final next = leading
        ? title.copyWith(
            sourceInMs: (title.sourceInMs + delta).clamp(
              base.sourceInMs,
              title.sourceOutMs - 300,
            ),
          )
        : title.copyWith(
            sourceOutMs: (title.sourceOutMs + delta).clamp(
              title.sourceInMs + 300,
              base.sourceOutMs,
            ),
          );
    _editor.updateTitle(id, next);
    if (phase == DragPhase.end) {
      _gestureEnd();
      _edgeBase = null;
      _flushReload();
    }
  }

  VideoOverlay? _overlayBase;
  void _onOverlayDrag(String id, String kind, DragPhase phase, double deltaMs) {
    final project = _editor.project;
    if (phase == DragPhase.start) {
      final layer = project.overlayById(id);
      if (layer == null) return;
      _overlayBase = layer;
      _gestureBegin();
      return;
    }
    final base = _overlayBase;
    if (base == null || base.id != id) return;
    final asset = project.assetOfOverlay(base);
    final room = OverlayRoom.of(base, project.overlays);
    final d = deltaMs.round();
    final next = switch (kind) {
      'move' => () {
        final latest = room.latestEndMs;
        final start = (base.startMs + d)
            .clamp(
              room.earliestStartMs,
              latest == null
                  ? 1 << 40
                  : max(room.earliestStartMs, latest - base.durationMs),
            )
            .toInt();
        return base.copyWith(startMs: start);
      }(),
      'left' => () {
        // Pulling the start left can reveal earlier footage, but not run into the clip before.
        final shift = d
            .clamp(
              max(-base.sourceInMs, room.earliestStartMs - base.startMs),
              base.durationMs - 100,
            )
            .toInt();
        return base.copyWith(
          startMs: max(0, base.startMs + shift),
          sourceInMs: base.sourceInMs + shift,
        );
      }(),
      _ => () {
        final latest = room.latestEndMs;
        final limit = latest == null
            ? asset.durationMs
            : min(asset.durationMs, base.sourceInMs + latest - base.startMs);
        return base.copyWith(
          sourceOutMs: (base.sourceOutMs + d)
              .clamp(base.sourceInMs + 100, max(base.sourceInMs + 100, limit))
              .toInt(),
        );
      }(),
    };
    _editor.updateOverlay(next);
    if (phase == DragPhase.end) {
      _gestureEnd();
      _overlayBase = null;
      _flushReload();
    }
  }

  void _moveOverlayTo(String id, int startMs, int track) {
    if (!_editor.moveOverlay(id, startMs: startMs, track: track)) {
      showMessage(
        context,
        'There is no room for it on that track. Try another track or a free spot.',
      );
    } else {
      _selectOverlay(id);
    }
  }

  void _moveVideoToOverlay(String id, int startMs, int track) {
    final error = _editor.liftClipToOverlay(id, startMs, track);
    if (error != null) {
      showMessage(context, error);
      return;
    }
    final layerId = _editor.liftedOverlayId;
    if (layerId != null && _editor.project.overlayById(layerId) != null) {
      _selectOverlay(layerId);
    }
  }

  void _moveOverlayToVideo(String id, int startMs) {
    final error = _editor.dropOverlayToMain(id, startMs);
    if (error != null) {
      showMessage(context, error);
      return;
    }
    _selectClip(_editor.selectedId!);
  }

  void _moveSoundTo(
    bool voice,
    String id,
    int startMs,
    bool toVoice,
    int track,
  ) {
    if (!_editor.moveSoundTo(
      voice,
      id,
      startMs: startMs,
      track: track,
      toVoice: toVoice,
    )) {
      showMessage(
        context,
        'There is no room for it on that track. Try another track or a free spot.',
      );
      return;
    }
    _select(TimelineSelection.sound, id: id, voice: toVoice);
  }

  // ---- canvas gestures
  void _onPoseChange(double dx, double dy, double zoomFactor) {
    final clip = _editor.selected;
    if (clip == null) return;
    double cl(double v) => v.clamp(-1.0, 1.0).toDouble();
    double cz(double v) => v.clamp(.5, 3.0).toDouble();
    final keyed = const ['x', 'y', 'scale'].any(clip.anim.animated);
    if (_tool == Tool.keyframes || (_tool == Tool.transform && keyed)) {
      // Once a clip's position or size is keyed, dragging it adds keys instead of moving its rest.
      _poseToKeyframes(clip, dx, dy, zoomFactor);
    } else if (_tool == Tool.motion) {
      final motion = clip.transform.motion;
      if (motion == null) return;
      final end = _motionEnd.value;
      final pose = end ? motion.end : motion.start;
      final next = pose.copyWith(
        x: cl(pose.x + dx),
        y: cl(pose.y + dy),
        zoom: cz(pose.zoom * zoomFactor),
      );
      _editor.updateMotion(
        clip.id,
        end ? motion.copyWith(end: next) : motion.copyWith(start: next),
      );
    } else {
      final t = clip.transform;
      _editor.updateTransform(
        clip.id,
        t.copyWith(
          x: cl(t.x + dx),
          y: cl(t.y + dy),
          zoom: cz(t.zoom * zoomFactor),
        ),
      );
    }
  }

  /// What the ◆ button keys at playhead [ms]: the sticker being edited, the selected overlay layer,
  /// the selected text, or the selected clip. Null when nothing keyable is under the playhead.
  _QuickKey? _quickKeyFor(int ms) {
    final p = _editor.project;
    Map<String, double> now(ClipAnim k, int t, Map<String, double> rest) => {
      for (final e in rest.entries)
        e.key: k.valueAt(e.key, t.toDouble(), e.value),
    };
    if (_tool == Tool.textItem) {
      final t = _openTextItem;
      if (t == null || ms < t.startMs || ms > t.endMs) return null;
      final local = ms - t.startMs;
      final title = t.title;
      return _QuickKey(
        'text',
        title.keys,
        local,
        now(title.keys, local, {
          'x': title.x,
          'y': title.y,
          'scale': 1,
          'rotation': 0,
          'opacity': 1,
        }),
        (k) => _editor.updateTitle(t.id, title.copyWith(keys: k)),
      );
    }
    if (_tool == Tool.stickers) {
      final s = p.stickers.where((s) => s.id == _stickerSel.value).firstOrNull;
      if (s == null || ms < s.startMs || ms > s.endMs) return null;
      final local = ms - s.startMs;
      return _QuickKey(
        'sticker',
        s.keys,
        local,
        now(s.keys, local, {
          'x': s.x,
          'y': s.y,
          'scale': 1,
          'rotation': s.rotation.toDouble(),
          'opacity': 1,
        }),
        (k) => _editor.updateSticker(s.copyWith(keys: k)),
      );
    }
    if (_sel == TimelineSelection.overlay) {
      final o = p.overlayById(_selOverlayId ?? '');
      if (o == null ||
          ms < o.startMs ||
          ms >= o.startMs + o.visibleMs(p.durationMs)) {
        return null;
      }
      final asset = p.assetOfOverlay(o);
      final pa = p.frame.width / p.frame.height;
      final sa = asset.width / max(1, asset.height);
      final src = o.sourceInMs + ms - o.startMs;
      return _QuickKey(
        'layer',
        o.keys,
        src,
        now(o.keys, src, {
          'x': o.centerX(),
          'y': o.centerY(pa, sa),
          'scale': 1,
          'rotation': 0,
          'opacity': o.opacity,
        }),
        (k) => _editor.updateOverlay(o.copyWith(keys: k)),
      );
    }
    final clip = _editor.selected;
    if (clip == null) return null;
    final (a, b) = _visibleSpan(clip.id);
    if (ms < a || ms > b) return null;
    final src = _sourceMsAtPlayhead(clip);
    final title = clip.title;
    if ((_tool == Tool.text || _sel == TimelineSelection.text) &&
        title != null) {
      if (src < title.sourceInMs || src > title.sourceOutMs) return null;
      return _QuickKey(
        'text',
        title.keys,
        src,
        now(title.keys, src, {
          'x': title.x,
          'y': title.y,
          'scale': 1,
          'rotation': 0,
          'opacity': 1,
        }),
        (k) => _editor.updateTitle(clip.id, title.copyWith(keys: k)),
      );
    }
    if (_sel != TimelineSelection.clip && _tool == null) return null;
    final t = clip.transform;
    final pose = t.motion?.at(src);
    return _QuickKey(
      'clip',
      clip.anim,
      src,
      now(clip.anim, src, {
        'x': pose?.x ?? t.x,
        'y': pose?.y ?? t.y,
        'scale': pose?.zoom ?? t.zoom,
        'rotation': 0,
        'opacity': 1,
      }),
      (k) => _editor.updateAnim(clip.id, k),
    );
  }

  /// ◆ under the preview: pins the selected item's position, size, turn and opacity at the playhead
  /// (or removes those keys when it is already on one). After that, dragging the item at another
  /// moment adds a key there, so animating is: ◆, move the playhead, drag.
  Widget _quickKeyButton(bool ready) => ValueListenableBuilder<int>(
    valueListenable: _positionNotifier,
    builder: (_, ms, _) {
      final q = _quickKeyFor(ms);
      final on =
          q != null && q.now.keys.any((p) => q.keys.indexAt(p, q.ms) != null);
      return PikoIconButton(
        key: const ValueKey('quick-key'),
        label: q == null
            ? 'Keyframe: select a clip, text, sticker or layer first'
            : on
            ? 'Remove the keyframe here'
            : 'Add a keyframe here',
        selected: on,
        icon: on ? Icons.diamond_rounded : Icons.diamond_outlined,
        onPressed: ready && q != null && !_playing
            ? () => _quickKey(q, on)
            : null,
      );
    },
  );

  void _quickKey(_QuickKey q, bool on) {
    if (on) {
      var k = q.keys;
      for (final prop in q.now.keys) {
        final i = k.indexAt(prop, q.ms);
        if (i != null) k = k.withTrack(prop, [...k.keys(prop)]..removeAt(i));
      }
      q.write(k);
      return;
    }
    final first = !q.now.keys.any(q.keys.animated);
    // A clip can only be dragged on the preview inside Keyframes, so the key is written there.
    if (q.what == 'clip' && _tool == null) _openTool(Tool.keyframes);
    q.write(keyAllAt(q.keys, q.ms, q.now));
    _flushReload();
    if (first) {
      showMessage(
        context,
        'Keyframe added. Move the playhead, then drag or pinch the ${q.what} on the preview: Piko adds a keyframe there and animates between them.',
      );
    }
  }

  /// Moves the playhead to source time [src] of [clip] (speed aware).
  void _seekClipSource(TimelineClip clip, int src) {
    final project = _editor.project;
    final i = project.clips.indexWhere((c) => c.id == clip.id);
    if (i < 0) return;
    final local = (clip.timelineUsFor((src - clip.sourceInMs) * 1000) / 1000)
        .round();
    _seekTo(project.timeline.startsMs[i] + local);
  }

  /// Playhead in the clip's source time (speed aware), clamped to the trimmed footage.
  /// Whether the playhead is inside [clip] on the main track.
  bool _playheadIn(TimelineClip clip) {
    final p = _editor.project;
    final i = p.clips.indexWhere((c) => c.id == clip.id);
    if (i < 0) return false;
    final start = p.timeline.startsMs[i];
    return _positionMs >= start && _positionMs < start + clip.durationMs;
  }

  int _sourceMsAtPlayhead(TimelineClip clip) {
    final p = _editor.project;
    final i = p.clips.indexWhere((c) => c.id == clip.id);
    if (i < 0) return clip.sourceInMs;
    final local = (_positionMs - p.timeline.startsMs[i]).clamp(
      0,
      clip.durationMs,
    );
    return (clip.sourceInMs + clip.sourceOffsetMsAt(local * 1000)).clamp(
      clip.sourceInMs,
      clip.sourceOutMs,
    );
  }

  /// Canvas drag/pinch while keyframing: animated properties (or all, with auto-key) get a key at the playhead.
  void _poseToKeyframes(
    TimelineClip clip,
    double dx,
    double dy,
    double zoomFactor,
  ) {
    final ms = _sourceMsAtPlayhead(clip);
    final t = clip.transform;
    final pose = t.motion?.at(ms);
    final x0 = clip.anim.valueAt('x', ms.toDouble(), pose?.x ?? t.x);
    final y0 = clip.anim.valueAt('y', ms.toDouble(), pose?.y ?? t.y);
    final z0 = clip.anim.valueAt('scale', ms.toDouble(), pose?.zoom ?? t.zoom);
    var anim = clip.anim;
    var transform = t;
    var moved = false;
    void apply(
      String prop,
      double v,
      double lo,
      double hi,
      void Function(double) fallback,
    ) {
      final nv = v.clamp(lo, hi).toDouble();
      if (anim.animated(prop) || _autoKey.value) {
        anim = anim.withKey(prop, ms, nv);
      } else {
        fallback(nv);
        moved = true;
      }
    }

    if (dx != 0) {
      apply('x', x0 + dx, -1, 1, (v) => transform = transform.copyWith(x: v));
    }
    if (dy != 0) {
      apply('y', y0 + dy, -1, 1, (v) => transform = transform.copyWith(y: v));
    }
    if (zoomFactor != 1) {
      apply(
        'scale',
        z0 * zoomFactor,
        .1,
        4,
        (v) =>
            transform = transform.copyWith(zoom: v.clamp(.5, 3.0).toDouble()),
      );
    }
    if (anim != clip.anim) _editor.updateAnim(clip.id, anim);
    if (moved) _editor.updateTransform(clip.id, transform);
  }

  void _onTitleMove(double dx, double dy) {
    final clip = _editor.selected;
    final title = clip?.title;
    if (clip == null || title == null) return;
    final src = _sourceMsAtPlayhead(clip);
    final shown = title.at(src);
    _editor.updateTitle(
      clip.id,
      title.movedTo(
        (shown.x + dx / .9).clamp(-1.0, 1.0).toDouble(),
        (shown.y + dy / .9).clamp(-1.0, 1.0).toDouble(),
        src,
        _autoKey.value,
      ),
    );
  }

  void _onCropEdge(CropEdge edge, double delta) {
    final clip = _editor.selected;
    if (clip == null) return;
    final t = clip.transform;
    double v(double cur) => (cur + delta).clamp(0.0, .45).toDouble();
    _editor.updateTransform(clip.id, switch (edge) {
      CropEdge.left => t.copyWith(left: v(t.left)),
      CropEdge.right => t.copyWith(right: v(t.right)),
      CropEdge.top => t.copyWith(top: v(t.top)),
      CropEdge.bottom => t.copyWith(bottom: v(t.bottom)),
    });
  }

  // ---- dock actions
  void _splitAtPlayhead() {
    if (!_editor.split(_positionMs)) {
      showMessage(
        context,
        'Place the playhead inside the selected clip, at least 0.1 s from either edge.',
      );
    }
  }

  /// Main dock Text: a new text item at the playhead, on the timeline's text row, over any clips.
  /// It is added inside the panel's edit, so Cancel takes it away again.
  void _addText() {
    if (_editor.project.durationMs < TextItem.minDurationMs) {
      showMessage(context, 'Add a clip first.');
      return;
    }
    if (_editor.project.texts.length >= TextItem.maxItems) {
      showMessage(
        context,
        'That is the most text a project can hold (${TextItem.maxItems}).',
      );
      return;
    }
    _textItemSel.value = null;
    _openTool(Tool.textItem);
    final item = _editor.addTextItem(_positionMs);
    if (item == null) {
      _endTool(commit: false);
      showMessage(context, 'Add a clip first.');
      return;
    }
    _textItemSel.value = item.id;
    _seekIntoTextItem();
  }

  /// Clip dock Text: a title that belongs to the selected clip and moves, trims and splits with it.
  void _addClipText() {
    final p = _editor.project;
    final clip = _clipAtPlayhead() ?? _editor.selected;
    if (clip == null) {
      showMessage(context, 'Add a clip first.');
      return;
    }
    _select(TimelineSelection.text, id: clip.id);
    if (clip.title == null) {
      final start = p.startOf(clip.id);
      final into =
          clip.sourceInMs +
          clip.sourceOffsetMsAt(max(0, _positionMs - start) * 1000);
      final a = into.clamp(clip.sourceInMs, clip.sourceOutMs - 300);
      final b = min(clip.sourceOutMs, a + 3000);
      _editor.updateTitle(
        clip.id,
        ClipTitle(text: 'Your text', sourceInMs: a, sourceOutMs: b),
      );
    }
    _openTool(Tool.text);
  }

  void _deleteSelection() {
    switch (_sel) {
      case TimelineSelection.clip:
        _editor.removeSelected();
        _deselect();
      case TimelineSelection.text:
        final c = _editor.selected;
        if (c != null) _editor.updateTitle(c.id, null);
        _deselect();
      case TimelineSelection.overlay:
        _editor.removeOverlay(_selOverlayId);
        _deselect();
      case TimelineSelection.sound:
        if (_selSoundId != null) _editor.removeSound(_selVoice, _selSoundId!);
        _deselect();
      default:
    }
  }

  void _duplicateSelection() {
    switch (_sel) {
      case TimelineSelection.clip:
        _editor.duplicateSelected();
      case TimelineSelection.sound:
        if (_selSoundId != null) {
          _editor.duplicateSound(_selVoice, _selSoundId!);
        }
      case TimelineSelection.overlay:
        final id = _selOverlayId;
        if (id == null) break;
        final copy = _editor.duplicateOverlay(id);
        if (copy == null) {
          showMessage(
            context,
            'There is no free track for a copy. Delete a layer first.',
          );
        } else {
          _selectOverlay(copy.id);
        }
      default:
    }
  }

  Future<void> _splitSelectedOverlay() async {
    final id = _selOverlayId;
    if (id == null) return;
    await _run(_media.pause);
    if (!mounted) return;
    final right = _editor.splitOverlay(id, _positionMs);
    if (right == null) {
      showMessage(
        context,
        'Place the playhead inside this layer, at least 0.1 s from either edge.',
      );
    } else {
      _selectOverlay(right.id);
    }
  }

  /// One "cut here" for whatever is under the playhead: the selected layer or
  /// audio clip if one is selected, otherwise the video clip, otherwise audio.
  Future<void> _cutAtPlayhead() async {
    if (!_editor.project.clips.isNotEmpty &&
        _editor.project.audioClips.isEmpty &&
        _editor.project.voiceClips.isEmpty) {
      return;
    }
    if (_sel == TimelineSelection.overlay && _selOverlayId != null) {
      return _splitSelectedOverlay();
    }
    if (_sel == TimelineSelection.sound && _selSoundId != null) {
      return _splitSelectedSound();
    }
    await _run(_media.pause);
    if (!mounted) return;
    final clip = _clipAtPlayhead();
    if (clip != null) {
      _editor.select(clip.id);
      if (_editor.split(_positionMs)) {
        _select(TimelineSelection.clip, id: _editor.selectedId);
      } else {
        showMessage(
          context,
          'Move the playhead at least 0.1 s away from the clip edge to cut.',
        );
      }
      return;
    }
    for (final voice in [false, true]) {
      for (final c in _editor.project.sounds(voice)) {
        final end = c.startMs + c.audibleDurationMs(_editor.project.durationMs);
        if (_positionMs >= c.startMs && _positionMs < end) {
          _select(TimelineSelection.sound, id: c.id, voice: voice);
          return _splitSelectedSound();
        }
      }
    }
    showMessage(context, 'Nothing under the playhead to cut.');
  }

  Future<void> _splitSelectedSound() async {
    if (_selSoundId == null) return;
    await _run(_media.pause);
    if (!mounted) return;
    final wasLinked = _selectedSound?.link != null;
    if (!_editor.splitSound(_selVoice, _selSoundId!, _positionMs)) {
      showMessage(
        context,
        'Place the playhead inside this audio clip, at least 0.1 s from either edge.',
      );
    } else if (wasLinked) {
      showMessage(
        context,
        'Split. The two halves no longer follow the video clip; to cut clip and sound together, split the clip.',
      );
    }
  }

  AudioClip? get _selectedSound => _editor.project
      .sounds(_selVoice)
      .where((c) => c.id == _selSoundId)
      .firstOrNull;

  void _renameProject(String name) {
    final clean = name.trim();
    setState(() => _renaming = false);
    if (clean.isNotEmpty && clean != _editor.project.name) {
      _editor.rename(clean);
    }
  }

  @override
  Widget build(BuildContext context) {
    final project = _editor.project;
    final selected = _editor.selected;
    final busy = _importing || _exporting || _freezing;
    final ready =
        _media.supported && _nativeReady && project.clips.isNotEmpty && !busy;
    final soundAssets = {
      for (final clip in [...project.audioClips, ...project.voiceClips])
        clip.assetId: project.soundAsset(clip),
    };
    _waveforms.synchronize(
      soundAssets.values,
      enabled:
          ready && _foreground && !_playing && !_previewLoading && !_seeking,
    );
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final size = MediaQuery.sizeOf(context);
    final tool = _tool;
    final availableHeight =
        size.height -
        MediaQuery.paddingOf(context).vertical -
        MediaQuery.viewInsetsOf(context).bottom;
    final timelineHeight = _lifting
        // Room for the extra "new track" rows while a clip is carried.
        ? min(ProjectTimeline.heightFor(project) + 150, availableHeight * .5)
        : tool != null
        ? (availableHeight * .14).clamp(76.0, 112.0)
        : min(
            max(ProjectTimeline.heightFor(project) + 8, 112.0),
            availableHeight * .30,
          );
    final canLeave =
        !busy &&
        !_editor.saving &&
        _editor.saveError == null &&
        tool == null &&
        _sel == TimelineSelection.none &&
        !_fullscreen;
    return PopScope(
      canPop: canLeave,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        backgroundColor: pikoBackground,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!_fullscreen) _header(busy, ready),
                  if (_editor.saveError != null && !_fullscreen)
                    Container(
                      color: pikoElevated,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Your latest changes could not be saved.',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.amber,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: _editor.retrySave,
                            child: const Text('Retry save'),
                          ),
                        ],
                      ),
                    ),
                  if (_missing.isNotEmpty && !_fullscreen)
                    Container(
                      color: pikoElevated,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _missing.length == 1
                                  ? '1 media file is missing. Clips that use it will not play.'
                                  : '${_missing.length} media files are missing. Clips that use them will not play.',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.amber,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: busy ? null : _relink,
                            child: const Text('Relink'),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: StudioWorkspace(
                      preview: _previewRegion(project, ready, busy),
                      playback: _playbackRow(project, ready),
                      timelineControls: !keyboard && !_fullscreen
                          ? _timelineControls(project, ready)
                          : null,
                      hideTimeline: keyboard || _fullscreen,
                      timeline: SizedBox(
                        height: timelineHeight,
                        child: ColoredBox(
                          color: pikoPanel,
                          child: ProjectTimeline(
                            project: project,
                            viewport: _timelineViewport,
                            snapping: _snapping,
                            positionMs: _positionMs,
                            position: _positionNotifier,
                            selection: _picked == null
                                ? _sel
                                : TimelineSelection.none,
                            picked: _picked?.toSet(),
                            onToggleLock: _toggleLock,
                            onLockedTap: (label) => showMessage(
                              context,
                              '$label is locked. Tap $label at the left to unlock it.',
                            ),
                            selectedId: _sel == TimelineSelection.sound
                                ? _selSoundId
                                : _sel == TimelineSelection.overlay
                                ? _selOverlayId
                                : _editor.selectedId,
                            selectedVoice: _selVoice,
                            selectedTransitionFrom: _selTransitionFrom,
                            enabled: ready,
                            follow: _playing,
                            onToggleMarker: ready
                                ? () => _editor.toggleMarker(_positionMs)
                                : null,
                            onMarkers: ready ? _markers : null,
                            onSelectClip: _selectClip,
                            onSelectText: (id) {
                              _select(TimelineSelection.text, id: id);
                            },
                            onSelectOverlay: _selectOverlay,
                            selectedStickerId: _tool == Tool.stickers
                                ? _stickerSel.value
                                : null,
                            onSelectSticker: (id) {
                              final s = _editor.project.stickers
                                  .where((s) => s.id == id)
                                  .firstOrNull;
                              if (s == null) return;
                              if (_tool != Tool.stickers) {
                                _openTool(Tool.stickers);
                              }
                              // Clear first so picking the already-selected sticker still opens its controls.
                              _stickerSel.value = null;
                              _stickerSel.value = id;
                              _seekTo(min(s.startMs + 600, s.endMs - 1));
                            },
                            onStickerDrag: _onStickerDrag,
                            selectedTextItemId: _tool == Tool.textItem
                                ? _textItemSel.value
                                : null,
                            onSelectTextItem: _selectTextItem,
                            onTextItemDrag: _onTextItemDrag,
                            onSelectSound: (voice, id) => _select(
                              TimelineSelection.sound,
                              id: id,
                              voice: voice,
                            ),
                            onSelectTransition: _selectTransition,
                            onDeselect: _deselect,
                            onScrub: _onScrub,
                            onReorder: _editor.moveClipTo,
                            onMoveVideo: (id, startMs) {
                              _editor.placeClip(id, startMs);
                              _selectClip(id);
                            },
                            onMoveAudio: _editor.moveSound,
                            onClipEdge: _onClipEdge,
                            onTitleEdge: _onTitleEdge,
                            onOverlayDrag: _onOverlayDrag,
                            onMoveOverlay: _moveOverlayTo,
                            onLiftChanged: (v) {
                              if (mounted && _lifting != v) {
                                setState(() => _lifting = v);
                              }
                            },
                            onMoveVideoToOverlay: _moveVideoToOverlay,
                            onMoveOverlayToVideo: _moveOverlayToVideo,
                            onMoveSoundTo: _moveSoundTo,
                            onAddMedia: _import,
                            onTrimAudio: (voice, clip) =>
                                _editor.updateSound(voice, clip),
                            onBeginAudioMove: () => _run(_media.pause),
                            waveforms: _waveforms.entries,
                          ),
                        ),
                      ),
                      inspector: !_fullscreen && tool != null
                          ? _toolPanel(
                              tool,
                              project,
                              selected,
                              ready,
                              Size(size.width, availableHeight),
                            )
                          : null,
                      dock: !_fullscreen && !keyboard && !_lifting
                          ? (_picked != null
                                ? _pickDock(project, ready)
                                : _dock(project, selected, ready, busy))
                          : null,
                    ),
                  ),
                  if (busy)
                    Container(
                      color: pikoElevated,
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          LinearProgressIndicator(
                            value: _exporting ? _progress : null,
                            color: pikoLime,
                            backgroundColor: pikoSurface,
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _freezing
                                      ? (_extracting
                                            ? 'Extracting the sound…'
                                            : _reversing
                                            ? 'Reversing the clip…'
                                            : 'Preparing freeze frame…')
                                      : _importing
                                      ? 'Adding your media…'
                                      : _grouping
                                      ? 'Grouping clips${_progress == null ? '…' : ' ${(_progress! * 100).round()}%'} · keep Piko open'
                                      : _stemStatus != null
                                      ? '$_stemStatus${_progress == null ? '…' : ' · ${(_progress! * 100).round()}%'} · keep Piko open'
                                      : _progress == null
                                      ? (_exportOptions.audioOnly
                                            ? 'Preparing your audio…'
                                            : 'Preparing your video…')
                                      : 'Exporting ${(_progress! * 100).round()}% · keep Piko open',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                              if (_exporting)
                                TextButton(
                                  onPressed: _cancelExportRequested
                                      ? null
                                      : _cancelExport,
                                  child: const Text('Cancel'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------- Region A ----

  Widget _header(bool busy, bool ready) {
    final project = _editor.project;
    final status = _editor.saveError != null
        ? 'Could not save'
        : _editor.saving
        ? 'Saving…'
        : 'Saved';
    return SizedBox(
      height: 56,
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 8, right: 4),
            child: IconButton(
              tooltip: 'Back to projects',
              onPressed: busy ? null : _back,
              style: IconButton.styleFrom(
                backgroundColor: pikoSurface,
                shape: const CircleBorder(),
                minimumSize: const Size(40, 40),
              ),
              icon: const Icon(Icons.arrow_back_rounded, size: 20),
            ),
          ),
          Expanded(
            child: _renaming
                ? TextField(
                    controller: _nameController,
                    autofocus: true,
                    maxLength: 60,
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      isDense: true,
                      counterText: '',
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                    ),
                    onSubmitted: _renameProject,
                    onTapOutside: (_) => _renameProject(_nameController.text),
                  )
                : InkWell(
                    onTap: busy
                        ? null
                        : () {
                            _nameController.text = project.name;
                            setState(() => _renaming = true);
                          },
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 4,
                        horizontal: 4,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            project.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Row(
                            children: [
                              Icon(
                                _editor.saveError != null
                                    ? Icons.error_outline_rounded
                                    : _editor.saving
                                    ? Icons.sync_rounded
                                    : Icons.check_rounded,
                                size: 11,
                                color: _editor.saveError != null
                                    ? Colors.amber
                                    : pikoFaint,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                status,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: _editor.saveError != null
                                      ? Colors.amber
                                      : pikoFaint,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
          if (MediaQuery.sizeOf(context).width >= 350)
            GestureDetector(
              onTap: ready && _tool == null ? _export : null,
              behavior: HitTestBehavior.opaque,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 4),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: pikoBorder),
                ),
                child: Text(
                  '${_exportOptions.resolution}P',
                  style: pikoCaption.copyWith(
                    color: pikoText,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 12, left: 8),
            child: FilledButton(
              onPressed: ready && _previewError == null && _tool == null
                  ? _export
                  : null,
              style: FilledButton.styleFrom(
                minimumSize: const Size(84, 38),
                padding: const EdgeInsets.symmetric(horizontal: 18),
                shape: const StadiumBorder(),
              ),
              child: const Text('Export'),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------- Region B ----

  Widget _previewRegion(PikoProject project, bool ready, bool busy) {
    final selected = _editor.selected;
    final tool = _tool;
    CanvasMode mode = CanvasMode.none;
    if (selected != null) {
      if (tool == Tool.motion ||
          tool == Tool.transform ||
          tool == Tool.keyframes) {
        mode = CanvasMode.pose;
      } else if (tool == Tool.crop) {
        mode = CanvasMode.crop;
      } else if ((tool == Tool.text || _sel == TimelineSelection.text) &&
          selected.title != null) {
        mode = CanvasMode.title;
      }
    }
    final textItem = _openTextItem;
    final textItemShown =
        textItem != null &&
        _positionMs >= textItem.startMs &&
        _positionMs < textItem.endMs;
    if (tool == Tool.textItem) {
      mode = textItemShown ? CanvasMode.title : CanvasMode.none;
    }
    // The title the size slider works on: the open text item, or the selected clip's title.
    final (String, ClipTitle)? sized = tool == Tool.textItem
        ? (textItemShown ? (textItem.id, textItem.title) : null)
        : tool == Tool.text && selected?.title != null
        ? (selected!.id, selected.title!)
        : null;
    final hint = switch (tool) {
      Tool.motion =>
        _motionEnd.value ? 'Framing the END view' : 'Framing the START view',
      Tool.transform => 'Drag to move · pinch to scale',
      Tool.keyframes => 'Drag or pinch to set a keyframe at the playhead',
      Tool.text => 'Drag the text to place it',
      Tool.textItem => 'Drag the text to place it',
      Tool.stickers => null,
      _ => null,
    };
    final positioned = project.overlayById(_selOverlayId ?? '');
    final stickerOnStage = project.stickers
        .where((s) => s.id == _stickerSel.value)
        .firstOrNull;
    final layerOnStage =
        ready &&
        !_playing &&
        !_previewLoading &&
        positioned != null &&
        _positionMs >= positioned.startMs &&
        _positionMs <
            positioned.startMs + positioned.visibleMs(project.durationMs);
    // Pen masks are drawn point by point on the preview while their Mask panel is open.
    final penLayer =
        _track == null &&
        layerOnStage &&
        tool == Tool.overlay &&
        _overlayShownTab == OverlayPanel.maskTab &&
        positioned.mask?.shape == MaskShape.pen;
    final penClip =
        _track == null &&
            tool == Tool.mask &&
            ready &&
            !_playing &&
            selected?.mask?.shape == MaskShape.pen &&
            _playheadIn(selected!)
        ? selected
        : null;
    final overlayGuide =
        _track == null && _positionOverlay && layerOnStage && !penLayer;
    return ColoredBox(
      color: pikoCanvas,
      child: Padding(
        padding: EdgeInsets.symmetric(
          vertical: 2,
          horizontal: _fullscreen ? 0 : 10,
        ),
        child: Center(
          child: AspectRatio(
            aspectRatio: project.frame.width / project.frame.height,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(_fullscreen ? 0 : 20),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (_media.supported)
                    AndroidView(
                      viewType: 'piko/preview',
                      onPlatformViewCreated: (_) async {
                        final device = await _media.deviceProfile();
                        if (!mounted) return;
                        _device = device;
                        _deviceKnown = true;
                        // Thumbnails and frames share one cache; keep it small on a modest phone.
                        if (device.modest) {
                          PaintingBinding.instance.imageCache.maximumSizeBytes =
                              48 << 20;
                        }
                        _nativeReady = true;
                        _loaded = null;
                        _onEdit();
                      },
                    ),
                  if (_safeZones)
                    IgnorePointer(
                      child: CustomPaint(
                        painter: SafeZonePainter(
                          InstagramPreset.forFrame(project.frame).insets,
                        ),
                      ),
                    ),
                  if (mode == CanvasMode.none && !overlayGuide && ready)
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTap: _togglePlayback,
                        onDoubleTap: _doubleTapCut && _historyIdle
                            ? _cutAtPlayhead
                            : null,
                      ),
                    ),
                  if (!_media.supported || project.clips.isEmpty)
                    ColoredBox(
                      color: pikoPanel,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.video_library_outlined,
                              size: 34,
                              color: pikoFaint,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              _media.supported
                                  ? 'Add your first clip'
                                  : 'Native editing is Android-first.',
                              style: const TextStyle(
                                color: pikoMuted,
                                fontSize: 13,
                              ),
                            ),
                            if (_media.supported)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: FilledButton(
                                  onPressed: busy ? null : _import,
                                  child: const Text('Add video'),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  if (overlayGuide)
                    ValueListenableBuilder<int>(
                      valueListenable: _positionNotifier,
                      builder: (_, ms, _) {
                        final pa = project.frame.width / project.frame.height;
                        final asset = project.assetOfOverlay(positioned);
                        final sa = asset.width / max(1, asset.height);
                        final src =
                            positioned.sourceInMs + ms - positioned.startMs;
                        final shown = positioned.at(src, pa, sa);
                        return OverlayGuide(
                          project: project,
                          layer: shown,
                          onBegin: _gestureBegin,
                          onApply: (v) {
                            _editor.updateOverlay(
                              positioned.placed(
                                shown,
                                v,
                                src,
                                _autoKey.value,
                                pa,
                                sa,
                              ),
                            );
                            _gestureEnd();
                          },
                        );
                      },
                    ),
                  if (_track == null &&
                      tool == Tool.stickers &&
                      stickerOnStage != null)
                    ValueListenableBuilder<int>(
                      valueListenable: _positionNotifier,
                      builder: (_, ms, _) {
                        final local = (ms - stickerOnStage.startMs)
                            .clamp(0, stickerOnStage.durationMs)
                            .toInt();
                        final shown = stickerOnStage.at(local);
                        return StickerGuide(
                          key: ValueKey('guide-${stickerOnStage.id}'),
                          sticker: shown,
                          frameHeight: project.frame.height,
                          onBegin: _gestureBegin,
                          onApply: (v) {
                            _editor.updateSticker(
                              stickerOnStage.placed(
                                shown,
                                v,
                                local,
                                _autoKey.value,
                              ),
                            );
                            _gestureEnd();
                            _flushReload();
                          },
                        );
                      },
                    ),
                  if (penClip != null)
                    ValueListenableBuilder<int>(
                      valueListenable: _positionNotifier,
                      builder: (_, ms, _) {
                        final m = penClip.mask!;
                        return PenMaskGuide(
                          key: ValueKey('pen-${penClip.id}'),
                          mask: maskAt(
                            m,
                            penClip.anim,
                            _sourceMsAtPlayhead(penClip).toDouble(),
                          ),
                          onBegin: _gestureBegin,
                          onApply: (points) {
                            _editor.updateMask(
                              penClip.id,
                              m.copyWith(points: points),
                            );
                            _gestureEnd();
                            _flushReload();
                          },
                        );
                      },
                    ),
                  if (penLayer)
                    ValueListenableBuilder<int>(
                      valueListenable: _positionNotifier,
                      builder: (_, ms, _) => LayoutBuilder(
                        builder: (_, box) {
                          final layer = positioned;
                          final m = layer.mask!;
                          final pa = project.frame.width / project.frame.height;
                          final asset = project.assetOfOverlay(layer);
                          final sa = asset.width / max(1, asset.height);
                          final t = (layer.sourceInMs + ms - layer.startMs)
                              .toDouble();
                          final w =
                              layer.width * layer.keys.valueAt('scale', t, 1);
                          final cx = layer.keys.valueAt(
                            'x',
                            t,
                            layer.centerX(),
                          );
                          final cy = layer.keys.valueAt(
                            'y',
                            t,
                            layer.centerY(pa, sa),
                          );
                          return PenMaskGuide(
                            key: ValueKey('pen-${layer.id}'),
                            mask: maskAt(m, layer.keys, t),
                            frame: Rect.fromCenter(
                              center: Offset(
                                (cx + 1) / 2 * box.maxWidth,
                                (cy + 1) / 2 * box.maxHeight,
                              ),
                              width: w * box.maxWidth,
                              height: w * pa / sa * box.maxHeight,
                            ),
                            turn: layer.keys.valueAt('rotation', t, 0),
                            onBegin: _gestureBegin,
                            onApply: (points) {
                              _editor.updateOverlay(
                                layer.copyWith(
                                  mask: m.copyWith(points: points),
                                ),
                              );
                              _gestureEnd();
                              _flushReload();
                            },
                          );
                        },
                      ),
                    ),
                  if (mode != CanvasMode.none)
                    CanvasLayer(
                      mode: mode,
                      hint: hint,
                      title: tool == Tool.textItem
                          ? textItem?.at(_positionMs - textItem.startMs)
                          : selected?.title?.at(_sourceMsAtPlayhead(selected)),
                      crop: selected?.transform,
                      onGestureStart: _gestureBegin,
                      onGestureEnd: () {
                        _gestureEnd();
                        _flushReload();
                      },
                      onPoseChange: _onPoseChange,
                      onTitleMove: tool == Tool.textItem
                          ? _onTextItemMove
                          : _onTitleMove,
                      onCropEdge: _onCropEdge,
                    ),
                  if (sized case (final sizedId, final sizedTitle))
                    Positioned(
                      left: 2,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: Container(
                          width: 36,
                          height: 190,
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: .35),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: RotatedBox(
                            quarterTurns: 3,
                            child: Slider(
                              key: const ValueKey('text-size-slider'),
                              min: 24,
                              max: 108,
                              value: sizedTitle.size.clamp(24, 108),
                              onChangeStart: (_) => _gestureBegin(),
                              onChanged: (v) => _editor.updateTitle(
                                sizedId,
                                sizedTitle.copyWith(size: v),
                              ),
                              onChangeEnd: (_) {
                                _gestureEnd();
                                _flushReload();
                              },
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (_pathFor case final id?) ...[
                    TitlePathDraw(onDone: (s) => _applyTitlePath(id, s)),
                    Positioned(left: 8, right: 8, top: 8, child: _pathBar()),
                  ],
                  if (_track case final job?) ...[
                    TrackBoxGuide(
                      box: job.box,
                      busy: job.progress != null,
                      onChanged: (b) => setState(() => job.box = b),
                    ),
                    Positioned(
                      left: 8,
                      right: 8,
                      bottom: 8,
                      child: _trackBar(job),
                    ),
                  ],
                  if (_previewLoading && ready)
                    const Positioned(
                      right: 8,
                      top: 8,
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: pikoLime,
                        ),
                      ),
                    ),
                  if (_previewError != null)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Container(
                        color: Colors.black87,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                _previewError!,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.amber,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () {
                                _loaded = null;
                                _onEdit();
                              },
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------- Region C ----

  bool get _historyIdle =>
      !_importing && !_exporting && !_freezing && _tool == null;

  Widget _playbackRow(PikoProject project, bool ready) => SizedBox(
    height: 60,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          PikoIconButton(
            label: 'Undo',
            icon: Icons.undo_rounded,
            onPressed: _historyIdle && _editor.canUndo ? _editor.undo : null,
          ),
          PikoIconButton(
            label: 'Redo',
            icon: Icons.redo_rounded,
            onPressed: _historyIdle && _editor.canRedo ? _editor.redo : null,
          ),
          Expanded(
            child: ValueListenableBuilder<int>(
              valueListenable: _positionNotifier,
              builder: (_, ms, _) => FittedBox(
                fit: BoxFit.scaleDown,
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: formatTime(ms, precise: true),
                        style: const TextStyle(color: pikoText),
                      ),
                      TextSpan(
                        text: '  /  ${formatTime(project.durationMs)}',
                        style: const TextStyle(color: pikoFaint),
                      ),
                    ],
                  ),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    letterSpacing: .6,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
          PikoIconButton(
            label: _fullscreen ? 'Exit full screen' : 'Full screen preview',
            icon: _fullscreen
                ? Icons.fullscreen_exit_rounded
                : Icons.open_in_full_rounded,
            onPressed: ready
                ? () => setState(() => _fullscreen = !_fullscreen)
                : null,
          ),
          PikoIconButton(
            label: 'Cut at playhead',
            icon: Icons.content_cut_rounded,
            onPressed: ready && _historyIdle ? _cutAtPlayhead : null,
          ),
          const SizedBox(width: 2),
          IconButton(
            tooltip: _playing
                ? 'Pause'
                : _ended
                ? 'Replay timeline'
                : 'Play timeline',
            onPressed: ready ? _togglePlayback : null,
            style: IconButton.styleFrom(
              backgroundColor: ready ? pikoText : pikoSurface,
              shape: const CircleBorder(),
              minimumSize: const Size(46, 46),
            ),
            icon: Icon(
              _playing
                  ? Icons.pause_rounded
                  : _ended
                  ? Icons.replay_rounded
                  : Icons.play_arrow_rounded,
              size: 28,
              color: ready ? pikoBackground : pikoDisabled,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _timelineControls(PikoProject project, bool ready) => SizedBox(
    height: 48,
    child: Row(
      children: [
        const SizedBox(width: 8),
        PikoIconButton(
          label: 'Previous frame',
          icon: Icons.skip_previous_rounded,
          onPressed: ready ? () => _seekTo(_positionMs - 34) : null,
        ),
        PikoIconButton(
          label: 'Next frame',
          icon: Icons.skip_next_rounded,
          onPressed: ready ? () => _seekTo(_positionMs + 34) : null,
        ),
        PopupMenuButton<Object>(
          tooltip: 'Aspect ratio and preview quality',
          onSelected: (v) =>
              v is PreviewQuality ? _setPreviewQuality(v) : _previewCopies(),
          enabled: ready,
          itemBuilder: (_) => const [
            PopupMenuItem(
              value: PreviewQuality.fast,
              child: Text('Fast preview'),
            ),
            PopupMenuItem(
              value: PreviewQuality.clear,
              child: Text('Clear preview'),
            ),
            PopupMenuDivider(),
            PopupMenuItem(
              key: ValueKey('preview-copies'),
              value: 'copies',
              child: Text('Preview copies…'),
            ),
          ],
          child: Container(
            margin: const EdgeInsets.only(left: 4),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: pikoBorder),
            ),
            child: Text(project.frame.ratio, style: pikoCaption),
          ),
        ),
        _quickKeyButton(ready),
        const Spacer(),
        PikoIconButton(
          label: _doubleTapCut
              ? 'Turn double-tap cut off'
              : 'Turn double-tap cut on',
          selected: _doubleTapCut,
          icon: Icons.touch_app_rounded,
          onPressed: ready
              ? () {
                  setState(() => _doubleTapCut = !_doubleTapCut);
                  showMessage(
                    context,
                    _doubleTapCut
                        ? 'Double-tap the preview to cut at the playhead.'
                        : 'Double-tap cut is off.',
                  );
                }
              : null,
        ),
        PikoIconButton(
          label: _snapping ? 'Turn snapping off' : 'Turn snapping on',
          selected: _snapping,
          icon: Icons.align_horizontal_center_rounded,
          onPressed: ready
              ? () => setState(() => _snapping = !_snapping)
              : null,
        ),
        PikoIconButton(
          label: 'Zoom out timeline',
          icon: Icons.remove_rounded,
          onPressed: ready ? () => _timelineViewport.zoom(.75) : null,
        ),
        PikoIconButton(
          label: 'Zoom in timeline',
          icon: Icons.add_rounded,
          onPressed: ready ? () => _timelineViewport.zoom(1.33) : null,
        ),
        const SizedBox(width: 4),
      ],
    ),
  );

  // ---------------------------------------------------------- Region E ----

  List<DockButton> _clipTools(
    PikoProject project,
    TimelineClip selected,
    bool canEdit,
  ) {
    final video = project.assetFor(selected).kind == MediaKind.video;
    return [
      DockButton(
        icon: Icons.content_cut_rounded,
        label: 'Split',
        onTap: canEdit ? _splitAtPlayhead : null,
      ),
      DockButton(
        icon: Icons.straighten_rounded,
        label: 'Trim',
        onTap: canEdit ? () => _openTool(Tool.trim) : null,
      ),
      DockButton(
        key: const ValueKey('dock-select'),
        icon: Icons.checklist_rounded,
        label: 'Select',
        onTap: canEdit && project.clips.length > 1 ? _startPicking : null,
      ),
      DockButton(
        icon: Icons.speed_rounded,
        label: selected.speedCurve != null
            ? 'Curve'
            : selected.speed == ClipSpeed.normal
            ? 'Speed'
            : selected.speed.label,
        selected: selected.retimed,
        onTap: canEdit && video ? () => _openTool(Tool.speed) : null,
      ),
      DockButton(
        icon: Icons.swap_horiz_rounded,
        label: 'Replace',
        onTap: canEdit ? _replaceClipMedia : null,
      ),
      DockButton(
        icon: Icons.crop_rounded,
        label: 'Crop',
        onTap: canEdit ? () => _openTool(Tool.crop) : null,
      ),
      DockButton(
        icon: Icons.open_with_rounded,
        label: 'Transform',
        onTap: canEdit ? () => _openTool(Tool.transform) : null,
      ),
      DockButton(
        icon: Icons.animation_rounded,
        label: 'Motion',
        selected: selected.transform.motion != null,
        onTap: canEdit ? () => _openTool(Tool.motion) : null,
      ),
      DockButton(
        icon: Icons.tune_rounded,
        label: 'Adjust',
        onTap: canEdit ? () => _openTool(Tool.adjust) : null,
      ),
      DockButton(
        icon: Icons.diamond_outlined,
        label: 'Keyframes',
        selected: !selected.anim.isEmpty,
        onTap: canEdit ? () => _openTool(Tool.keyframes) : null,
      ),
      DockButton(
        icon: Icons.colorize_rounded,
        label: 'Pick colour',
        selected: selected.qual != null,
        onTap: canEdit ? () => _openTool(Tool.qualifier) : null,
      ),
      DockButton(
        icon: Icons.interests_outlined,
        label: 'Mask',
        selected: selected.mask != null,
        onTap: canEdit ? () => _openTool(Tool.mask) : null,
      ),
      DockButton(
        icon: Icons.blur_on_rounded,
        label: 'Green screen',
        selected: selected.key != null,
        onTap: canEdit ? () => _openTool(Tool.chromaKey) : null,
      ),
      if (project.assetFor(selected).kind == MediaKind.video)
        DockButton(
          key: const ValueKey('dock-cutout'),
          icon: Icons.person_rounded,
          label: 'Remove BG',
          selected: selected.cutout != null,
          onTap: canEdit ? () => _openTool(Tool.cutout) : null,
        ),
      if (project.assetFor(selected).kind == MediaKind.video)
        DockButton(
          key: const ValueKey('dock-steady'),
          icon: Icons.video_stable_rounded,
          label: 'Stabilize',
          selected: selected.steady != null,
          onTap: canEdit ? () => _openTool(Tool.steady) : null,
        ),
      DockButton(
        icon: Icons.graphic_eq_rounded,
        label: 'Clip audio',
        selected:
            !selected.afx.isDefault ||
            selected.anim.animated('volume') ||
            selected.anim.animated('pan'),
        onTap: canEdit ? () => _openTool(Tool.clipAudio) : null,
      ),
      if (video)
        DockButton(
          icon: selected.muted
              ? Icons.volume_up_rounded
              : Icons.call_split_rounded,
          label: selected.muted ? 'Restore sound' : 'Extract audio',
          selected: selected.muted,
          onTap: canEdit ? _extractAudio : null,
        ),
      DockButton(
        icon: Icons.fit_screen_rounded,
        label: 'Fill frame',
        selected:
            (selected.transform.zoom - _editor.fillZoomOf(selected.id)).abs() <
                .005 &&
            _editor.fillZoomOf(selected.id) > 1,
        onTap: canEdit ? () => _editor.toggleFillFrame(selected.id) : null,
      ),
      if (!video && _editor.slideshowPhotoCount > 0)
        DockButton(
          icon: Icons.slideshow_rounded,
          label: 'Slideshow',
          onTap: canEdit ? _slideshow : null,
        ),
      if (selected.compound != null)
        DockButton(
          icon: Icons.layers_clear_rounded,
          label: 'Break apart',
          onTap: canEdit ? _breakApart : null,
        )
      else if (Compounds.maxGroup(
            _editor.project,
            _editor.project.clips.indexOf(selected),
          ) >=
          CompoundSource.minClips)
        DockButton(
          icon: Icons.library_add_rounded,
          label: 'Group clips',
          onTap: canEdit ? () => _groupClips() : null,
        ),
      if (video)
        DockButton(
          icon: Icons.fast_rewind_rounded,
          label: 'Reverse',
          onTap: canEdit ? _reverseClip : null,
        ),
      DockButton(
        icon: Icons.color_lens_outlined,
        label: 'Grade',
        selected: !selected.grade.isDefault,
        onTap: canEdit ? () => _openTool(Tool.grade) : null,
      ),
      DockButton(
        icon: Icons.auto_awesome_mosaic_outlined,
        label: 'Filters',
        selected: selected.fx.hasLook,
        onTap: canEdit ? () => _openTool(Tool.filters) : null,
      ),
      DockButton(
        icon: Icons.blur_on_rounded,
        label: 'Effects',
        onTap: canEdit ? () => _openTool(Tool.effects) : null,
      ),
      DockButton(
        icon: Icons.title_rounded,
        label: 'Clip text',
        onTap: canEdit ? _addClipText : null,
      ),
      DockButton(
        icon: Icons.pause_circle_outline_rounded,
        label: video ? 'Freeze' : 'Hold',
        onTap: canEdit ? _freezeClip : null,
      ),
      DockButton(
        icon: Icons.graphic_eq_rounded,
        label: 'Silence',
        onTap: canEdit && video ? _removeSilence : null,
      ),
      DockButton(
        icon: Icons.copy_rounded,
        label: 'Duplicate',
        onTap: canEdit ? _duplicateSelection : null,
      ),
      DockButton(
        icon: Icons.delete_outline_rounded,
        label: 'Delete',
        danger: true,
        onTap: canEdit ? _deleteSelection : null,
      ),
    ];
  }

  Widget _dock(
    PikoProject project,
    TimelineClip? selected,
    bool ready,
    bool busy,
  ) {
    final canEdit = ready;
    List<Widget> items;
    switch (_sel) {
      case TimelineSelection.clip when selected != null:
        items = _clipTools(project, selected, canEdit)
            .where(
              (t) => {
                'Split',
                'Trim',
                'Select',
                'Speed',
                'Curve',
                selected.speed.label,
                'Transform',
                'Adjust',
                'Motion',
              }.contains(t.label),
            )
            .toList();
      case TimelineSelection.text when selected?.title != null:
        items = [
          DockButton(
            icon: Icons.edit_rounded,
            label: 'Edit',
            onTap: canEdit
                ? () => _openTool(Tool.text, textTab: TextTab.text)
                : null,
          ),
          DockButton(
            icon: Icons.font_download_outlined,
            label: 'Font',
            onTap: canEdit
                ? () => _openTool(Tool.text, textTab: TextTab.font)
                : null,
          ),
          DockButton(
            icon: Icons.format_bold_rounded,
            label: 'Style',
            onTap: canEdit
                ? () => _openTool(Tool.text, textTab: TextTab.style)
                : null,
          ),
          DockButton(
            icon: Icons.palette_outlined,
            label: 'Color',
            onTap: canEdit
                ? () => _openTool(Tool.text, textTab: TextTab.color)
                : null,
          ),
          DockButton(
            icon: Icons.animation_rounded,
            label: 'Animation',
            onTap: canEdit
                ? () => _openTool(Tool.text, textTab: TextTab.animate)
                : null,
          ),
          DockButton(
            icon: Icons.timelapse_rounded,
            label: 'Duration',
            onTap: canEdit
                ? () => _openTool(Tool.text, textTab: TextTab.time)
                : null,
          ),
          DockButton(
            icon: Icons.delete_outline_rounded,
            label: 'Delete',
            danger: true,
            onTap: canEdit ? _deleteSelection : null,
          ),
        ];
      case TimelineSelection.overlay
          when project.overlayById(_selOverlayId ?? '') != null:
        items = [
          DockButton(
            icon: Icons.open_with_rounded,
            label: 'Transform',
            onTap: canEdit
                ? () => _openTool(Tool.overlay, overlayTab: 1)
                : null,
          ),
          DockButton(
            icon: Icons.opacity_rounded,
            label: 'Opacity',
            onTap: canEdit
                ? () => _openTool(Tool.overlay, overlayTab: 0)
                : null,
          ),
          DockButton(
            icon: Icons.animation_rounded,
            label: 'Animation',
            onTap: canEdit
                ? () => _openTool(Tool.overlay, overlayTab: 2)
                : null,
          ),
          // A picture has no sound to adjust.
          if (project
                  .assetOfOverlay(project.overlayById(_selOverlayId ?? '')!)
                  .kind !=
              MediaKind.image)
            DockButton(
              icon: Icons.volume_up_outlined,
              label: 'Sound',
              onTap: canEdit
                  ? () => _openTool(Tool.overlay, overlayTab: 3)
                  : null,
            ),
          DockButton(
            key: const ValueKey('dock-layer-track'),
            icon: Icons.my_location_rounded,
            label: 'Track',
            onTap: canEdit && _selOverlayId != null
                ? () => _beginTracking(_TrackKind.layer, _selOverlayId!)
                : null,
          ),
          if (project
                  .assetOfOverlay(project.overlayById(_selOverlayId ?? '')!)
                  .kind ==
              MediaKind.video)
            DockButton(
              key: const ValueKey('dock-layer-cutout'),
              icon: Icons.person_rounded,
              label: 'Remove BG',
              selected:
                  project.overlayById(_selOverlayId ?? '')!.cutout != null,
              onTap: canEdit
                  ? () => _openTool(
                      Tool.overlay,
                      overlayTab: OverlayPanel.cutoutTab,
                    )
                  : null,
            ),
          DockButton(
            icon: Icons.content_cut_rounded,
            label: 'Split',
            onTap: canEdit ? _splitSelectedOverlay : null,
          ),
          DockButton(
            icon: Icons.copy_rounded,
            label: 'Duplicate',
            onTap: canEdit ? _duplicateSelection : null,
          ),
          DockButton(
            icon: Icons.swap_horiz_rounded,
            label: 'Replace',
            onTap: canEdit ? _replaceOverlay : null,
          ),
          DockButton(
            icon: Icons.delete_outline_rounded,
            label: 'Delete',
            danger: true,
            onTap: canEdit ? _deleteSelection : null,
          ),
        ];
      case TimelineSelection.sound when _selectedSound != null:
        final linked =
            !_selVoice && linkedPlacement(project, _selectedSound!) != null;
        items = [
          if (linked)
            DockButton(
              key: const ValueKey('dock-unlink'),
              icon: Icons.link_off_rounded,
              label: 'Unlink',
              onTap: canEdit
                  ? () {
                      _editor.unlinkSound(_selSoundId!);
                      showMessage(
                        context,
                        'The sound moves on its own now. Undo links it again.',
                      );
                    }
                  : null,
            ),
          DockButton(
            icon: Icons.volume_up_rounded,
            label: 'Volume',
            onTap: canEdit ? () => _openTool(Tool.sound) : null,
          ),
          DockButton(
            icon: Icons.show_chart_rounded,
            label: 'Fade',
            onTap: canEdit ? () => _openTool(Tool.sound) : null,
          ),
          DockButton(
            icon: Icons.content_cut_rounded,
            label: 'Split',
            onTap: canEdit ? _splitSelectedSound : null,
          ),
          DockButton(
            icon: Icons.equalizer_rounded,
            label: 'Mixer',
            onTap: canEdit ? () => _openTool(Tool.mixer) : null,
          ),
          DockButton(
            icon: Icons.copy_rounded,
            label: 'Duplicate',
            onTap: canEdit ? _duplicateSelection : null,
          ),
          DockButton(
            icon: Icons.delete_outline_rounded,
            label: 'Delete',
            danger: true,
            onTap: canEdit ? _deleteSelection : null,
          ),
        ];
      default:
        items = [
          DockButton(
            icon: Icons.add_photo_alternate_outlined,
            label: 'Media',
            onTap: !busy && _media.supported ? _import : null,
          ),
          DockButton(
            icon: Icons.music_note_rounded,
            label: 'Audio',
            onTap: canEdit ? () => _openTool(Tool.audioMenu) : null,
          ),
          DockButton(
            icon: Icons.title_rounded,
            label: 'Text',
            onTap: canEdit ? _addText : null,
          ),
          DockButton(
            icon: Icons.layers_outlined,
            label: 'Overlay',
            selected: project.overlays.isNotEmpty,
            onTap: canEdit ? _importOverlay : null,
          ),
          DockButton(
            icon: Icons.blur_on_rounded,
            label: 'Effects',
            onTap: canEdit && selected != null
                ? () => _openTool(Tool.effects)
                : null,
          ),
          DockButton(
            icon: Icons.auto_awesome_mosaic_outlined,
            label: 'Filters',
            onTap: canEdit && selected != null
                ? () => _openTool(Tool.filters)
                : null,
          ),
          DockButton(
            icon: Icons.aspect_ratio_rounded,
            label: 'Canvas',
            selected: _safeZones,
            onTap: canEdit ? () => _openTool(Tool.canvas) : null,
          ),
          DockButton(
            icon: Icons.subtitles_outlined,
            label: 'Captions',
            selected: !project.captions.isEmpty,
            onTap: canEdit ? _captions : null,
          ),
          DockButton(
            icon: Icons.emoji_emotions_outlined,
            label: 'Stickers',
            selected: project.stickers.isNotEmpty,
            onTap: canEdit && project.clips.isNotEmpty
                ? () => _openTool(Tool.stickers)
                : null,
          ),
          DockButton(
            icon: Icons.layers_rounded,
            label: 'Adjust layer',
            selected: project.adjustments.isNotEmpty,
            onTap: canEdit ? _adjustments : null,
          ),
          DockButton(
            icon: Icons.auto_fix_high_rounded,
            label: 'AI edit',
            onTap: canEdit ? _aiEdit : null,
          ),
          DockButton(
            icon: Icons.palette_outlined,
            label: 'Brand',
            selected: project.logo != null,
            onTap: canEdit ? _brandKit : null,
          ),
          DockButton(
            icon: Icons.align_horizontal_center_rounded,
            label: 'Beat sync',
            onTap:
                canEdit &&
                    project.audioClips.isNotEmpty &&
                    project.clips.length > 1
                ? _syncToBeat
                : null,
          ),
        ];
    }
    final label = switch (_sel) {
      TimelineSelection.clip =>
        selected == null
            ? ''
            : 'Clip ${project.clips.indexWhere((c) => c.id == selected.id) + 1} · ${formatTime(selected.durationMs, precise: true)} · Drag to move',
      TimelineSelection.text =>
        'Text · ${selected?.title?.text.replaceAll('\n', ' ') ?? ''}',
      TimelineSelection.overlay => 'Overlay',
      TimelineSelection.sound => _soundLabel(project),
      _ => '',
    };
    return Container(
      decoration: const BoxDecoration(
        color: pikoPanel,
        border: Border(top: BorderSide(color: pikoBorder)),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (label.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: pikoCaption,
                    ),
                  ),
                  PikoIconButton(
                    label: 'Clear selection',
                    icon: Icons.close_rounded,
                    onPressed: _deselect,
                  ),
                ],
              ),
            ),
          SizedBox(
            height: 88,
            child: Row(
              children: [
                Expanded(
                  child: ListView.separated(
                    key: PageStorageKey('dock-${_sel.name}'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    scrollDirection: Axis.horizontal,
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 2),
                    itemBuilder: (_, i) => items[i],
                  ),
                ),
                if (_sel == TimelineSelection.clip && selected != null)
                  DockButton(
                    icon: Icons.grid_view_outlined,
                    label: 'All tools',
                    onTap: canEdit ? () => _openTool(Tool.tools) : null,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ----------------------------------------------- inline tool panels ----

  Widget _toolPanel(
    Tool tool,
    PikoProject project,
    TimelineClip? clip,
    bool ready,
    Size size,
  ) {
    final maxH = size.width >= 720
        ? max(160.0, size.height - 124)
        : (size.height * .30).clamp(96.0, 300.0);
    String title;
    Widget child;
    VoidCallback? reset;
    Widget? trailing;
    final editor = _editor;
    switch (tool) {
      case Tool.tools:
        title = 'Clip tools';
        child = PikoToolBrowser(
          tools: [
            for (final t in _clipTools(project, clip!, ready))
              (
                label: t.label,
                icon: t.icon,
                action: t.onTap,
                group: switch (t.label) {
                  'Grade' || 'Adjust' || 'Filters' || 'Pick colour' => 'Color',
                  'Motion' || 'Keyframes' || 'Stabilize' => 'Motion',
                  'Mask' ||
                  'Green screen' ||
                  'Remove BG' ||
                  'Effects' => 'Effects',
                  'Clip audio' || 'Silence' => 'Audio',
                  _ => 'Edit',
                },
              ),
          ],
        );
      case Tool.speed:
        title = 'Speed';
        child = SpeedPanel(
          editor: editor,
          clip: clip!,
          onPlay: () => _playClip(clip),
          playheadSourceMs: _sourceMsAtPlayhead(clip),
        );
        reset = () => editor.updateSpeed(clip.id, ClipSpeed.normal);
      case Tool.motion:
        title = 'Motion';
        child = MotionPanel(
          editor: editor,
          clip: clip!,
          end: _motionEnd,
          onFrame: (end) {
            final (a, b) = _visibleSpan(clip.id);
            _seekTo(end ? b : a);
          },
          onPlay: () => _playClip(clip),
        );
        reset = () {
          editor.updateMotion(clip.id, MotionPreset.zoomIn.build(clip));
          _motionEnd.value = false;
        };
        trailing = clip.transform.motion == null
            ? null
            : TextButton(
                onPressed: () => editor.updateMotion(clip.id, null),
                style: TextButton.styleFrom(foregroundColor: pikoDanger),
                child: const Text('Remove'),
              );
      case Tool.keyframes:
        title = 'Keyframes';
        child = ValueListenableBuilder<int>(
          valueListenable: _positionNotifier,
          builder: (_, _, _) => KeyframePanel(
            editor: editor,
            clip: clip!,
            sourceMs: _sourceMsAtPlayhead(clip),
            autoKey: _autoKey,
            onSeekSource: (src) => _seekClipSource(clip, src),
          ),
        );
        reset = () => editor.updateAnim(clip!.id, const ClipAnim());
      case Tool.mask:
        title = 'Mask';
        child = MaskEditor(
          mask: clip!.mask,
          onChanged: (m) => editor.updateMask(clip.id, m),
          hint: 'Animate the shape in Keyframes (the mask options appear once a mask is on).',
          onTrack: () => _beginTracking(_TrackKind.mask, clip.id),
        );
        reset = () => editor.updateMask(clip.id, null);
      case Tool.qualifier:
        title = 'Pick colour';
        child = QualifierEditor(
          qual: clip!.qual,
          onChanged: (q) => editor.updateQualifier(clip.id, q),
        );
        reset = () => editor.updateQualifier(clip.id, null);
      case Tool.chromaKey:
        title = 'Green screen';
        child = KeyEditor(
          keyValue: clip!.key,
          onChanged: (k) => editor.updateChromaKey(clip.id, k),
        );
        reset = () => editor.updateChromaKey(clip.id, null);
      case Tool.cutout:
        title = 'Remove background';
        child = ValueListenableBuilder<double?>(
          valueListenable: _cutoutProgress,
          builder: (_, p, _) => CutoutPanel(
            cutout: clip!.cutout,
            progress: _cutoutFor == clip.id ? p : null,
            stale:
                clip.cutout?.stale(clip.sourceInMs, clip.sourceOutMs) ?? false,
            onStart: () => _removeBackground(clipId: clip.id),
            onCancel: _media.cancelMatte,
            onChanged: (c) => editor.updateCutout(clip.id, c),
          ),
        );
        reset = () => editor.updateCutout(clip!.id, null);
      case Tool.steady:
        title = 'Stabilize';
        child = ValueListenableBuilder<double?>(
          valueListenable: _steadyProgress,
          builder: (_, p, _) => SteadyPanel(
            steady: clip!.steady,
            progress: _steadyFor == clip.id ? p : null,
            stale:
                clip.steady?.stale(clip.sourceInMs, clip.sourceOutMs) ?? false,
            onStart: () => _stabilize(clip.id),
            onCancel: _media.cancelStabilize,
            onChanged: (s) => editor.updateSteady(clip.id, s),
          ),
        );
        reset = () => editor.updateSteady(clip!.id, null);
      case Tool.clipAudio:
        title = 'Clip audio';
        child = ClipAudioPanel(
          editor: editor,
          clip: clip!,
          sourceMs: _sourceMsAtPlayhead(clip),
          onSeekSource: (src) {
            final i = project.clips.indexWhere((c) => c.id == clip.id);
            final local =
                (clip.timelineUsFor((src - clip.sourceInMs) * 1000) / 1000)
                    .round();
            _seekTo(project.timeline.startsMs[i] + local);
          },
        );
        reset = () {
          editor.updateClipAudioFx(clip.id, const AudioFx());
          editor.updateAnim(
            clip.id,
            clip.anim.withTrack('volume', const []).withTrack('pan', const []),
          );
        };
      case Tool.transform:
        title = 'Transform';
        child = TransformPanel(editor: editor, clip: clip!);
        reset = () => editor.updateTransform(
          clip.id,
          ClipTransform(
            left: clip.transform.left,
            right: clip.transform.right,
            top: clip.transform.top,
            bottom: clip.transform.bottom,
            motion: clip.transform.motion,
            blur: clip.transform.blur,
          ),
        );
      case Tool.crop:
        final asset = project.assetFor(clip!);
        title = 'Crop';
        child = CropPanel(
          editor: editor,
          clip: clip,
          sourceAspect: asset.width / max(1, asset.height),
          frameAspect: project.frame.width / project.frame.height,
        );
        reset = () => editor.updateTransform(
          clip.id,
          clip.transform.copyWith(left: 0, right: 0, top: 0, bottom: 0),
        );
      case Tool.adjust:
        title = 'Adjust';
        child = ValueListenableBuilder<int>(
          valueListenable: _positionNotifier,
          builder: (_, _, _) {
            final c = _editor.project.clips
                .where((c) => c.id == clip!.id)
                .firstOrNull;
            if (c == null) return const SizedBox.shrink();
            return AdjustPanel(
              editor: editor,
              clip: c,
              sourceMs: _sourceMsAtPlayhead(c),
            );
          },
        );
        reset = () {
          editor.updateColor(clip!.id, const ClipColor());
          var anim = clip.anim;
          for (final p in colorAnimProps) {
            anim = anim.withTrack(p.id, const []);
          }
          editor.updateAnim(clip.id, anim);
        };
      case Tool.grade:
        title = 'Color grade';
        child = ValueListenableBuilder<int>(
          valueListenable: _positionNotifier,
          builder: (_, _, _) {
            final c = _editor.project.clips
                .where((c) => c.id == clip!.id)
                .firstOrNull;
            if (c == null) return const SizedBox.shrink();
            return GradePanel(
              editor: editor,
              clip: c,
              graphSize: size.width >= 720
                  ? 200
                  : (maxH - 124).clamp(112.0, 168.0),
              readScopes: _media.supported ? _media.scopes : null,
              sourceMs: _sourceMsAtPlayhead(c),
              onSeekSource: (src) => _seekClipSource(c, src),
            );
          },
        );
        reset = () {
          editor.updateGrade(clip!.id, const ClipGrade());
          final fresh =
              _editor.project.clips.where((c) => c.id == clip.id).firstOrNull ??
              clip;
          editor.updateAnim(
            clip.id,
            fresh.anim.withTrack(gradeAmountProp.id, const []),
          );
        };
      case Tool.filters:
      case Tool.effects:
        title = tool == Tool.filters ? 'Filters' : 'Effects';
        child = FiltersPanel(
          key: ValueKey(tool),
          editor: editor,
          clip: clip!,
          thumbnail: project.assetFor(clip).thumbnailPath,
          startOnEffects: tool == Tool.effects,
          looks: LookStore.forProjects(widget.repository.root),
        );
        reset = () {
          editor.updateFx(clip.id, const ClipFx());
          if (tool == Tool.effects) editor.updateStack(clip.id, const []);
        };
      case Tool.transition:
        title = 'Transition';
        child = TransitionPanel(
          editor: editor,
          fromId: _selTransitionFrom ?? '',
          onReplay: () => _replayTransition(_selTransitionFrom ?? ''),
        );
      case Tool.text:
        title = 'Text';
        child = TextPanel(
          key: ValueKey(_textTab),
          editor: editor,
          clip: clip!,
          initialTab: _textTab,
          onDrawPath: clip.title == null ? null : () => _beginPathDraw(clip.id),
          keyframes: clip.title == null
              ? null
              : ValueListenableBuilder<int>(
                  valueListenable: _positionNotifier,
                  builder: (_, _, _) {
                    final c = _editor.project.clips
                        .where((c) => c.id == clip.id)
                        .firstOrNull;
                    if (c?.title == null) return const SizedBox.shrink();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            key: const ValueKey('title-track'),
                            onPressed: () =>
                                _beginTracking(_TrackKind.title, c!.id),
                            icon: const Icon(
                              Icons.my_location_rounded,
                              size: 18,
                            ),
                            label: const Text('Track motion'),
                          ),
                        ),
                        KeyframeEditor(
                          target: titleKeyTarget(
                            editor,
                            c!,
                            _sourceMsAtPlayhead(c),
                          ),
                          autoKey: _autoKey,
                          onSeek: (src) => _seekClipSource(c, src),
                        ),
                      ],
                    );
                  },
                ),
        );
      case Tool.overlay:
        final layer = project.overlayById(_selOverlayId ?? '');
        if (layer == null) return const SizedBox.shrink();
        final asset = project.assetOfOverlay(layer);
        title = 'Overlay';
        child = OverlayPanel(
          key: ValueKey(_overlayTab),
          editor: editor,
          overlay: layer,
          initialTab: _overlayTab,
          onTab: (i) => setState(() => _overlayShownTab = i),
          frameAspect: project.frame.width / project.frame.height,
          sourceAspect: asset.width / max(1, asset.height),
          keyframes: ValueListenableBuilder<int>(
            valueListenable: _positionNotifier,
            builder: (_, ms, _) {
              final o = _editor.project.overlayById(layer.id);
              if (o == null) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  KeyframeEditor(
                    target: overlayKeyTarget(
                      editor,
                      o,
                      ms,
                      project.frame.width / project.frame.height,
                      asset.width / max(1, asset.height),
                    ),
                    autoKey: _autoKey,
                    onSeek: (src) => _seekTo(o.startMs + src - o.sourceInMs),
                  ),
                  const SizedBox(height: sp8),
                  MotionBlurRow.layer(editor: editor, layer: o),
                ],
              );
            },
          ),
          cutout: asset.kind != MediaKind.video
              ? null
              : ValueListenableBuilder<double?>(
                  valueListenable: _cutoutProgress,
                  builder: (_, p, _) {
                    final o = _editor.project.overlayById(layer.id);
                    if (o == null) return const SizedBox.shrink();
                    return CutoutPanel(
                      cutout: o.cutout,
                      progress: _cutoutFor == o.id ? p : null,
                      stale:
                          o.cutout?.stale(o.sourceInMs, o.sourceOutMs) ?? false,
                      onStart: () => _removeBackground(overlayId: o.id),
                      onCancel: _media.cancelMatte,
                      onChanged: (c) => editor.updateOverlayCutout(o.id, c),
                      onMain: false,
                    );
                  },
                ),
        );
      case Tool.sound:
        final sound = _selectedSound;
        if (sound == null) return const SizedBox.shrink();
        title = _selVoice ? 'Voice' : 'Music';
        child = ValueListenableBuilder<int>(
          valueListenable: _positionNotifier,
          builder: (_, ms, _) => AudioPanel(
            editor: editor,
            voice: _selVoice,
            clip: sound,
            positionMs: ms,
            onSeek: _seekTo,
          ),
        );
      case Tool.mixer:
        title = 'Mixer';
        child = MeterHost(
          read: _media.audioLevels,
          playing: _playing,
          builder: (context, levels) => MixerPanel(
            editor: editor,
            levels: levels,
            stripHeight: size.width >= 720
                ? 212
                : (maxH - 92).clamp(132.0, 212.0),
          ),
        );
      case Tool.trim:
        title = 'Trim';
        final at = project.clips.indexWhere((c) => c.id == clip!.id);
        final before = at > 0 ? project.clips[at - 1] : null;
        final after = at >= 0 && at + 1 < project.clips.length
            ? project.clips[at + 1]
            : null;
        child = TrimPanel(
          editor: editor,
          clip: clip!,
          asset: project.assetFor(clip),
          previous: before == null ? null : (before, project.assetFor(before)),
          next: after == null ? null : (after, project.assetFor(after)),
        );
        reset = () =>
            editor.trim(clip.id, 0, project.assetFor(clip).durationMs);
      case Tool.textItem:
        title = 'Text';
        final item = _openTextItem;
        if (item == null) {
          child = const SizedBox.shrink();
          break;
        }
        final stand = TimelineClip(
          id: item.id,
          assetId: '',
          sourceInMs: 0,
          sourceOutMs: item.durationMs,
          title: item.title,
        );
        child = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ChipStrip(
              children: [
                PickChip(
                  key: const ValueKey('text-item-split'),
                  label: 'Split',
                  icon: Icons.content_cut_rounded,
                  selected: false,
                  onTap: () {
                    final b = editor.splitTextItem(item.id, _positionMs);
                    if (b == null) {
                      showMessage(
                        context,
                        'Put the playhead inside the text, at least 0.3 s from either end, to split it.',
                      );
                    } else {
                      _textItemSel.value = b.id;
                    }
                  },
                ),
                PickChip(
                  key: const ValueKey('text-item-duplicate'),
                  label: 'Duplicate',
                  icon: Icons.copy_rounded,
                  selected: false,
                  onTap: () {
                    final c = editor.duplicateTextItem(item.id);
                    if (c == null) {
                      showMessage(
                        context,
                        'That is the most text a project can hold (${TextItem.maxItems}).',
                      );
                      return;
                    }
                    _textItemSel.value = c.id;
                    _seekIntoTextItem();
                  },
                ),
                PickChip(
                  key: const ValueKey('text-item-delete'),
                  label: 'Delete',
                  icon: Icons.delete_outline_rounded,
                  selected: false,
                  onTap: () {
                    editor.removeTextItem(item.id);
                    _textItemSel.value = null;
                    _endTool(commit: true);
                  },
                ),
              ],
            ),
            const SizedBox(height: sp8),
            TextPanel(
              key: ValueKey('text-item-${item.id}-$_textTab'),
              editor: editor,
              clip: stand,
              initialTab: _textTab,
              time: TextItemTime(editor: editor, item: item),
              keyframes: ValueListenableBuilder<int>(
                valueListenable: _positionNotifier,
                builder: (_, ms, _) {
                  final t = _editor.textItem(item.id);
                  if (t == null) return const SizedBox.shrink();
                  return KeyframeEditor(
                    target: titleKeyTarget(
                      editor,
                      TimelineClip(
                        id: t.id,
                        assetId: '',
                        sourceInMs: 0,
                        sourceOutMs: t.durationMs,
                        title: t.title,
                      ),
                      ms - t.startMs,
                    ),
                    autoKey: _autoKey,
                    onSeek: (local) => _seekTo(t.startMs + local),
                  );
                },
              ),
            ),
          ],
        );
      case Tool.stickers:
        title = 'Stickers';
        child = StickerPanel(
          editor: editor,
          selection: _stickerSel,
          autoKey: _autoKey,
          position: _positionNotifier,
          onSeek: _seekTo,
          onPickPicture: _importing ? null : _importOverlay,
          onTrack: (id) => _beginTracking(_TrackKind.sticker, id),
        );
      case Tool.canvas:
        title = 'Canvas';
        child = _canvasPanel(project);
      case Tool.audioMenu:
        title = 'Audio';
        child = _audioMenu(project);
      case Tool.record:
        title = 'Record voice';
        child = VoiceRecorderPanel(
          remainingMs: project.durationMs - _recordStartMs,
          onResult: _finishRecording,
          onRecordingChanged: (on) {
            _recording = on;
            if (on) {
              _playRange(_recordStartMs, project.durationMs);
            } else {
              _rangeTimer?.cancel();
              _run(_media.pause);
              if (mounted) setState(() => _playing = false);
            }
          },
        );
    }
    return PanelFrame(
      title: title,
      onDone: () => _recording
          ? showMessage(context, 'Stop recording first.')
          : _endTool(commit: true),
      onCancel: () => _recording
          ? showMessage(context, 'Stop recording first.')
          : _endTool(commit: false),
      onReset: reset,
      trailing: trailing,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: SingleChildScrollView(child: child),
      ),
    );
  }

  Widget _canvasPanel(PikoProject project) {
    final current = InstagramPreset.forFrame(project.frame);
    final clip = _clipAtPlayhead();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChipStrip(
          children: [
            for (final preset in InstagramPreset.values)
              PickChip(
                label: '${preset.label} ${preset.frame.ratio}',
                selected: preset.frame == project.frame,
                onTap: () => _editor.setFrame(preset.frame),
              ),
          ],
        ),
        const SizedBox(height: sp8),
        Row(
          children: [
            PickChip(
              label: 'Safe zones',
              icon: Icons.crop_free_rounded,
              selected: _safeZones,
              onTap: () => setState(() => _safeZones = !_safeZones),
            ),
            const SizedBox(width: sp8),
            PickChip(
              label: 'Save cover',
              icon: Icons.image_outlined,
              selected: false,
              onTap: clip == null ? null : _saveCover,
            ),
          ],
        ),
        const SizedBox(height: sp8),
        Text(
          current.warning(project.frame, project.durationMs) ?? 'Clips fit inside the canvas; Fill frame in clip tools removes the bars. The cover is the source frame at the playhead.',
          style: const TextStyle(fontSize: 11, color: pikoMuted),
        ),
      ],
    );
  }

  Widget _audioMenu(PikoProject project) {
    Widget tile(IconData icon, String label, VoidCallback onTap) => PreviewTile(
      label: label,
      selected: false,
      size: 52,
      onTap: () {
        _endTool(commit: true);
        onTap();
      },
      child: Icon(icon, color: pikoText),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 78,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              tile(Icons.library_music_outlined, 'Add music', _importAudio),
              const SizedBox(width: sp8),
              tile(
                Icons.surround_sound_outlined,
                'Sound effects',
                _openSoundLibrary,
              ),
              const SizedBox(width: sp8),
              tile(Icons.file_open_outlined, 'Import voice', _importVoice),
              const SizedBox(width: sp8),
              tile(Icons.mic_rounded, 'Record voice', _recordVoice),
              const SizedBox(width: sp8),
              if (_media.supported)
                tile(
                  Icons.record_voice_over_outlined,
                  'Text to speech',
                  _textToSpeech,
                ),
              const SizedBox(width: sp8),
              tile(
                Icons.equalizer_rounded,
                'Mixer',
                () => _openTool(Tool.mixer),
              ),
            ],
          ),
        ),
        const Text(
          'Music and voice appear on the timeline. Tap a clip to edit its volume and fades.',
          style: TextStyle(fontSize: 11, color: pikoMuted),
        ),
      ],
    );
  }
}

/// The ◆ button's target: keys in the item's own time base, the playhead in it, the current value of
/// each property there, and how to store new keys.
enum _TrackKind { sticker, layer, mask, title }

/// A tracking session: what will follow, the box to follow on the preview, and progress once running.
class _TrackJob {
  _TrackJob(this.kind, this.id, this.box);
  final _TrackKind kind;
  final String id;
  TrackBox box;
  double? progress;

  /// Also follow how the thing grows and turns (the item's scale and rotation, or a mask's size and angle).
  bool shape = false;
}

class _QuickKey {
  const _QuickKey(this.what, this.keys, this.ms, this.now, this.write);
  final String what;
  final ClipAnim keys;
  final int ms;
  final Map<String, double> now;
  final void Function(ClipAnim) write;
}
