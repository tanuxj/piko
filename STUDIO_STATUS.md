# Piko Studio - capability matrix and status

Audited 2026-12-25 against the "Professional Mobile Video Editing Platform" brief.
Engine: Flutter UI, Android Kotlin on AndroidX Media3 (Transformer + GL frame processor). Preview and export build
the same Media3 composition, so any effect expressed as a Media3 `Effect` is identical in both. Project schema 16;
new clip fields are optional and omitted when neutral, so older projects open unchanged.

Legend: DONE = editing + preview + persistence + undo + export-path wired and tested as noted. PART = works but limited.
NEW = needs new engine work. DEVICE = needs device/codec support checks.

| Area | Status | Notes (refreshed 2027-01-02; the dated sections below have the detail) |
|---|---|---|
| Main track: trim/split/reorder/delete, undo/redo, autosave, slip/roll/slide, markers, group clips, reverse, replace media, freeze frame, picking several clips at once, linked audio/video, track lock | DONE | lock for the text and sticker rows: not built |
| Layers: overlay tracks V2..V5 (24 layers), PiP, photos, stickers, adjustment layers | DONE | see "multi-track timeline", "Photos and image overlays", "Stickers", "adjustment layers" |
| Audio: music/voice clips, fades, ducking, waveforms, EQ/dynamics/space/pitch, master bus, volume and pan keys, extract audio, voice changer, sound effects, noise and hum removal, stems | DONE | MP3 output: blocked (no encoder) |
| Transitions | DONE | the first kinds plus nine GPU shader kinds (wipe, blinds, iris, clock wipe, blur, RGB split, ripple, swirl, light leak) |
| Effects | PART | effect stack of 59 GPU shader effects with keys (Motion trail among them), filter looks, saved looks, Remove background (AI), Stabilize |
| Keyframes | DONE | every clip, text, sticker, layer, mask, colour, grade amount, audio and effect property; easings, Bezier, graph editor with other curves, several keys at once, copy/paste animation; motion tracking (position, size, turn); motion blur for main-track clips and video layers |
| Colour | PART | exposure/contrast/saturation/warmth (keyable) + Grade: wheels, RGB curves, HSL curves, shadows/highlights, tint, vibrance, .cube LUT import, keyed Grade amount, keyed whole looks; scopes; colour qualifier. Colour nodes and HDR/colour management: not built |
| Text | PART | text items on their own row (several at once, anywhere on the timeline) plus a title per clip, 33 bundled fonts + import, templates, 14 animations, keyframes, per-letter styles, curved text, text on a drawn path, tracking |
| Captions | DONE | manual, auto captions (offline Vosk), looks and word effects, bilingual, text to speech |
| Speed | DONE | fixed speeds, stepped ramps, smooth speed curves, reverse |
| Masks, chroma key, tracking | DONE | shape and pen masks with keys, green screen, motion tracking. Blend modes: blocked (Media3 compositor) |
| Export | PART | 720p..4K, H.264/H.265, bitrate, frame rate, range, audio only (M4A/WAV), stems. H.265/1440p/4K not checked on this emulator |

## Built in this change: Colour grade (phase 5 slice)

- `ClipGrade` (Kotlin + Dart): lift/gamma/gain wheels (RGB + master), shadows, highlights, tint, vibrance, four
  monotone-cubic curves (master/R/G/B, up to 16 points), `.cube` 3D LUT with intensity.
- Evaluated per pixel in float, baked to one 33^3 LUT, applied with Media3 `SingleColorLut` after the Adjust/Filters stage:
  the same table feeds preview and export.
- UI: Grade button in the clip dock -> inline panel (Wheels / Curves / Light / LUT), transaction = one undo step, Reset.
- Imported LUTs are validated (3D only, size/entry count) and copied into app storage.
- Tests: 10 Kotlin (`ClipGradeTest`: identity, lift/gain/gamma maths, shadows, vibrance, curve monotonicity, per-channel
  curve, .cube parse/sample/reject, validation, bake vs per-pixel) and 5 Dart (`grade_test.dart`).
- Verified on the emulator: Gain wheel drag changed the real preview (highlights turned magenta as dragged).

Not verified: exported-file frame comparison for the grade, Curves/Light/LUT tabs on device, real `.cube` import on device,
before/after compare, copy/paste grade, scopes, small/large screens. Interpolation outside 33^3 is trilinear in the
GPU LUT, so tiny differences from the per-pixel maths are expected (<1/255 on smooth grades, more on sharp curves).
Colour management (Rec.709 vs HDR/log) is not implemented: grading assumes SDR code values.

## Remaining roadmap (honest)

The roadmap written here at the start is done apart from the blocked items; the current list is "Blocked / not built" below
and the "Limits" line of each section. (The first paragraph of the grade section above is from the first slice.)

## Built: transition registry (phase 3, first slice)

- New kinds: Smooth Dissolve, Fade to White, Dip to Color, Exposure Flash, Zoom Out, Spin, Camera Shake.
- New per-join settings: intensity, easing (auto/linear/ease in/out/smooth), dip colour. Panel controls are generated from
  `TransitionKind.params`, so a control appears only for kinds that honour it. Categories: Basic / Camera / Light / Glitch.
- Native: `TransitionFx` (lane state incl. rotation, easing, intensity, flash colour channel), `TransitionTimeline`
  (per-join arrays), `TransitionFlashOverlay` (colour flash). Preview and export use the same timeline.
- Tests: 8 new Kotlin cases (every kind start/end invariants, dips, flash, spin, shake, intensity, easing, timeline plumbing),
  2 Dart registry/persistence cases. Emulator: panel shows the new categories/controls; Spin applied and the preview plays through it.
- Not verified: a captured mid-transition frame of each new kind, exported-file comparison.

## Built: effect stack (phase 3, second slice)

- `ShaderFx` is a custom Media3 `GlEffect`; `ShaderLib` holds 36 fragment shaders (blur: pixelate, directional, zoom, tilt-shift,
  noise reduction; cinematic: bloom, soft glow, halation, anamorphic streak, chromatic aberration, film flicker, film damage,
  letterbox; stylised: VHS, RGB split, posterize, duotone, edge detect, sketch, cartoon, digital glitch; distortion: wave, ripple,
  fisheye, bulge, twirl, mirror, kaleidoscope, stretch; camera: shake, zoom pulse, strobe, flash; lighting: spotlight, light sweep,
  colour light; utility: sharpen). All animated effects take time from the frame timestamp, so preview and export agree.
- Each clip has an ordered stack (max 8): enable/disable, reorder, duplicate, reset, remove, 1-2 parameters per effect
  (generated from `effectDefs`). Stored as optional `stack` in the clip JSON (schema stays 15).
- A Dart test checks the Dart registry and the Kotlin shader list stay identical.
- Verified on the emulator: all 36 effects were applied to real footage in the live preview with no frame-processing errors
  and visibly different results (screenshots r1-r6). Because the test harness seeks asynchronously some montage frames were
  labelled one slot off, so individual looks were judged by appearance, not by slot. Exported-file comparison not done.
- Known: effects see the whole canvas including letterbox bars; Glow was re-tuned after the first look (softer).
- Not built: applying to ranges/adjustment layers. (Saving a stack as a preset: see "Saved looks" below; per-effect keyframes were built in phase 4.)

## Built: property keyframes (phase 4, first slice)

**What exists**
- Native `KeyTracks.kt`: per-clip tracks for `x`, `y`, `scale`, `rotation`, `opacity` and each effect's two settings (`fxN.a/.b`). 11 easings incl. hold, overshoot, bounce, elastic, spring and CSS-style custom Bézier. Key times are *source* ms, so trim/split/speed keep animation attached.
- Same transform/effect pipeline for preview and export (Media3 `MatrixTransformation` + `ShaderFx`), so animation renders identically in both by construction.
- Dart `keyframes.dart`, 22 motion presets (`motion_presets.dart`), `KeyframePanel` (property chips, diamond strip, prev/next/add/remove, auto-key, copy/paste track, easing chips, Bézier editor, presets + intensity), canvas drag writes keys when a property is animated.
- Reordering/removing/duplicating an effect carries its animation tracks.

**Verified**
- Kotlin unit tests (`KeyTracksTest`), Dart tests (`keyframes_test`, 3 panel tests incl. 320dp layout, single undo step per edit).
- Emulator: a clip with x/rotation/opacity/scale tracks plays animated in the real preview (first frame dim + left + upright, later frames bright + right + rotated 45 degrees).

**Not verified / not built**
- Exported MP4 was not compared to the preview.
- Curve editor is per-key easing + one Bézier handle pair, not a full graph editor with multi-key handles.
- No audio keyframes (volume/pan) yet; no keyframes for grade, crop, or text properties; no motion paths.
- Bézier handle dragging, auto-key and canvas-drag-to-key were only covered by widget tests, not driven by hand on a device.

## Built: audio engine (phase 6, first slice)

**What exists**
- Native `AudioFx.kt`: one DSP stage per source with high/low-pass, 4-band EQ (120 Hz shelf, 450 Hz and 2.5 kHz peaks, 8 kHz shelf), noise gate, compressor, limiter, chorus, echo, reverb, equal-power pan (mono becomes stereo when panned), plus volume/pan keyframes. Pitch (-12..+12 semitones, duration unchanged) uses Media3's Sonic processor.
- It runs on the video clip's own audio, on music and voice clips, and on the **master bus** (final mix). Preview and export build the same chain.
- Audio fades have 4 shapes (linear, equal power, slow start, S-curve); equal power keeps loudness steady across a crossfade.
- Live meters (video / music / voice / master) in the Mixer: a pass-through tap that reports peaks while previewing. Not added at export.
- UI: "Clip audio" dock button for video clips (Effects, Automation); Music/Voice panel now has Levels / Effects / Automation; Mixer has meters and "Master effects"; 15 presets (clean voice, podcast, radio, telephone, deep/high voice, bass boost, bright, warm, muffled, loud and safe, small room, big hall, echo, chorus).
- Project JSON: `afx` on clips and audio clips, `anim.volume/pan` keys, `fadeCurve`, `masterAudio`. All omitted when default; schema stays 15.

**Verified**
- 13 Kotlin DSP tests (EQ band gain, high-pass, compressor ratio, limiter ceiling, gate, pan law, mono-to-stereo, echo and reverb tails, keyframes by source time, pitch, validation, fade curves) and Dart model/panel/320dp tests, including a check that Dart parameter keys and ranges match the native file.
- Real exports from the emulator, analysed with FFT/levels: a 440 Hz clip with +12 semitones came out at 880 Hz; a volume ramp 0 to 1 rose linearly; a music clip panned hard right appeared only in the right channel with the expected +3 dB pan gain; a clip compressor (8:1, -20 dB) cut a 0.8 peak to 0.149 as calculated; a master limiter held the final mix to -11.9 dBFS against a -12 dB ceiling.
- Found and fixed a crash only the real player showed: the graph can flush a processor before its format is set.

**Not verified / not built**
- EQ, gate, chorus, echo and reverb are covered by unit tests but were not measured in an exported file; the meters were checked in widget tests, not watched live on the device.
- Reverse audio (needs reversed video too), noise *removal* (the gate only mutes quiet parts), de-esser, per-track ducking presets beyond the existing music ducking, stereo widening, loudness (LUFS) normalisation, audio-only export, and keyframes for effect settings are not built.
- Meters show the signal slightly ahead of what you hear (the player buffers audio).
- Pan and pitch are per source; the master bus offers neither.

## Built: export options (phase 10, first slice)

**What exists**
- Resolutions 720p / 1080p / 1440p / 4K, codec H.264 or H.265, custom bitrate (1-120 Mbps, or automatic), and the existing frame-rate limit.
- `ExportSupport.kt` asks the phone's real encoders what they can do. The export sheet greys out sizes and formats this phone cannot encode, moves a too-high choice down, and the native export refuses an impossible combination with a plain message instead of failing mid-way.
- H.265 asks for about 65% of the H.264 bitrate at the same quality setting.

**Verified**
- Kotlin and Dart tests for sizes (4K 3840x2160, feed 2160x2700), bitrate maths, validation and the sheet's greying-out and fallback.
- On the emulator: the sheet reports H.264 up to 1080p and no H.265, 1440p or 4K (greyed out), and a 720x900 H.264 export of the full 8-clip project still completes (checked with ffmpeg: h264, 30 fps, AAC).

**Not verified**
- H.265, 1440p and 4K encodes have never run: this emulator has no encoder for them. The code path is the same Transformer call with a different MIME type and size, but treat it as untested until it runs on a real phone.
- HDR (10-bit) output, audio-only export, range export and subtitle-file export are not built.

## Built: masks and green screen (phase 9, first slice)

**What exists**
- **Shape masks** on any video clip and on the overlay layer: rectangle, ellipse, gradient (one soft edge), band. Position, size, angle, soft edge, strength and invert. On a video clip every mask property can be keyframed (Mask X/Y/width/height/angle/soft edge appear in Keyframes once a mask is on).
- **Chroma key (green / blue screen)** on any video clip and the overlay layer: key colour (green, blue, or any hue), range, soft edge, tint removal.
- New GPU pass type (`ParamFx`, eight free floats per frame) so effects are no longer limited to "amount + one setting". Key then mask run last in a clip's chain.
- UI: "Mask" and "Green screen" dock buttons for video clips; "Green screen" and "Mask" tabs in the Overlay panel. Nothing is written to the project when off.

**Verified**
- Kotlin tests (parsing, ranges, shader source sanity) and Dart tests (round trip, names/ranges equal to native, keyframe props, panel edits as one undo step, 320dp layout).
- Emulator, real preview: a green-screen overlay with the green removed shows the main clip through it; an overlay ellipse mask gives a soft rounded cut; a main-track mask turns the outside black. A first render showed darkened mask edges on the overlay; that was colour premultiplied twice, fixed (overlay layers now pass straight colour) and re-checked.
- Found by testing, not by tests: the overlay JSON must carry a complete animation block or the project is rejected and restored from backup.

**Not verified / not built**
- Not compared in an exported file; preview and export use the same effect chain, so they should match.
- Overlay chroma key is fixed for the whole layer. (The overlay mask can be keyframed since 2027-01-01: see "Overlay mask keyframes".)
- **Blend modes are blocked**: Media3's compositor only offers alpha, scale, anchor and rotation per layer, with no per-layer blend equation or access to the layer below. Multiply/screen/overlay need a custom compositor and are not offered in the UI.
- Not built: polygon / Bezier mask paths, mask tracking, motion tracking, eyedropper for the key colour (use the colour slider), garbage mattes, edge erode/shrink.

## Built: colour qualifier and stepped speed ramps

**Colour qualifier ("Pick colour" in the clip dock)** — selects a hue range (hue, width, softness, saturation floor) and shifts hue / scales saturation / lifts luminance inside it only. Runs as a GLSL effect after the grade, so preview and export match by construction.
- Verified: unit tests (`QualifierTest`, `composite_test.dart`); on the emulator a colour-bar clip with hue 120 / shift 150 turned only the green bar purple while the other bars stayed untouched.
- Not built: "show matte" view, luma range, keyframing of the qualifier, qualifier on overlay layers.
- Not compared frame-by-frame against an exported file.

**Speed ramps (Speed panel → "Speed ramps")** — Slow moment, Speed up, Slow down, Pulse. These are *stepped*: the clip is split into constant-speed pieces (0.5x / 1x / 1.5x / 2x, minimum piece 300 ms) in one undo step.
- Verified: `speed_ramp_test.dart` (split maths, undo, transitions moved to the last piece, refuses non-video / too-short clips).
- Not verified on device. A smooth, continuously varying ramp needs a variable-speed refactor of clip timing, titles and captions and is not built.

**Test hygiene note:** the emulator's test project lost most of its original media during this session; the clips were regenerated as synthetic stand-ins (same size and duration), so earlier screenshots of that project will not match exactly.

## Built: scopes (phase 5)

Waveform, RGB parade, vectorscope (with a skin-tone line) and histogram, as a "Scopes" tab in the Grade panel. A pass-through GL tap (`ScopeTap`) at the end of the *preview* effect chain reads the frame into a 128-wide buffer only while the panel is polling, so nothing runs when the tab is closed and export is untouched.
- Verified: Kotlin `ScopesTest` (6), `scopes_test.dart` (3); on the emulator the waveform and vectorscope showed real frame data.
- Not verified on device: the RGB parade and histogram views (widget-tested only). Scopes read the *preview* frame, not an exported file, and are 8-bit SDR only.

## Built: typography v2 (phase 8)

Imported fonts (.ttf/.otf copied into app storage; only files inside app data load), gradient fill with angle, a second outer outline, glow, background-box colour, and 12 title templates (a template keeps your words, timing, position and imported font).
- Verified: Kotlin/Dart round-trip and panel tests; on the emulator an imported Impact font with a gold gradient, white outer outline, dark outline and pink glow rendered unclipped, and the same look was confirmed in an exported 1080×1350 MP4. A clipping bug (glow/outer outline cut at the bitmap edge) was found on device and fixed with a padded span.
- Not built: variable-font axes, font-licence checks (the user is responsible for fonts they import). (Per-letter styling and curved text: see "Letter styles and curved text" below.)

## Built: slip, roll and slide (phase 2)

Trim panel tabs Trim / Slip / Roll / Slide. Slip moves the source window without moving the clip; Roll moves the cut between two clips; Slide moves a clip and takes time from its neighbours. Minimum piece 300 ms; limits account for transitions so the total length never silently changes.
- Verified: unit and widget tests (`retime_markers_test.dart`).
- **Not exercised by hand on the emulator.** Only for clips at the same speed.

## Built: markers (phase 2)

Flags on the timeline ruler: tap the flag button to drop one at the playhead, long-press for the list (rename, recolour, jump, delete). Max 200, stored in the project.
- Verified: flags drawn on the ruler on the emulator; the sheet is widget-tested only.

## Built: adjustment layers (phase 5)

A time-ranged look that sits over every clip and the overlay but under titles and the logo ("Adjust layer" in the dock). Six presets (Warm glow, Cool night, Faded, Punchy, Noir, Dream), with fade in/out, up to 20 layers.
- Verified: Kotlin `AdjustmentsTest` (6), `adjustment_test.dart` (6); on the emulator a Noir + vignette layer greyed the footage under a coloured title and logo, in the preview **and in an exported MP4**.
- Not verified: the layer sheet on device (widget-tested). Not built: layer keyframes, blend modes, masks on adjustment layers.

## Built: relink missing media (phase 1)

When a source file is gone, an amber banner offers Relink; export is disabled until resolved. The replacement keeps the old asset id so every clip, title and keyframe still points at it; stills keep their hold time, and a replacement that is too short is refused.
- Verified end to end on the emulator through the real Android photo picker (banner → pick → "Linked" → preview plays → banner gone), plus `relink_test.dart` (5).

## Built: audio-only export (phase 10)

Export sheet → **Audio only** saves an **M4A (AAC 128 kbps)** of the full mix to `Music/Piko` (video clips with their sound on, music, voice-over, ducking, master chain). Picture settings are hidden because they do not apply. Clips with no audio track, stills and clips with the original sound off become silence, so the timeline stays aligned.
- The option is disabled, with a reason shown, when nothing in the project makes sound.
- Verified: Kotlin `ExportOptionsAudioTest` (3), `audio_export_test.dart` (5). **On the emulator** an audio-only export of the 8-clip project produced a 23.18 s M4A (project 23 s), AAC LC 44.1 kHz stereo 128 kbps, no video stream, with sound where clips carry audio and silence elsewhere (measured with ffmpeg). The disabled state was seen on device with a still-only project.
- Not verified: the Share-audio intent on a real phone, and the "no audio track anywhere" native error message (the UI normally blocks it, and a clip with no audio is probed natively and skipped).
- Not built: MP3 output (Android has no MP3 encoder; it would mean bundling LAME). Stems: built 2027-01-02, see "Stems export" below.

## Built: range export and WAV output (phase 10)

- **Range export**: Export sheet → Range → *Part of it* shows a two-handle slider (minimum 500 ms). Video is rendered in full, then the chosen span is cut out by a second Transformer pass; audio-only does the same. The sheet remembers the chosen range, and the quality preset chips keep it (this was a bug found on device: choosing a preset used to reset the range).
- **WAV**: Audio only → Format → *WAV* decodes the mix to 16-bit PCM and writes a RIFF/WAVE file to `Music/Piko`.
- Verified on the emulator: a 3.3 s → 7.7 s video range of an 11 s project exported as 4.43 s of correct content (starts in clip 2, passes through the iris and clock wipes; checked with ffmpeg). A ranged WAV export produced a valid file: PCM s16le, 44.1 kHz mono, 4.39 s, non-silent. Kotlin `ExportOptionsAudioTest`/`ExportOptionsRangeTest` (5), `WavExportTest` (4); Flutter `audio_export_test.dart` (11 incl. range, format and preset-keeps-range).
- Known quirks: the ranged MP4 is stored 900×720 with a −90° rotation tag (players show it upright 720×900; the whole-project export carries no tag). The WAV size estimate assumes stereo, so a mono mix is about half the estimate. Not verified: a ranged *audio-only M4A* on device (same code path as WAV's range, unit-tested only), and a ranged export of a project with a transition that straddles the cut points.

## Built: shader transitions (phase 3)

Nine new transition kinds, drawn by a per-clip GL shader that runs on each lane before compositing: **Wipe** and **Blinds** (four directions), **Iris**, **Clock wipe**, **Blur**, **RGB split**, **Ripple**, **Swirl**, **Light leak**. They share the existing duration, easing and intensity settings, appear under new *Wipes* and *Distort* categories, and use the same code for preview and export.
- Verified on the emulator by exporting and inspecting frames at 25/50/75 % of each join: wipe, iris, clock wipe and blinds (`wipes` project); blur, RGB split, ripple and swirl (`fx1`); light leak and wipe right/up/down (`fx2`). Wipe direction semantics checked (right enters from the left, up from the bottom, down from the top). A wipe was also seen in the live preview. Kotlin `TransitionShadersTest` (9), `TransitionFxTest`; Flutter `transition_kinds_test.dart`.
- Not verified on device: the preview of the other eight kinds (only the export was inspected), wipe left, blinds in every direction, and how each looks on real camera footage.

## Built: HSL curves (phase 5)

Grade → **HSL** tab with four curves: Hue vs Sat, Hue vs Hue, Hue vs Lum, Lum vs Sat. They are baked into the same 33³ LUT as the other grade controls, so preview and export match.
- Verified on the emulator through an export of a colour-bar clip: Hue vs Sat desaturated only the green bar; Hue vs Hue moved red towards orange; Lum vs Sat at zero turned the frame grey. Kotlin `HslCurvesTest` (9); Flutter `hsl_curves_test.dart` (3).
- Not verified: the HSL tab's touch editing on device (widget-tested only), and the look on real footage.

## Built: multi-track timeline (2026-12-26)
- **Video tracks:** V1 is the main track (magnetic, gapless, transitions, grade/FX/speed/titles). Above it, up to four overlay tracks V2..V5 (24 layers total) hold free-placed clips; a higher track draws on top. Importing an overlay always adds a new layer.
- **Audio tracks:** the music lane and the voice lane each hold up to four rows (A1.. labelled continuously, voice rows blue). Overlapping sounds sit on separate rows.
- **Moving:** drag a clip sideways to slide it on its track; press and hold (~0.5 s) to lift it, then carry it to any track (including a "New track" row at the top/bottom) and any time. Audio clips can cross between the music and voice lanes. Snap line to 0, the playhead, project end, main-clip edges and neighbours. The tracks scroll while a carried clip is held at the top or bottom edge. A clip never overlaps another on its track: it slides to the nearest free spot or the move is refused with a message.
- **Cutting:** Split (at the playhead, >=100 ms from each edge), Duplicate, Replace and Delete for overlay layers and sounds; edge handles trim. Empty tracks compact.
- **Project JSON:** schema 16 (`overlays` list with `id` + `track`; audio `track`). Schema 13-15 files load (the single `overlay` and overlapping sounds are migrated).
- **Native:** one compositor input per overlay row (overlaps are auto-packed onto extra rows); preview and export share it.
- **Verified on the emulator:** timeline rows; export frames of three layers over V1 (draw order, gaps, same-track sequencing); lifting an overlay to a new track; splitting a layer; lifting a music clip into the voice lane; audio export with overlapping tracks (level rises where two music tracks overlap).
- **Limits:** V1 cannot be dragged onto or off an overlay track; overlay layers have only the overlay feature set (position, size, opacity, animation, mask, key, volume), not grade/FX/speed; project length is still set by V1, so layers and sounds past the end are clipped; four tracks per lane. Not verified on device: duplicate/delete of a layer, dragging to V4/V5 creation, smooth playback with many layers (emulator), undo after a lift (controller-tested only).

## Built: performance pass (2026-12-26)
- **Playback no longer rebuilds the editor.** The native side reports the position every 150 ms; each report used to rebuild the whole editor screen and every timeline tile. The playhead now lives in a `ValueNotifier`: only the timecode, the playhead line and the audio panel listen, and the timeline follows it by scrolling. Widget benchmark (`test/playback_perf_test.dart`, 16 overlay layers + 6 sound rows): 80 ticks took about 2.7-4.4 s the old way and 0.23-0.6 s now (7-12x less work per tick). Test-VM timings, not phone timings.
- **Track rows are their own paint layer**, so a moving playhead or snap line does not repaint every tile. Horizontal scrolling no longer rebuilds the timeline per frame: waveforms get a 320 px margin and the timeline rebuilds only once the view has moved half of it (and only when sounds exist).
- **Timeline thumbnails are decoded at tile size** (160 px high instead of the stored 480 px), so a project with many clips holds far less bitmap memory.
- **Preview quality follows the phone** (`DeviceProfile` in `export_options.dart`, native `deviceProfile`): a low-RAM phone, or a modest one (<192 MB app memory class or <=4 cores) with two videos playing together, or any phone with four or more videos at once, previews at the smaller "Fast" size. The user's own choice in the ratio menu always wins. Modest phones also get a 48 MB image cache. Export is untouched and already offers only resolutions the phone's encoders support (`ExportSupport`).
- **Not measured:** real-phone frame times. The emulator has no GPU and its frame stats are not representative, so there is no on-device before/after number. A profile build on a mid-range phone is the right next check.
- Known remaining costs: every edit reloads the whole preview composition (decoders are re-prepared), and dragging a clip rebuilds the timeline on each move.

## Blocked / not built (honest list, updated 2027-01-01)

Since this list was first written, speech-to-text (Vosk), reverse, preview copies (proxies), grouped (compound) clips, smooth speed curves, audio-only export and motion tracking (position, then size and turn, for stickers, layers, masks and text) were built; see their sections below. Still not built:
- **MP3 output** (no Android MP3 encoder; needs a bundled LAME build; M4A and WAV exist).
- **Blend modes** (the Media3 compositor has no per-layer blend equation).
- **Colour nodes, colour management / HDR output** (HDR cannot be checked on this emulator).
- **Unverified on this emulator**: H.265, 1440p and 4K encodes; EQ / gate / chorus / echo / reverb audio effects (unit-tested only); the Curves / Light / LUT grade tabs; the speed-ramp UI.

## Test status at the end of this pass (2026-12-26)
- `flutter analyze lib test`: no issues.
- `flutter test --concurrency 1`: 333 tests, all passing (301 before the multi-track work plus 27 in `multi_track_test.dart`). The first full run after range/WAV/transitions/HSL had 3 failures in `transition_kinds_test.dart` (they still expected 16 kinds and three directional ones, and a tap landed off-screen in the taller sheet); the expectations were updated and the whole suite re-run green.
- Kotlin `:app:testDebugUnitTest`: 227 tests, 0 failures, 0 errors (results in `Piko/build/app/test-results/`).
- The installed APK contains everything above, including the preset-keeps-range fix.

## Built: Extract audio (2026-12-30, audio studio batch 1 of 5)

- Clip dock → **Extract audio** (video clips only): the clip's whole audio track is copied losslessly (no re-encode, `AudioExtractor.kt`, MediaExtractor + MediaMuxer, AAC/AMR) into a project-owned M4A. It becomes a music clip under the clip (same source range, same timeline start, picks a free row) and the clip is **muted**. The clip's audio effects move with the sound. One undo step. The button turns into **Restore sound**, which only clears the flag.
- New `TimelineClip.muted` (JSON `muted: true`, omitted when off; schema stays 16). Native preview/export honour it (`setRemoveAudio`, audio-only export treats it as silence).
- Refused with a reason: stills, retimed clips (speed ≠ 1x), already-silent clips, a full music lane, a clip with no audio track.
- Tests: `test/extract_audio_test.dart` (7). Full suite 380 passing. Kotlin compiles; the APK is installed on the phone.
- **Not verified on a device**: the native extraction itself (MediaExtractor/MediaMuxer cannot run in the JVM tests), a clip whose sound is Opus/MP3 (refused with a message), the exported mix of an extracted clip. Volume/pan keyframes on the clip are not moved to the new sound.
- Remaining audio-studio batch: voice changer, sound-effects library, noise reduction, speech-to-text captions.

## Built: voice changer + sound-effects library (2026-12-30, audio studio batch 2-3 of 5)

- **Voice changer**: new preset group in the audio Effects panel (Presets tab) for music, voice and video-clip audio: Chipmunk, Helium, Child, Giant, Demon, Robot, Alien, Ghost, Megaphone, Underwater. Built only from the existing chain (pitch, EQ, chorus, echo, reverb, compressor, filters), so no native change. Every value is inside the native ranges. Plain settings, editable afterwards.
- **Sound effects library**: Add sound -> **Sound effects**. 47 bundled sounds in 5 categories (Whoosh, Impact, Pop & UI, Funny, Ambience), 692 KB total, preview button per sound (native `MediaPlayer`, separate from the timeline player), **Add** puts it on a music row at the playhead and the sheet stays open to add more. Imported like any audio file (project-owned copy, waveform, trim, fades, effects).
- Sounds are **synthesised from scratch** (`scripts/make_sound_effects.py`: noise, oscillators, envelopes), loudness-matched; `assets/sounds/LICENSE.txt` explains there is nothing to attribute. They are synthetic, not recordings: good for whooshes, hits, UI and cartoon sounds, less convincing for ambience (rain, applause, crowd).
- Tests: `sound_library_test.dart` (6: catalog vs files, AAC headers, size, sheet categories/add/error/preview) and 2 voice-changer cases in `audio_fx_test.dart`. Full suite 388 passing, analyze clean, APK installed.
- **Not verified on a device**: what the voices and sounds actually sound like, the native preview player, adding a sound from the sheet. Library sounds land on a music row, so ducking lowers them under voice-over.
- Remaining audio-studio batch: noise reduction, speech-to-text captions.

## Built: noise reduction + hum remover (2026-12-30, audio studio batch 4 of 5)

- **Noise reduction** (`SpectralDenoiser.kt`): streaming spectral denoiser, 1024-point FFT frames, 50% overlap, sqrt-Hann windows. It tracks the noise floor of every frequency bin itself (no noise sample to record), then applies a Wiener-style gain smoothed over time and frequency. One **Strength** slider (0..1: noise pushed down 6 to 30 dB). Runs first in the chain, before pitch/EQ/compression. Works on a video clip's own audio, music, voice and the master bus. Output length is exactly the input length (delay is one hop and is flushed at the end).
- **Hum remover**: narrow cuts at the mains frequency (40-70 Hz, default 50) and its first 3 harmonics, depth 0-40 dB.
- UI: audio Effects panel -> new **Clean-up** tab (both effects) and a **Fix audio** preset group: Reduce noise, Heavy noise, Hum 50 Hz, Hum 60 Hz, Wind rumble.
- Kotlin tests (10 in `SpectralDenoiserTest`): steady noise >= 15 dB down at strength .8; strength .1 vs .9 differ by >= 8 dB; speech-like tone bursts keep their level within 2 dB while the gaps between them drop >= 10 dB; a loud burst after a quiet floor passes within 1.5 dB; exact output length for 1..44137 frames mono and stereo; silence stays silent; 16-bit and float agree; flush restarts cleanly; hum notch removes 50 Hz >= 20 dB and leaves 1 kHz within 0.5 dB. Flutter: panel and preset tests. Totals: 390 Flutter, 240 Kotlin, all passing.
- **Known limits**: it assumes noise is steady and the clip has pauses. A tone that never stops (sustained note, constant music) is treated as noise and fades, and speech right from the first frame with no pause can be over-suppressed until the first gap. Use low strength on music. Synthetic noise only; **not listened to on real recordings or run on a device**.
- Remaining: speech-to-text captions (needs a recogniser decision).

## Built: Reverse clip + Replace media (2026-12-30, video gaps batch 1)

- **Reverse** (clip tools -> Reverse, video clips at normal speed, used part up to 60 s): renders a reversed copy of the part of the clip that is used, picture and sound, and moves the clip onto it. Same place, length, look and effects; one undo step. Reverse again to play it forwards (the copy's name toggles "(reversed)"). Trims cannot reach footage outside the reversed part. Keyframes are mirrored (times flip, ease-in/out and Bezier handles flip with them).
  - How: `ClipReverser.kt` re-encodes the used part with **every frame a key frame** (Media3 Transformer, H.264, `iFrameInterval 0`, size capped at 1920 on the long edge, bitrate ~0.3 bit/px/frame), then `MediaExtractor` seeks each frame and `MediaMuxer` writes them in the opposite order with mirrored times, no decoding. `AudioReverser.kt` decodes the used sound to 16-bit PCM, reverses whole sample frames (`PcmReverse.kt`) and re-encodes AAC. Rotation metadata is kept. If the device's encoder does not make an all-key-frame copy the reverse stops with a clear message.
  - Verified on the emulator (API 35): a 3 s clip reversed in 6.4 s; all 90 frames are key frames; every frame matches an independent ffmpeg reverse (PSNR 46 to 48 dB); the tone falls 2020 to 620 Hz and correlates 0.99999 with the reference; a rotated phone-style clip keeps its orientation (43 dB); a 4K clip is scaled to 1080p; an audio-only reverse works. Then through the real app UI: Tools -> Reverse showed the busy bar and the first frame became the old last frame (timestamp 00:00:03.967, frame 119).
  - **Known limits**: the reversed sound is about 46 ms late against the picture on the emulator's AAC encoder (encoder start-up delay, no edit list from MediaMuxer); other devices may differ. Long clips make a large all-key-frame file (a minute of 1080p is roughly 150 MB) until the project is cleaned up. Speed-changed clips, photos and clips over 60 s are refused with a reason. Not run on the real phone yet.
  - Debug-only helper: `ReverseInstrumentation` (debug source set) runs `ClipReverser` in the app process: copy a file into the app cache with `run-as`, then `adb shell am instrument -w -e in a.mp4 -e out b.mp4 -e start 0 -e end 3000 app.piko.piko/.ReverseInstrumentation` (add `-e audio 1` for sound only).
- **Replace** (clip tools -> Replace, video or photo clips): pick a new video or photo (same kind) and it takes the clip's slot. The clip keeps its place, look, effects, speed and the cuts around it; it starts at the beginning of the new footage and is as long as before, or as long as the new footage if shorter. Keyframes move with the clip start (`ClipAnim.shifted`). One undo step. Verified through the real photo picker on the emulator (new footage shown in the preview, clip stays 4.0 s).
- Tests: `ClipReverserTest` (10 Kotlin: PCM reverse, float conversion, window trimming, size/bitrate), `reverse_clip_test.dart` (10), `replace_media_test.dart` (10). Totals: 410 Flutter, 250 Kotlin, analyze clean.
- Remaining from the brief: smooth speed curves / slow motion, speech-to-text captions (needs a recogniser decision), AI tools, blend modes.

## Built: Smooth speed curves (2026-12-30, video gaps batch 2)

A clip can now carry a speed *curve* instead of one fixed speed (Speed tool -> "Speed curve" row: Custom, Hero time, Bullet, Montage, Flash in/out, Speed up, Slow down, Pulse). Drag points on the graph (log speed axis, 0.1x-8x), tap to add, Delete point, Smooth/Straight, Remove curve.

- Model: `SpeedCurve` (`lib/domain/speed_curve.dart`, `SpeedCurve.kt`). Points are `(source ms, speed)`, max 24, min gap 40 ms. Keyed to **source** time, so trim/split/duplicate need no special handling. A curve and a fixed speed are mutually exclusive (project validation rejects both).
- Evaluated on a fixed 20 ms source grid (each step plays at the curve value at its midpoint, smoothstep between points). Dart and Kotlin use plain arithmetic and agree exactly (golden numbers asserted in both test suites).
- Export/preview: Media3 `SpeedProvider` via `EditedMediaItem.setSpeed(SpeedParameters(provider, true))`. Its time base is **relative to the clipped item's start** (measured with the debug `SpeedProbeInstrumentation`). Every time-dependent piece (keyframes, titles, audio fx, cuts) goes through the `ClipTime` interface.
- Checked on the emulator through the real UI: Hero time on a 6.02 s clip -> app says 11.63 s, exported file 11.61 s. 11 sampled output frames all matched the expected source frame within 0 frames (PSNR ~34 dB after scaling); audio stayed at 440 Hz even at 0.2x.
- Limits: audio at curve speeds is Sonic on 20 ms steps (mild pitch wobble possible on real music); Reverse, Extract audio, Move to layer, Slip/Roll/Slide and Beat-sync refuse or skip curve clips; images can't have a curve; the tool search label is "Speed" (searching "Curve" finds nothing). Not run on the real phone.
- Tests: Flutter 436, Kotlin 265, all green.

## Built: Keyframe graph editor (2026-12-30)

The Keyframes tool (and Audio automation: volume/pan) now has a DaVinci-style value-over-time graph (`lib/ui/key_graph.dart`), directly under the property chips. It replaces "move the playhead and nudge a slider" as the main way to edit.

- The graph shows the selected property's curve across the clip, value labels on the left, time at the bottom, the playhead, and a dashed line at the property's resting value. The value axis fits the keys with some air (`keyGraphView`) and is frozen while you drag.
- Drag a point: time and value change together (it cannot cross its neighbours, stays inside the property's range). Tap a point: select it and put the playhead on it. Tap empty graph: move the playhead. Press and hold: add a point on the curve (the curve does not change shape). The selected point shows a bubble with its value and time.
- Custom easing: with "Custom" chosen, the two Bezier handles appear on the graph at the selected key's segment and can be dragged (replaces the old small Bezier box).
- Touching a point or handle claims the touch, so the panel doesn't scroll while you drag. Touching empty graph still scrolls the panel.
- The old diamond strip, prev/next/add/remove buttons, auto-key, copy/paste and easing chips are still there.
- Tests: `test/key_graph_test.dart` (7: view fit, tap, drag, clamping, hold-to-add, handle drag, no scroll while dragging). Flutter total 443. Checked on the emulator with real touch input (add points, drag one, preview follows). Not run on the phone.
- Not built: multi-select / box select, zoom and pan of the graph, showing several properties on one graph, per-point handle tangents for non-Bezier eases.

## Built: Auto captions / speech-to-text (2026-12-30)

Captions sheet -> **Auto captions**. Pick a language, tick the sound to listen to (video sound, voiceover, music/audio tracks), optionally drop filler words ("um", "uh"; English), and Piko writes the words as caption lines. Replace the current captions or only fill the gaps between them. One undo step.

- Engine: offline Vosk (`com.alphacephei:vosk-android:0.3.47`, Apache 2.0), small models. **Recognition runs on the phone; no audio leaves it.** 14 languages (English US/India, Hindi, Spanish, French, German, Portuguese, Italian, Russian, Turkish, Dutch, Japanese, Korean, Chinese), 31-87 MB each.
- Language packs are downloaded once, on a tap, from alphacephei.com, checked against a pinned MD5 and unpacked into app storage (`filesDir/stt/<id>`). This adds the **INTERNET permission** (used only for that download).
- Pipeline: `SpeechDecoder` streams the used part of a clip (MediaCodec) -> `SpeechResampler` (any rate/channels -> 16 kHz mono) -> `SpeechTranscriber` (Vosk, word timestamps) -> raw JSON to Dart -> `parseSpeechResults` -> `groupWords` (new line on a pause, at ~34 characters or 3.5 s; avoids ending a line on "a/the/to"; sentence case) -> `mergeLines` -> captions. Source time maps to the timeline through the clip's start and speed (`captionJobs`).
- Tests: Kotlin 12 new (resampler, model registry/unzip safety), Dart 20 (`auto_captions_test.dart`: parsing, grouping, mapping with speed, generation, cancel, gap-filling, undo, the sheet with a fake engine). Totals: Flutter 463, Kotlin 277.
- Checked on the emulator in the real app: downloaded the English pack in the app (progress, MD5, unpack), generated captions from a 12.8 s clip with synthesised speech. 7 lines came out; word starts matched the audio onsets within ~0.1 s ("Welcome" 1.9 vs 1.96, "Today" 4.0 vs 4.02, "Thanks" 11.0 vs 11.02). The small model misheard "effects and" as "affects vex and".
- Limits: the small models are noticeably less accurate than cloud ones (accents, noise, music under speech); no punctuation or speaker labels; no translation / bilingual captions; line-level timing only (no karaoke word highlight yet; word times are available in the recogniser output); the whole clip is not split if two sources speak over each other (the later line is trimmed). Not run on the real phone.

## Built: Caption looks + word effects (2026-12-30)
- 11 caption **looks** (classic, creator, spotlight, pop, build, highlighter, neon, podcast, minimal, documentary, cinematic) in `lib/domain/caption_styles.dart`; a look sets size/colour/box/stroke/glow/mode but keeps the user's chosen height.
- **Word effects** (`CaptionMode`): karaoke (spoken words light up), spotlight (current word), build (words appear one by one), pop (one word at a time). Plus a highlight colour.
- Auto captions now keep a time for every word (`Caption.words`, only when a line is kept whole); typed captions spread words by length. Same rule in Dart (`timedWords`) and Kotlin (`CaptionPlan`).
- Kotlin `CaptionPlan` expands one caption into per-word title windows; `PikoVisuals` colours words (`WordMark`). Coloured pieces pad only the line's outer ends so words stay evenly spaced.
- Old projects load unchanged (new keys only written when not default).
- Tests: `test/caption_styles_test.dart` (12), `CaptionPlanTest` (11). Totals: 475 Flutter, 284 Kotlin, all passing.
- Checked on the emulator: Creator look on the auto captions, words light up in time, spacing even.
- Not done: a gradient fill breaks across coloured pieces; translation/bilingual captions.

## Built: Stickers (2026-12-31)
- Dock → **Stickers**. Add tab: 10 shelves (Faces, Hearts, Hands, Party, Nature, Food, Travel, Signs, Shapes, Arrows, Words) of emoji, symbols and word labels (WOW!, NEW, SALE...). Edit tab: pick a sticker, then Size, Turn, Starts, Length, entrance animation (None/Pop/Bounce/Fade/Rise), colour (symbols and words only), Duplicate, Delete. Done/Cancel = one undo step.
- On the preview: drag to move, pinch to resize, twist to turn (outline shows while editing; applied on release).
- Model: `Sticker` in `lib/domain/stickers.dart`, `PikoProject.stickers` (max 30, JSON key only when non-empty, schema stays 17, old projects load unchanged). Controller: `addSticker/updateSticker/removeSticker/duplicateSticker`.
- Native: `StickerPlan.kt` turns stickers into title specs (centred, rotated, up to size 600) and deals overlapping ones into rows, one text layer per row, so any number can show at once. Same effect chain for preview and export. Emoji come from the phone's own emoji font.
- Tests: `test/stickers_test.dart` (13), `StickerPlanTest` (8). Totals: 488 Flutter, 293 Kotlin, all passing.
- Checked on the emulator: add, drag, turn 93 degrees; outline and drawn heart agree.
- Not done: stickers are not drawn on the timeline (edit them from the panel); no image/PNG stickers (overlays are video only); export of stickers not inspected frame by frame.

## Built: Text to speech (2026-12-31)
- Audio menu → "Text to speech": script, voice list, speed and pitch, Listen, and Add to timeline (renders a WAV with Android `TextToSpeech` and imports it as an audio asset). `SpeechSynth.kt`, `text_to_speech_sheet.dart`.
- **Not verified:** real speech. The emulator has no TTS engine, so only the "no voices installed" path was checked. Voice quality depends on the phone's engine.

## Limit: blend modes (2026-12-31)
- Not buildable. Media3 `media3-effect` 1.11.1 has no blend classes, so Multiply/Screen/etc. would need Media3's compositor replaced. Opacity and masks work as before.

## Built: 19 more fonts + 8 text templates (2026-12-31)
- 33 bundled fonts in total (all OFL/Apache, listed in `assets/fonts/LICENSES.txt`). New templates: retro, comic, ice, fire, film, sticker, bubble, bold.
- Checked on the emulator: the Font tab lists them and Bungee Shade renders. Not looked at on the phone.

## Built: Bilingual captions (2026-12-31)
- Each caption can have a second line (translation) in its own colour, imported from a second SRT or typed per caption. Matching is by best time overlap. Preview and export draw it below the caption (above it when there is no room).
- Not built: automatic translation (needs an online or ML Kit model). Import a translated SRT instead.

## Built: Photos and image overlays (2026-12-31)
- Media and Overlay now accept photos (JPG, PNG, WebP, HEIC, BMP; not GIF). A photo is a virtual 10 s still, added at 4 s and lengthened up to 10 s. PNG transparency is kept, so a PNG works as a logo or sticker layer. EXIF turn is applied. Photo layers hide the Sound tool; audio-only export skips rows of photos.
- Tests: `photos_test.dart` (5), Kotlin overlay `kind` test. Emulator: a half-transparent PNG imported as an overlay, appeared on V2 for 4 s and showed in the preview. Export also checked on the emulator (720p MP4, frames at 1 s and 6 s: the photo layer is drawn with its transparency and is gone after its 4 s; the bilingual caption's second line is in the export too). **Not checked:** HEIC, and any of this on the phone.

## Built: sticker timeline row + picture button + photo Ken Burns check (2026-12-31)
- Stickers now have a row on the timeline (smiley icon), one tile per sticker, packed into lanes so overlapping stickers sit one above the other. Tapping a tile opens the Stickers panel on that sticker and moves the playhead onto it. Trim/move on the row came later (see below).
- Stickers panel has "Your picture or PNG", which uses the same photo import as Overlay.
- Ken Burns (Motion → Camera) already worked by source time, so it applies to photo clips; `photos_test.dart` pins that.
- Checked on the emulator: row, lanes, tile tap → Edit mode, picture button visible. The picture button's file picker itself is the same path as the photo overlay check above.
- Reminder (existing behaviour, not new): edits made inside an open tool panel are written when you tap Done, so killing the app with a panel open loses that panel's edits.

## Built: Photo slideshow (2027-01-01)
- After importing two or more photos, a "Make a slideshow" prompt appears; selecting a photo clip also shows a Slideshow button. The sheet picks a transition (Dissolve, Soft, Through black, Push, Zoom, Blur), a speed (Quick 0.4 s / Smooth 0.8 s / Slow 1.2 s) and an optional slow zoom/pan per photo (Ken Burns, zoom out, zoom in, pan, cycling). One undo step. Runs again replace the old joins.
- Only photos that sit next to each other on the main track are changed; a video between them splits the run.
- Verified on the emulator: 3 PNGs imported together, Push + Smooth applied, 720p export is 23.20 s (12.8 + 3×4 − 2×0.8, as the model says) and a frame taken mid-transition shows one photo sliding out as the next slides in.
- Photos are fitted, not filled: a 4:3 photo in a 16:9 project has black bars. Use Transform to zoom to fill. A one-tap "Fill frame" is not built.

## Built: Fill frame (2027-01-01)
- Clip tools → "Fill frame": zooms the clip so it covers the whole frame (no black bars), tap again to go back to fit. Zoom is capped at the 3× the transform allows, so a very tall photo in a wide frame is only partly filled. Works for photos and videos, accounts for a turned clip.
- Fix that came with it: keyframed scale (slideshow Ken Burns, Motion presets) used to replace the clip's zoom. It now multiplies it (same result when zoom is 1), so Fill frame and a slow zoom work together. Native change in `PikoVisuals.kt`.
- Verified on the emulator: a 4:3 photo in a 16:9 project with the slideshow's slow zoom now fills the preview edge to edge. Not exported frame by frame after this change.

## Built: sticker trim/move on the timeline, Replace with a photo, more stickers and text looks, preview copies (2027-01-01)
- Sticker row: the selected tile has trim handles at both ends and its body drags to move it. Each drag is one undo step and stays inside the project; a sticker is at least 0.2 s long. Fix found on the emulator: a tile that changed lane mid-drag lost its drag (tiles are now keyed), with a test that fails without the fix.
- Overlay → Replace now takes a photo or a video. A photo keeps the layer's length; a video plays from its start for as long as it fits.
- Stickers: 5 new shelves (Animals, Sports, Creator, Seasons, Social words such as SUBSCRIBE / LINK IN BIO) and 10 more shapes, 275+ stickers, none on two shelves. Text: 8 more templates (Breaking, Headline, Wedding, Pastel, Word by word, Glitch, Minimal, Deep shadow), 28 in all.
- Preview copies (proxies): the 16:9/1:1 ratio menu under the preview → "Preview copies…". Makes a 720p H.264 copy (same length and timing, sound copied, a key frame every 0.5 s) of each video bigger than 720p that the project uses, in `<project>/proxies/<assetId>.mp4`. The preview plays the copies; export always reads the originals. With progress and Cancel; "Remove copies" deletes them. Nothing is saved in project.json (a copy is found by asset id). Native `ProxyMaker.kt`.
- Verified on the emulator (Fg project, three 1920x1080 clips): 3 copies made in about 90 s with the software encoder, 5.2 MB vs 11.6 MB, 1280x720, 10.20 s = original, 21 key frames vs 11, frames at 2.5 s and 7.3 s match the original at about 40 dB PSNR; while playing, the app holds the proxy file open, not the original. Sticker trim and move were tried by dragging on the emulator.
- Not checked: preview copies on the phone (how much smoother 4K becomes), Replace-with-photo through the real picker, the new stickers/templates drawn on the phone.

## Built: Group clips (compound clips) + steady paused preview (2027-01-01)
- Clip tools → "Group clips": the selected clip and the next ones (2 or more, picked with − / +) become one clip. The group is rendered once (H.264, the largest size up to 1080p the device can encode, higher quality) into `media/`, so it plays, cuts, speeds up and takes effects like any clip. The inner clips keep their effects, speed, titles and the transitions between them; joins into and out of the group are kept. One undo step. The render runs like an export, with progress and Cancel; if the project changes meanwhile the group is not applied.
- "Break apart" on a group brings the inner clips back exactly, including their transitions and the gap before the group. Changes made to the group itself (a cut, a speed change) are dropped then. Groups can be nested. Splitting a group, or replacing its media, turns the pieces into plain clips.
- Schema: optional `compound` on a clip (`clips`, `transitions`), written only for groups; the inner clips' media count as used, so they are never pruned. Project cleanup also deletes preview copies of removed media.
- Export can now keep its file in app storage instead of the gallery (`keepPath`); grouping uses this.
- Preview fix: when a panel, the keyboard or the progress bar resized a paused preview, the last picture stayed at the old size in a corner until the next seek. The preview surface now keeps one buffer size per shape and the system scales it (`PreviewBuffer.kt`); only a new aspect ratio gets a new buffer. A short moment of the old picture can still show while a new preview loads after an edit.
- Canvas panel text corrected: clips fit inside the canvas (Fill frame removes the bars), they are not centre-cropped.
- Verified on the emulator (Fg project): 2 clips grouped in about 25–40 s into a 1080x1080, 9.58 s clip (bee at 1 s, butterfly at 7 s, as in the originals); Break apart restored the 4.0 s + 5.5 s clips, from the dock button and from the tools search; the sheet no longer leaves the keyboard or the tools panel open. Preview stays correct after opening Effects / Clip tools, with the keyboard up, in full screen, after switching 1:1 ↔ 9:16 and after Fast preview.
- Tests: `compound_test.dart` (12: grouping rules, render project, exact restore, gaps, renamed ids, nesting, undo/redo, split, the sheet), `PreviewBufferTest.kt` (4). Totals: Flutter 555, Kotlin 306, analyzer clean.
- Tried and dropped: drawing the preview into a TextureView (fixed resizes but showed pictures one step late inside Flutter) and re-seeking after a resize (worked only sometimes).
- Not checked: grouping on the phone; a grouped project exported frame by frame beyond two frames; the preview change on the phone (the bug was seen on the emulator).
- Not built: MP3 export. Android has no MP3 encoder, so it would mean bundling a third-party encoder (LAME, LGPL) as native code; M4A (AAC) and WAV cover sound-only export.

## Built: Keyframes for text, stickers and overlay layers + the ◆ button (2027-01-01)

**What exists**
- Text (the clip title), stickers and overlay layers each have their own keyframes for **position, scale, rotation and opacity** (`keys` in their JSON, only written when non-empty; schema unchanged). Same easings, Bezier handles and graph as clip keyframes.
  - Text and overlay keys are in **source time** (like clip keys), so trims, splits, speed changes and moves keep them on the same footage. Reverse mirrors a title and its keys; Replace shifts them (both used to leave the title on the old source times, which could point past the new footage).
  - Sticker keys count from the sticker's start: moving it keeps its animation, trimming its start keeps each key at its moment on the timeline, Duplicate offsets the keyed path with the copy.
  - Overlay position keys are the layer's **centre** (-1..1); scale multiplies its width; rotation is new for overlays (they could not turn before).
- Native: `TitleSpec.keys` + a clock per item, evaluated in `PikoTitleOverlay.getOverlaySettings` (so preview and export share it); `VideoOverlaySpec.pose` applies keys before the enter/exit animation, and the compositor now passes rotation. `PropTracks.forItem` refuses any other property.
- UI:
  - **◆ button** under the preview (next to the ratio menu): with a clip, text, sticker or layer selected, one tap pins its position, size, turn and opacity at the playhead (filled when on a key; tapping again removes those keys). After that, dragging or pinching the item at another moment adds a key there; Piko animates between them. For a clip it opens Keyframes first (clips can only be dragged there).
  - **Keyframes tab** in Text, in Overlay, and a **Keyframes** mode in Stickers: the same graph editor as clips (`KeyframeEditor` on a `KeyTarget`; `KeyframePanel` for clips is now a thin wrapper).
  - Guides follow the animation: the sticker outline, overlay placing box and text box are drawn where the item is at the playhead, and a drag keys the properties that are animated (or all of them with Auto-key); others move the resting value as before (`item_keys.dart`).
  - In Transform, a clip whose position or size is keyed now gets keys when dragged (before, the drag changed an invisible resting value).

**Verified**
- `test/item_keys_test.dart` (13: JSON, validation, sticker trim/move/duplicate, drag-to-key incl. auto-key and turning past 180, text reverse, overlay split/evaluation/drag, the ◆ helper, the sticker panel's Keyframes mode). Kotlin: 6 new (overlay pose with keys, sticker clock, property refusal). Totals: Flutter 568, Kotlin 312, all passing; `dart analyze` clean.
- Emulator, real UI on the 1:1 Fg project: added a sticker, ◆ at 0.6 s, moved to 2.5 s and dragged it; at 1.5 s the sticker was drawn half-way and the outline sat on it; at 2.5 s it was at the dragged place and ◆ was filled. Text: ◆ at 2.5 s, dragged up at 3.6 s, at 3.0 s it was part-way up. The Text Keyframes tab and sticker Keyframes mode show the graph.

**Not verified / not built**
- Overlay-layer keys were not driven on the emulator (the test project has no layer); unit tests only. No exported file was compared (preview and export use the same overlay code).
- Not on the real phone.
- Still not built here: keyframes for each Grade control one by one (the grade as a whole fades with "Grade amount", and whole grades can be keyed as "Looks", both built 2027-01-02), for crop, for text size/colour/letters. Multi-select in the graph and adjustment-layer keys were built later; see below. (Adjust colour keyframes: see the next section.)

## Built: Adjust (colour) keyframes (2027-01-01)

- Brightness, contrast, saturation and warmth can be keyed on any video clip (`color.exposure/contrast/saturation/warmth`, same ranges as the sliders). They appear in Keyframes with the clip's values at rest, and **Adjust has a ◆ beside the slider**: tap it to key that setting at the playhead; once keyed, the slider edits the key under the playhead (the chip shows a diamond and a hint says so). Reset in Adjust also clears these keys.
- Native: while any colour setting is keyed, the clip's fixed Media3 RgbAdjustment/Contrast/HslAdjustment are replaced by one `ParamFx` pass (`ShaderLib.COLOR_ADJUST`) fed per frame, using the same maths (channel gains then clamp, Media3's contrast factor (1+c)/(1.0001-c), saturation added in HSL). Unkeyed clips keep the old path unchanged. Springy easings are clamped to the valid range instead of failing (same for keyed scale/opacity of items).
- Tests: Kotlin 3 (keyed values and uniforms, overshoot clamping, range refusal; total 315), Dart 3 (ranges equal to native, Keyframes props/rest write, Adjust ◆ add/edit/remove). Full Flutter suite re-run (see commit).
- Emulator, real UI: ◆ at 0.3 s, slider to -75 at 2.9 s; preview read about -3 at 0.9 s (normal picture), -48 at 1.7 s (darker), -75 at 2.9 s (dark). The new shader compiled on the emulator GPU (no GL errors in logcat).
- Not checked: that a keyed value looks pixel-identical to the same static value (same formulas, not compared numerically); not on the phone; the Grade panel itself is keyable only as a whole ("Grade amount", 2027-01-02).

## Built: Keyframe graph zoom + "use this easing on every key" (2027-01-01)

- The keyframe editor (clips, text, stickers, layers) has **zoom in / zoom out** buttons: 2x, 4x or 8x shows a window of the item's time centred on the playhead, so close keys can be told apart and dragged on a phone. Scrubbing moves the window; keys outside it are hidden and cannot be grabbed; labels keep counting from the item's start (`KeyGraph.originMs`). The diamond strip zooms with it.
- With a key selected, **"Use <easing> on every key"** applies that easing (and its custom handles) to all keys of the property.
- Tests: 2 widget tests in `item_keys_test.dart` (a tap near the right edge seeks to ~10 s unzoomed and ~6.2 s at 4x, back again after zooming out; ease-all). Not driven on the emulator.
- Multi-select: see "Picking several keys" below. Several properties on one graph: built 2027-01-02 ("Other curves on the keyframe graph").

## Built: Overlay mask keyframes (2027-01-01)

- A layer with a mask lists Mask X/Y, width, height, rotation and feather in its Keyframes tab, next to position/scale/rotation/opacity. So a spotlight can follow something, or a wipe can reveal the layer.
- Keys are in the layer's source ms. Native: `VideoOverlaySpec` accepts `mask.*` keys (`PropTracks.MASK_PROPS`) and `clock` maps composition time to the layer's source. The bridge passes both to `Compositing.effects`, the same mask pass clips already use.
- Tests: Kotlin `maskKeysAreAcceptedAndTimedInTheLayersSource`; Dart `a masked layer can key its mask shape`. Not checked on the emulator (no layer in the test project).

## Built: Copy animation / Paste animation (2027-01-01)

- Every keyframe editor (clip Keyframes tool, text, sticker and layer Keyframes tabs) has **Copy animation** and **Paste animation (n)**. Copy takes every keyed property of the item. Paste writes those tracks over the matching ones on another item, at the same times from its start. A motion longer than the new item is squeezed to fit. Values are clamped to each property's range. The copy stays while the app is open (`animClipboard`).
- Positions (x/y) only paste onto the same kind of item, because a clip's x is an offset and a sticker's x is its centre. Effect settings only paste onto an effect with the same name at the same slot. Scale, rotation, opacity, mask and colour paste wherever the property exists.
- Domain: `AnimCopy` in `item_keys.dart`. Tests: 4 unit tests and 1 widget test in `item_keys_test.dart`.

## Built: Remove background (AI, on the phone) (2027-01-01)

- **Remove BG** in the clip dock (video clips) and as a tab and dock button on overlay layers. One tap, **Remove background**, finds the people in the part of the clip in use. It runs on this phone with ML Kit's selfie segmenter (`com.google.mlkit:segmentation-selfie`, model bundled in the APK, nothing uploaded). It shows progress and can be cancelled; up to 180 s at a time.
- Then: what shows behind the person (**Black / See-through** on a layer, **Colour** with swatches, **Blur** of the same frame), **Soft edge**, **Remove the person instead** (invert), **Find again**, **Turn off**. Trimming the clip wider than the processed part shows "Update". Reverse and Replace media drop the cut-out, since the matte belongs to the old footage.
- How: `MatteMaker` plays the clip through Transformer once (HDR tone-mapped to SDR). A capture GL pass draws each frame at 256 px on the long side and reads it back. About every 66 ms, the segmenter's confidence mask is stored. The masks are deflated into a `.pkm` matte file in the project's `mattes/` folder; the throwaway video is deleted. At preview and export, `MatteFx` samples the two masks around the frame's source time (blended) and applies the edge, background and invert, premultiplied on the main track and straight alpha on layers, before the mask and chroma key. Project JSON: `cutout {matte, from, to, bg?, color?, feather, invert?}` on clips and overlays (schema unchanged, key written only when on). Duplicating a project relocates `matte` paths.
- Limits: people only (that is what the segmenter finds). The matte is 256 px, so edges are soft rather than hair-accurate. Old matte files are not cleaned up when the background is found again (undo can still use them).
- Tests: Kotlin `MatteTest` (8: file round trip, blending between masks, damaged files, sizes, source times, confidence bytes, settings, shader uniforms); Dart `cutout_test.dart` (12).
- Checked on the emulator (API 35, x86_64, software GPU), 2027-01-01, with a 4 s trailer clip of a footballer on a busy field:
  - Remove background ran in about 8 s; progress and the Done state showed.
  - The person is cut out upright and in place. Black, blue Colour, and Blur (28-tap spiral; the first 13-tap ring showed a dotted pattern and was replaced) all render.
  - At 3.3 s the matte follows him as he turns, and keeps the referee (also a person).
  - The setting is saved (`cutout` in project.json; the matte is 150 KB for 4 s, and the scratch video was deleted). It reloads after an app restart.
  - The exported 1080p MP4 shows the blur with the person sharp.
  - Not checked: the overlay-layer path on the emulator (same effect, straight alpha), Cancel mid-run, and speed on a real phone.

## Built: Adjustment layer keyframes (2027-01-01)

- In the Adjustment layers sheet, every setting (exposure, contrast, saturation, warmth, vignette) has a ◆. Tap it to key the value at the playhead. Once a setting has keys, its slider edits the key at the playhead, and the full keyframe graph appears under the sliders; its taps and drags move the real playhead. Keys count from the layer's start, so moving the layer moves its animation. Copy animation works too, and colour tracks paste onto clips.
- The sheet now follows the live playhead (`position`/`onSeek`). Native: `AdjustmentLayer.keys` (`PROPS`), and `valuesAt(ms)` feeds the same ADJUST pass every frame. The `vignette` range was added to `AnimProps.RANGES`.
- Tests: Dart 3 (model and JSON, ranges match native, ◆ then slider then ◆ in the sheet); Kotlin 2 (values over time, refused props and ranges).
- The sheet now stops at 55% of the screen with no dark scrim, so the preview stays visible and true to colour while keying.
- Checked on the emulator:
  - ◆ on Exposure at 0 s; a tap on the key strip moved the playhead to 2.5 s; the slider to −1.64 wrote a second key (eased curve on the graph). Saved as `keys.color.exposure` [0 → 2498 ms].
  - Preview: normal at 0.7 s, darker at 1.4 s, darkest at 2.4–2.6 s. The first 2.6 s capture was taken before the render settled.

## Built: Picking several keys (2027-01-01)

- The keyframe editor has a **Select several keys** button (checklist icon). While it is on, tapping keys in the strip or on the graph picks or unpicks them, and picked keys are highlighted.
- Dragging any picked key moves the whole group: time in the strip, time and value on the graph. The group stops 20 ms before keys that aren't moving and at the item's edges.
- Buttons: **All**, **◀ / ▶** (0.1 s earlier or later), **Faster / Slower** (squeeze or spread around the first picked key; it refuses and says so if a key would pass another), **Delete**, and easing chips that set every picked key.
- Domain: `moveKeys` and `stretchKeys` in `item_keys.dart`. Tests: 2 unit tests and 1 widget test (pick 2 keys in the strip, then later, faster, Hold easing, delete, All).


## Fixed: Remove background on letterboxed, cropped or zoomed clips (2027-01-02)

- The cut-out pass ran after the clip was cropped, turned, fitted to the canvas and zoomed. The matte is made from the source picture, so it only lined up when the clip had the canvas's shape and no crop, zoom or pan. It now runs first in the clip's chain, so the matte and its background travel with the picture. Overlay layers already ran it first.
- Checked on the emulator: the 16:9 test clip in a 9:16 project at 1.5× zoom with a blue background. The person is cut out exactly in place; the body stops where the source's own black letterbox bar begins, as in the source frame. The exported 1080×1920 file shows the same at 0.5 s and 3.2 s.

## Built: Pen masks (2027-01-02)

- **Pen** is a new mask shape, next to Rectangle, Ellipse, Gradient and Band, for clips and overlay layers. Choosing it starts a six-point shape. While the Mask panel is open, the preview shows the shape's dots:
  - Drag a dot to move it; the dot doesn't jump under the finger.
  - Tap a small **+** between two dots to add one there (up to 16).
  - Long-press a dot to remove it (at least 3 stay).
  - Changes apply when the finger lifts.
- **Smooth curve** (on by default) runs a curve through every dot; off gives straight edges. **Reset shape** goes back to six points.
- The usual sliders (left-right, up-down, width, height, angle, soft edge, strength, invert) move, size and turn the whole shape, and the existing mask keyframes animate them. So a pen shape can follow something by keyframing its box.
- For layers, the dots are drawn on the layer where it sits at the playhead, including its keyed size, place and rotation.
- How:
  - The points are stored in the mask's box (−1..1 across it, y up, as the shader measures it). JSON: `mask.points [[x,y],…]` and `smooth: false` only when off; schema unchanged.
  - Kotlin (`PenMask.kt`) turns the outline (Catmull-Rom, 12 samples an edge, the same curve as Dart) into a 256×256 grid of signed distances. It packs them as 16 bits in two bytes of an RGBA texture, with the last 4 shapes cached.
  - `PenMaskFx` reads the grid with its own 4-tap blend, so the 16 bits survive any texture filtering. The box maths and the soft edge, invert, strength and premultiply flags are the same as the other shapes.
  - The grid is only rebuilt when the points change; keyframes only move the box.
- Limits:
  - The soft edge is measured in the box's shorter direction, so a stretched box has a slightly uneven edge (like the ellipse).
  - The points themselves are not keyframed; the box is.
  - The guide draws the layer's resting place, ignoring enter/exit animations.
- Tests:
  - Kotlin `PenMaskTest` (7): parsing and refusals, the outline, signed even-odd distance, bottom-up rows, 16-bit packing, the cache, one pass per mask, and that the shader reads every uniform.
  - Dart `pen_mask_test.dart` (16): JSON, equality, limits, `asPen`, the outline matching Kotlin's sample, box↔frame maths both ways, the turned-layer map, midpoints, keyed boxes. Widget tests: drag, drag stops at the box edge, empty drag does nothing, tap +, long-press down to 3, no + at 16 points, and the panel chips, switch and reset.
  - The existing 320 dp / 1.4× text layout test caught the pen options row overflowing by 9.5 px; Reset shape now has its own line.
- Checked on the emulator, 2027-01-02, on the clip above:
  - Pen drew the six-point curve; the rendered edge sits under the guide line.
  - Dragging a dot reshaped the preview to match.
  - Tapping a + added a dot on the curve, and long-pressing it removed it.
  - Smooth curve off gave straight edges that match the guide.
  - The shape was saved as `shape: pen` with the moved point and `smooth: false`.
  - The exported 1080×1920 MP4 shows the same straight-edged shape with a soft border, with the cut-out inside it.
  - Not checked on the emulator: the overlay-layer dots.

## Built: Motion tracking (2027-01-02)

- **Track motion** makes a sticker, an overlay layer (photo or video) or a clip's mask follow something in the main video. It's under the sticker panel's buttons, the layer dock (**Track**) and the Mask panel.
  - A box appears on the preview where the item is. Drag it onto what to follow, drag its corner to size it, then press **Track**.
  - Tracking runs from the playhead to the end of the clip or the item (up to 120 s), with a progress bar and **Cancel**.
  - The item keeps its distance from the tracked point. Its x/y keys over that stretch are replaced with the followed path, so it can be fine-tuned in Keyframes. It is one undo step, or part of the panel's edit when a panel is open.
  - If the tracker loses the thing, the path stops there and a message says when.
- How:
  - `MotionTrack` plays the clipped part through Transformer with the clip's own crop, turn, fit, zoom and pan (`PikoVisuals.transform`), so the path is measured in canvas space.
  - A shared `FrameCapture` pass reads each frame (about 30 ms apart) at 640 px on the long side. `MotionTracker` follows the patch:
    - zero-mean normalised cross-correlation, searched coarse then fine;
    - Lucas-Kanade steps for the between-pixel position (a parabola through the scores was pulled toward whole pixels: 0.44 px error);
    - a velocity guess, and a patch that slowly takes on the new look while keeping 5% of the first;
    - it is lost after 3 frames scoring under 0.4.
  - Dart (`motion_track.dart`) simplifies the path (Douglas–Peucker, then a looser fit until it is within the key budget). It maps clip source time to the sticker's or layer's own clock, including speed changes, and writes linear keys.
  - The per-property key cap went from 64 to 256 (Dart and Kotlin), so paths keep their detail; wave presets now run across long clips instead of stopping at 63 keys.
  - `FrameRun` (the Transformer loop) and `FrameCapture` are now shared with Remove background.
- Time base checked on the emulator: the first frame of a clip cut at 600 ms arrives at 25 ms, so frames count from the cut (what the code assumes for keyed zoom and pan).
- Limits:
  - Position only at first; size and turn were added later the same day (see "Size and turn tracking").
  - Forward from the playhead only.
  - Text on a clip: built later the same day; see "Motion tracking for text".
  - Overlay layer masks can't follow: they live in the layer's own picture.
- Tests:
  - Kotlin `MotionTrackerTest` (7), on synthetic moving pictures: a steady move within 1 px, half-pixel moves within 0.35 px, a 13 px-a-frame move with fading light, lost after exactly 3 frames, clamped to the frame, the score maths, and capture sizes.
  - Dart `motion_track_test.dart` (17): parsing native answers, simplifying and fitting, replacing keys only in the stretch, sticker, layer and mask mapping (offset kept, 2× speed, layer source time, mask y up, key budget), and the box guide (move, corner size, busy).
- Checked on the emulator, 2027-01-02: a 😎 sticker beside the footballer's head, Track from 0.6 s.
  - Progress showed (46% after 4 s); done in about 20 s.
  - 27 keys were saved from 0.63 to 2.96 s.
  - At 1.0 s and at 2.5 s (after the camera pans and he turns away) the sticker stays just left of his head.
  - The first emulator try found the box too small to move: 33 dp, with a 30 dp corner-grab zone. A press well inside the box now always moves it, and the box starts at a quarter of the canvas's short side. On the rebuilt app, a drag from the box's middle moved it (not resized it).
  - Mask: an ellipse spotlight (29% x 44%) with Track motion from the Mask panel, box on his head.
    - **Cancel** after 3 s stopped the run: the box and bar went away and no keys were written.
    - A full run showed "It now follows the picture from 0.0 s to 4.0 s" and saved 58 `mask.x`/`mask.y` keys.
    - At 2.5 s and 3.4 s the spotlight stays on him as he walks left and away.
  - Not checked on the emulator: overlay layers (same path maths, unit-tested).

## Built: Saved looks (2027-01-02)

- **My looks** is a third tab in the Filters / Effects panel.
  - **Save look** saves the clip's filter (and its strength), blur/vignette/grain, the whole effect stack, Adjust colour and Color grade under a name ("Look 1", "Look 2", … until renamed).
  - Saved looks are kept for the whole app (`piko/looks/looks.json`, beside the projects folder), so they work in every project. Up to 60, newest first.
  - Tap a look to put it on the clip. Its ⋮ menu has **Use on all clips**, **Rename** and **Delete** (asks first; clips that use it keep their look).
  - The look that matches the clip has a lime border. Save is off, with a hint, when the clip has nothing to save.
- How:
  - `LookPreset` / `LookShelf` (`look_preset.dart`), `LookStore` (`look_store.dart`, written through a temp file), `EditorController.applyLook` (one undo step, or part of the panel's edit while it is open; returns how many clips changed).
  - Putting a look on a clip replaces its filter, effects, colour and grade. Keyframes of the old effects go with them; other keys (zoom, position, colour keys) stay.
  - A LUT file belongs to its project, so a look never holds one, and putting a look on a clip keeps the clip's own LUT.
  - A damaged look in the file is skipped; a damaged file opens as no looks.
- Also fixed: at large text sizes the Filters and Effects tile rows cut off their labels. They now grow with the text.
- Tests: `look_preset_test.dart` (11): what a look holds and leaves out, applying (LUT and other keys kept, effect keys dropped), JSON, names, the shelf (order, replace, cap, rename, remove, damaged entries), one-undo apply to one or all clips, the store on disk, and the tab (save through the name box, apply, Use on all clips, Save off for a plain clip, 320 dp at 1×/1.4×/2× text).
- Checked on the emulator, 2027-01-02:
  - In CutoutCheck, Gingham → My looks → Save look, renamed to "Spotlight". The message "Saved “Spotlight” to My looks." showed and the card had the lime border. `looks.json` held the Gingham filter.
  - In the Fg project (4 clips), the card showed "Spotlight · Gingham" and Save was off for the plain clip.
  - ⋮ → Use on all clips showed "Put “Spotlight” on 4 clips." After Done, all 4 clips had `gingham` in project.json and the preview had its faded look.
  - One Undo took it off all 4.
  - Not checked on the emulator: Rename and Delete (covered by the store and shelf tests).
- Limits: looks don't include masks, chroma key, the qualifier, transforms or speed. They are for one clip's picture only (not overlay layers or adjustment layers).

## Built: Letter styles and curved text (2027-01-02)

- **Letter styles**: in Text → Edit, select letters in the text box. A row under it styles just those letters: **Bold**, **Italic**, **Underline**, **Smaller** / **Bigger** (0.5× to 2×), **Plain**, and the colour swatches. **Clear all** removes every letter style.
  - The text box shows the styles as you type. Typed letters take the style of the letter before them; deleted letters take theirs away.
  - Saved as `title.runs` (`[{s, e, c?, w?, i?, u?, z?}]`, sorted, apart, at most 32), only when used.
- **Curve**: Text → Style → **Curve** (−100 to 100) bends the title onto an arc. 100 is a half circle arching up, −100 bows down. It snaps to straight near 0. Saved as `look.curve`, only when bent.
- How:
  - Dart `text_runs.dart`: `TextRun`, `styleRuns` (split, restyle, join), `remapRuns` (moves styles through an edit; the caret position settles "sale" → "ssale"), `validateRuns`. `ClipTitle.copyWith(text:)` moves the styles by itself, so templates and other text changes keep them valid.
  - Native `TitleRuns.kt`: `TextRun.listFrom`, and `TitleIndexMap`, which follows each letter through wrapping (spaces turned into breaks, dropped spaces, words broken mid-way).
  - Runs become Android spans: weight and slant (`TypefaceSpan`), size (`RelativeSizeSpan`), underline and colour. The outlined/glow path now splits its pieces at every run edge and draws its own underline.
  - `TitleCurve` bends the finished straight title picture through a `drawBitmapMesh` arc (`PikoTitleOverlay.getBitmap`), so outline, glow, gradient, box and letter styles all bend with it. The radius is never tighter than 0.6× the block's height, so it can't fold. One bent copy is kept while the text stays the same.
  - The placement box on the canvas now sits where the renderer puts the text (it was a little low before) and grows to the arc and to bigger letters.
- Tests:
  - Dart `text_runs_test.dart` (16): styling ranges, edits (typing at, before and over a styled word, deleting, replacing across runs, random edits stay valid, caret hint), JSON, refused runs, curve JSON/limits, the box size, and the panel (select → Bold on/off → Bigger → colour; typing keeps the style; Clear all; Curve slider snaps; 320 dp at 1.4× text).
  - Kotlin `TitleRunsTest` (8): parsing and refusing runs, the wrap index map, the arc mesh (half-circle size, arch vs bow, mirror, never folds), curve in `TitleLook`.
- Checked on the emulator, 2027-01-02 (CutoutCheck):
  - Title "BIG SALE NOW" with "BIG" yellow and heavy and "NOW" red, italic, underlined and 1.5×. The live preview drew exactly that.
  - With a 4 px outline and curve 0.6, the preview showed an upward arch with the outline, colours and the underline bent along. The exported 1280×720 MP4 matched at 1.5 s.
  - The placement box wrapped the curved title. Counting bigger letters as wider came after that check; it has not been checked on screen or in a test.
  - Letter styling through the panel on the emulator was not checked end to end: adb typing through the emulator keyboard garbled the text. The select → style flow is covered by the widget test, and the render by the checks above.
- Limits: runs are for clip titles (not captions or stickers). The curve bends the whole block; each line is not set on its own arc. Letter styles don't animate.

## Built: Stems export (2027-01-02)

- Export → **Audio only** → Files: **Stems** saves each group of sounds as its own file in `Music/Piko`, one after another: **Clip sound**, **Layer sound**, **Music** and **Voice** (named "<project> Music-<time>.m4a" and so on). M4A or WAV, whole project or a range, like a one-mix export.
  - The choice only shows when at least two groups make sound (`stemsWithSound`: clip sound on with a video clip that isn't muted, a layer with its volume up, music or voice with volume above 0). The sheet says "Saves N files", the size estimate says "each", and the button reads "Export N stems".
  - Progress names the stem ("Stem 2 of 3 · Music · 40%"). Cancel stops the run. A stem that turns out silent (say, a video with no sound track) is skipped and listed in the finish dialog, which names every saved file.
  - Stems keep the per-clip volume, fades, effects and ducking (music stays ducked under the voice). They leave out the **master** chain, so together they add up to the mix before the master. Every stem is written at **48 kHz stereo** (`StemFormat`), so they line up in another editor even when the voice recordings are 44.1 kHz or mono.
- How: Dart `ExportOptions.stems` (sheet choice, never sent) and `stem` (one group, sent as `exportOptions.stem`); the editor runs one export per stem. Native `ExportOptions.stem` / `hears(group)` leaves the other groups out of `composition()`, skips the master chain and adds `StemFormat` (`ToStereo` + Sonic resampling to 48 kHz).
- Tests: Dart `stems_export_test.dart` (8: which groups make sound, JSON, validation, switching to video drops stems, the sheet choosing Stems, a one-group project offers none). Kotlin `ExportOptionsStemTest` (3) and `StemFormatTest` (2: 44.1 kHz mono 16-bit and float become 48 kHz stereo with the same length and level on both sides; 48 kHz stereo passes untouched). Full Flutter suite 666 passed.
- Checked on the emulator, 2027-01-02 ("Piko Audio Clips QA": video with a 440 Hz tone, music tones 880/1760 Hz, voice tones 2200/2640/3300 Hz):
  - WAV stems: three files; each held only its own tones (clip 99.6 %, music 98.1 %, voice 99.9 % of the energy in its own frequencies, 0.0 % of the others). The first run showed the voice stem at 44.1 kHz and the others at 48 kHz, which is why `StemFormat` was added.
  - M4A stems after the fix: all three AAC LC 48 kHz stereo; the same clean split. Each tone started and stopped where its clip sits on the timeline, within its ~0.15 s fade (voice 2200 Hz 0.67–2.35 s for a clip at 0.5–2.5 s; 2640 Hz 4.16–5.84 s for 4.0–6.0 s; music 1760 Hz 2.65–5.18 s for 2.5–5.5 s).
  - The sheet, the "Stem 1 of 3 · Clip sound" / "Stem 3 of 3 · Voice · 87 %" progress and the finish dialog were seen on screen.
- Not checked: that the stems add up sample for sample to a one-mix export (the positions match the timeline, but no null test was run); a project with layer sound (no test project has one); Cancel in the middle of a stems run; the skipped-stem path on device; the real phone.
- Known quirk (all M4A exports, not only stems): Media3's MP4 writer leaves a ~396 KB `free` box, so a 6 s M4A is ~496 KB although its audio is ~96 KB.

## Built: Grade amount keyframes (2027-01-02)

- **Color grade → Amount** (0–100 %, with a ◆): keys how much of the clip's whole grade shows (wheels, curves, HSL, light and LUT together), so a grade can fade in, fade out or pulse. It appears when the clip has a grade. Tap ◆ to key the amount at the playhead; once keyed, the slider sets the key under the playhead (or adds one there). It is also listed in Keyframes as **Grade amount**, with the same easings and graph. Reset in Color grade clears it too.
  - Saved as the clip's `anim["grade.mix"]` (0..1, rest 1). Keys are in source time like other clip keys.
- Native: an unkeyed grade keeps the fixed `SingleColorLut` path. A keyed one bakes the same 33³ table, uploads it as a 1089×33 RGBA texture (`GradeMix.texture`) and blends `mix(picture, graded, amount)` per frame in `GradeMixFx` (trilinear: linear inside a blue slice, the shader mixes two slices). Overshooting easings are clamped to 0..1.
- Tests: Kotlin `GradeMixTest` (4: texture layout, amount follows keys and stays in range, out-of-range keys refused, only a keyed grade uses the blend pass). Dart `grade_amount_test.dart` (4: range equals the native list, validation, Keyframes lists it only for a graded clip, the Amount ◆ adds/edits/removes keys).
- Checked on the emulator, 2027-01-02 ("GradeMixCheck", the old Visual QA project: four flat colour quadrants, rotated and zoomed; grade red ×0.45, blue lifted to 0.45..1; amount keyed 0 at 0 s → 1 at 4 s):
  - The Color grade panel showed "Amount 35 %" with the Animated hint at 1.3 s.
  - In the exported 1080p MP4, the red quadrant measured R 0.976 / 0.913 / 0.850 / 0.709 / 0.572 / 0.450 at 0 / 0.5 / 1 / 2 / 3 / 3.9 s against an expected 0.976 / 0.909 / 0.842 / 0.707 / 0.573 / 0.452; its blue rose 0.001 → 0.428 (expected 0.439). The median error against the expected blend over the whole picture was about 1/255. No GL errors in logcat.
- Not checked: that a keyed amount of 100 % matches the fixed path pixel for pixel (same table, different sampling code); the live preview beyond the one panel screenshot; the real phone. Each grade control (a wheel, a curve point, the LUT) still cannot be keyed on its own.

## Built: Other curves on the keyframe graph (2027-01-02)

- In any Keyframes editor (clips, text, stickers, layers), the other animated properties are drawn as thin coloured curves behind the one being edited, each with its key dots. Under the graph a colour key names them; tapping a name opens that property. **Hide other curves** / **Show other curves** switches them off and on.
  - Each background curve is scaled to the values it reaches in the visible stretch (`ghostRange`), so position, scale, rotation and colour share one graph whatever their units; a flat curve sits in the middle. They follow the graph's time zoom. Only the property in front can be edited.
- Tests: `key_ghosts_test.dart` (5: range with margin, flat curve centred, only the visible window counts, the panel passes scale/opacity behind X and switches when a name is tapped, hiding; no colour key with one animated property).
- Checked on the emulator, 2027-01-02 (GradeMixCheck with keys on Position X, Scale and Grade amount): editing Position X showed Scale (blue, eased rise and fall) and Grade amount (pink, straight ramp) behind it with their key dots; the colour key read "Hide other curves · Scale · Grade amount"; tapping "Grade amount" brought it to the front with the other two behind.
- Totals after these two features: Flutter 675, Kotlin 357, all passing; `dart analyze` clean.

## Built: Motion tracking for text (2027-01-02)

- Text → **Keyframes** → **Track motion**: the same box and tracker as stickers, layers and masks. The box starts on the text's centre; move it onto what the text should follow and press Track. The text's Position X/Y keys are written over the followed stretch (inside the text's own time), keeping the distance it had from the point at the start.
- A title's x/y is an edge-hugging anchor: the renderer puts the box's centre at (x, y) × (0.9 − box size). `FollowPlan.title` converts each tracked centre back to an anchor with the title's box as a share of the frame. It is measured at the export size with the canvas guide's estimate (`titleGuideBox`, now shared by the guide and the tracker), so the centre moves exactly as far as the point, while the anchor moves further.
- Tests: `title_track_test.dart` (4: the centre moves exactly with the point while the anchor moves further, keys stop at the end of the text and stay on the frame, a clip without text is left alone, the guide box estimate).
- Checked on the emulator, 2027-01-02 (CutoutCheck, "BIG SALE NOW" curved title, 0–3 s): Track motion from 0.6 s with the box moved onto the person's head gave 25 X and 25 Y keys from 0.67 to 2.96 s. The Keyframes graph showed the X path with Y drawn behind it. In the exported 1080p MP4 the text stayed just under the head at 0.7, 1.5, 2.0, 2.5 and 2.9 s while the person moved left across the frame and back, together with the already-tracked sticker and mask.
- Limits: the box width is an estimate (the renderer measures real text), so very wide text can drift slightly from a perfect follow; size and turn were added later the same day (see "Size and turn tracking"); captions and stickers' own tracking are separate.

## Built: Size and turn tracking (2027-01-02)

- The track bar has a **Size & turn too** switch. With it on, the item also grows, shrinks and turns with what it follows: stickers, layers and text get Scale and Rotation keys (from their own size and turn at the start), and a mask gets Mask width/height and Mask angle keys. The item keeps its spot on the thing: its distance from the tracked point grows and turns too, worked out on the picture (canvas shape included), not on the -1..1 square.
- Native: `ShapeTracker.kt`. It splits the box into four patches (one per quarter), cut once from the first frame. Each frame, every patch is turned and sized by the current estimate (bilinear sampling of the first frame) and searched for near where it should be. The search is normalised cross-correlation with a parabola peak, started from the main tracker's move. A similarity (move, scale, turn) is then least-squares fitted to where the patches were found.
  - Patches that were not found or disagree with the rest are dropped. So is any fit that changes size by more than 10% or turn by more than 10° in one frame. `choose` takes the largest group of at least two that agrees; dropped patches are put back where the fit says.
  - The work is done on a shrunk frame so a patch is at most 32 px, whatever the box size (a 192 px box on 640×360 stays under 40 ms a frame in the JVM test; not timed on a phone).
  - Turns are unwrapped, so whole spins keep counting.
  - With the switch on, the position also comes from the fit (the box centre carried by the fitted similarity). The plain patch tracker slides off a spinning thing: on the emulator clip it drifted 87 px by 100°. When the fit misses a frame, the plain tracker's position is used, kept at the last offset between the two.
  - Samples are `[ms, x, y, score, scale, turn]`.
- Dart (`motion_track.dart`):
  - `TrackSample.scale/rot` and `TrackResult.shape`.
  - Path simplification also weighs size (0.01 ≈ 0.0015 of the canvas) and turn (1°).
  - `followKeys(more:)` keys extra properties at the same moments and counts them in the key budget.
  - `turnedOffset`, `titleCentre` and `titleAnchor`: Media3 turns and scales an overlay about its anchor point in pixel space (checked in `OverlayMatrixProvider`'s bytecode). So a text's anchor is solved from the wanted centre with its size and turn at each key, a 2×2 linear solve.
  - Item rotation is clockwise degrees; a mask's angle is counter-clockwise, so it turns the other way.
- Tests:
  - Kotlin `ShapeTrackerTest` (12), on synthetic textured squares over a busy background:
    - an exact fit, the two-point minimum, one stray point and two jumping together left out, jumps in size or turn refused, unwrapping;
    - 2°/frame with 1%/frame growth, 60° over 30 frames, shrinking while turning the other way, a still object;
    - an off-centre spot carried round a spin within 1.5 px;
    - a 192 px box on a 640×360 frame under 40 ms a frame.
  - Flutter `shape_track_test.dart` (10): native answer parsing (old answers still read), simplification keeps size-only and turn-only changes, offset turns on a 16:9 picture, title anchor and centre round-trip for random poses, sticker, layer, mask and text following, nothing extra without the switch, and the key budget.
- Checked on the emulator, 2027-01-02 (ShapeCheck, a generated 4 s clip: a four-colour square moving, turning 30°/s clockwise and growing 10%/s; a 👉 sticker on its green quarter). Track motion from 0.6 s with the box on the square's middle and **Size & turn too** on gave 17 keys each for X, Y, Scale and Rotation (0.6–3.97 s).
  - Against the clip's true motion: the sticker stayed within 1.1 px of its spot on the square, the turn within 0.4° (0 → 101°), the size within 0.013 (1 → 1.31).
  - In the exported 1080p MP4 the finger rides the green quarter, keeps pointing at its white dot as the square turns and grows, and is untouched before 0.6 s.
  - Layers, masks and text were not tried on the emulator (unit tests only).
- Limits:
  - Size is one number: stretch and perspective are not followed.
  - A thing that turns more than 10° or changes size more than 10% between frames (about 30 ms apart) is not believed; those frames keep the last size and turn.
  - Rotation keys stop at ±360° and a mask's angle at ±180°, so a long spin is held there.
  - A turned text's anchor is clamped to the frame, so text far out on a big turn can't reach the wanted spot.

## Built: Text on a drawn path (2027-01-02)

- Text → **Style** → **Draw a path** (under Curve): draw a line on the preview with one finger, and the text runs along it. It sits in the middle of the path and reads from where the finger started. **Redraw path** replaces it; **Straight again** removes it. While a path is set, the Curve slider is hidden, because the path wins over the curve. The text can still be dragged, keyed, tracked and styled as before. Letter styles, outlines, glow and boxes bend with it.
- Data: `TitleLook.path` holds x, y pairs on the frame (0..1, y down), 2 to 48 points. It is written only when set. A drawn stroke is thinned with Douglas–Peucker (tolerance loosened from 0.003 until it fits 48 points). Too short a stroke (under 6% of the frame) asks for a longer line.
- Native: `TitlePath.kt`.
  - A Catmull-Rom curve through the points (ends repeated, 10 pieces per stretch).
  - The straight title bitmap is warped along it with `drawBitmapMesh`, as curved text already is, walking the curve by distance. Each column's heading is softened over a quarter of the text's height.
  - A path shorter than the text shrinks the whole text, height too, so letters keep their shape.
  - The bent bitmap is the path's box plus half the text's height (+2 px) on every side, so its middle is the middle of the path's box.
  - `PikoTitleOverlay` keeps one bent copy while the text stays the same.
- Placing: when the finger lifts, the title's anchor is solved, with its size and turn at the playhead (`titleAnchor`), so the box's middle lands on the middle of the drawn path. If the position is keyed, the new spot gets a key at the playhead. The guide box (`titleGuideBox`) uses the same box, and the guide also draws the path.
- Tests:
  - Kotlin `TitlePathTest` (8): the curve passes through every point; a level path leaves the text unbent and centred; a short path shrinks it both ways; a downward path turns the text a quarter clockwise; the picture is centred on the path's box with every mesh point inside and the middle row on the curve; a tiny path carries nothing; path and look validation.
  - Flutter `title_path_test.dart` (13): JSON write/read/clear; broken paths refused; the curve matches the Kotlin maths; stroke thinning keeps the shape and the 48-point budget; dabs and off-frame points; the guide box, including shrink; placement lands on the path's middle, also for keyed, turned text; the Style tab buttons; a finger stroke read back as shares of the preview.
- Checked on the emulator, 2027-01-02 (PathCheck project, "ON THE ROAD TO PIKO" with per-letter colours): Draw a path → an arch drawn across the preview with touch events. It was thinned to 15 points and the text was placed at (0, −0.21).
  - The preview showed the text bent along the top of the arch, with the guide box and path line where it was drawn. The Curve slider gave way to Redraw path / Straight again.
  - The exported 1080p MP4 matches the preview: the text follows the arch with its yellow "ON", red underlined "AD" and outline bent along.
- Limits:
  - The text always sits in the middle of the path: no start offset or "run along" animation yet.
  - Very sharp corners in a path can pinch letters, since the mesh has 6 rows.
  - Captions and sticker labels can't use a path (only clip text).
  - A path can't be edited point by point; redraw it instead.

## Built: Keyed grades ("Looks") (2027-01-02)

- **Color grade → Looks**: a strip of the clip with its keyed looks as diamonds and the playhead as a line.
  - Tap ◆ to key the whole grade at the playhead: wheels, curves, HSL, light and LUT together.
  - Then move the playhead and change anything: a new key is added there, starting from the nearest look. On a key, changes edit that key.
  - Between two keys the picture goes smoothly from one look to the next (eased in and out). Before the first key and after the last, the look holds.
  - Tap a diamond on the strip to jump there. The filled ◆ removes the key under the playhead. The layers icon ("Keep just this look") ends keying and keeps the look shown.
  - Up to 8 looks per clip; a ninth is refused with a note.
  - "Grade amount" still works on top: it mixes the keyed result with the ungraded picture.
- Data: `TimelineClip.gradeKeys` = `[{ms, grade}]` in source time, rising, written only when set.
  - While there are keys they replace `grade` in the picture, and `grade` follows the first key, so saved looks and copies read something sensible.
  - Setting one grade (Reset, `updateGrade`) or putting a saved look on the clip ends the keys.
  - Keys behave like other clip keys when the clip is edited: split keeps them on both halves, reverse mirrors them, and Replace shifts them with the source (a key pushed before the start moves to 0).
  - Duplicate project relocates LUT paths inside keys too (the `lut` key is found at any depth).
- Native: `GradeKeys.kt`.
  - Each key's grade is baked to its own 33³ table (`GradeMix.upload`, the texture layout shared with Grade amount).
  - `GradeKeysFx` picks the two keys around the frame, samples both tables trilinearly and mixes them by smoothstep, then mixes with the picture by the grade amount. One GPU pass, so preview and export match.
  - Keys that are all neutral draw nothing; a clip without keys keeps the old paths unchanged.
- Tests:
  - Kotlin `GradeKeysTest` (5): reading with LUT paths resolved; out-of-order, repeated, negative and too many keys refused; hold/ease/segment maths; the blend never jumps while playing; keys replace the resting grade.
  - Flutter `grade_keys_test.dart` (17): JSON; validation; add/replace/limit; nearest look; segment maths equal to Kotlin's (same cases, constants read from the .kt file); mirror and shift; controller (first key drives `grade`, undo, rest look, updateGrade ends keys, split, reverse, replace, saved look, native payload); the panel (◆ keys, a change between keys adds one, strip tap seeks, filled ◆ removes, keep just this look, ninth key refused).
- Checked on the emulator, 2027-01-02 (GradeKeysCheck project: a still colour chart; warm look at 0.5 s = red .3+.7x, blue .6x; cold look at 3.5 s = red .5x, blue .35+.65x):
  - The Color grade panel showed the Looks strip with both keys. Tapping the second diamond moved the playhead to 3.5 s; the key filled and the preview turned cold. At 2.1 s the preview was in between.
  - The exported 1080p MP4 matched the expected blend at 0.2, 1.0, 1.5, 2.0, 2.5, 3.0 and 3.8 s. The mean error was 0.007 (about 2/255, the encode), against 0.13 for the 50/50 mix at the ends and for either end look at 2.0 s.
  - Dragging Tint at 2.1 s added a third key (2182 ms), copied from the nearest look (cold) plus the tint. The preview showed it, and Done saved all three keys to project.json.
- Limits:
  - A single wheel, curve point or LUT can't be keyed on its own; a key holds the whole grade.
  - Between keys the two looks' *outputs* are mixed. That is not the same as moving each slider halfway (for example, halfway between two curves is not the halfway curve).
  - Editing between keys starts from the nearest key's look, not the blended one on screen, so the picture can jump when the key is added.
  - The strip shows source time, so a speed curve stretches it unevenly against the timeline.
  - Not on the real phone.

## Built: Stabilize (2027-01-02)

- **Clip tools → Stabilize** (also in the clip dock; All tools → Motion), video clips only.
  - Tap **Stabilize**: Piko measures how the camera moves through the clip's used part. This runs on the phone, with progress and Cancel, and takes about as long as the clip plays.
  - Then choose **Light** (takes out jitter, keeps your moves), **Smooth** (hand-held walking and panning) or **Steady** (almost a tripod). The note says how much each zooms in to hide the moving edges.
  - **Turn off** and Reset remove it. If the clip is later trimmed to footage that wasn't measured, an **Update** banner offers to measure again.
  - Up to 120 s of a clip; longer clips are asked to be split first.
- Measuring (`GlobalMotion` in `Stabilizer.kt`):
  - Frames are read at the tracking size (640 on the long side), one every 25 ms or more.
  - A 6×4 grid of 32 px patches is found again in the next frame: a half-size search over ±24 px, then the full picture within ±2 px and a parabola through the peak.
  - One shift-and-turn is fitted to the patches, with outliers left out: first patches far from the median shift, then any the fit misses by more than three times the typical miss. Flat patches and weak matches are skipped; a frame with fewer than 4 good patches counts as still.
  - The moves add up to a camera path: where the first frame's centre went (in widths, y down) and how far the picture turned.
- Steadying (`Stabilizer.plan`, at render time, so changing the level needs no new measuring):
  - The path is smoothed with a Gaussian-weighted straight-line fit (spread 0.25 / 0.7 / 2 s), mirrored through its end points. A steady pan or turn passes through unchanged, right to the last frame.
  - Each frame is turned and moved from where the camera was to the smoothed path. The turn is about the point where the first frame's centre went, not the frame's centre, so a panned clip turns correctly.
  - The picture is zoomed just enough to keep the edges hidden, at most 30%. Frames that would need more have their correction eased off, spread over ±0.5 s so it doesn't lurch.
  - The correction is one matrix at the start of the clip's effect chain (after a Remove background matte, before crop/fit/pan and the grade), so preview and export match.
- Data: `TimelineClip.steady` = `{level, aspect, from, to, path: [[ms, x, y, turn], …], zooms: {light, smooth, steady}}`, in source time.
  - Split and duplicate keep it. Reverse and Replace media drop it, since it was measured on the old footage.
- Tests:
  - Kotlin `StabilizerTest` (14): a shift and turn between synthetic frames measured to 0.15 px / 0.05°; a moving corner of the scene doesn't pull the fit; a flat picture gives nothing; moves add up with the turn carrying the offset round; smoothing keeps a pan and drops wobble; a steady pan (uneven frame times) is kept to the ends with no zoom; zoom maths (shift, turn of a wide frame, impossible); each fix lands the camera on its smoothed path; a wild shake is held to the zoom limit and still steadied; stronger levels zoom more; interpolation; the matrix on the picture; reading saved data; 40 shaky synthetic frames measured frame by frame and steadied (jitter down more than 5×).
  - Flutter `steady_test.dart` (9): native result → model → JSON; broken data refused; level names and limits equal to the .kt file; stale; undo steps; split keeps, reverse/replace drop; photos and long clips refused; the renderer gets it; the panel (start, progress and cancel, levels with zoom note, turn off, update).
- Checked on the emulator, 2027-01-02 (StabilizeCheck project: a made-up busy scene, 1280×720 30 fps, 4 s, panning 160 px/s with a known jitter of up to 21 px across, 15 px up/down and 1.7° roll, in the scratchpad `stabqa/make.py`):
  - Measuring took about 35 s for the 4 s clip and saved 120 poses. The measured path matched the made shake (the pan ended 0.506 widths left; the roll came out equal and opposite, as it should for picture content).
  - Shake measured in the exported 1080p files with OpenCV (features + RANSAC, independent of Piko), as the path minus its 15-frame moving average:
    - Source: 0.0089 widths across, 0.0073 up/down, 0.77° roll.
    - Smooth: 0.00013 across, 0.00012 up/down, 0.0145° roll, so 50 to 70 times less.
    - The pan came through at 0.00464 widths per frame. That is the source's 0.00425 times the 1.09 zoom, so it is kept exactly.
    - No black edges: the darkest border strip averaged 87 of 255.
  - The levels zoomed 8% / 9% / 10% on this clip.
  - A first build smoothed the ends with one-sided weights. That dragged the pan at both ends (the export panned at 0.00365 widths a frame where 0.0051 was due, about 29% slow) and asked for 21% zoom; fixed with the mirrored straight-line fit before commit.
- Limits:
  - Only shift and turn are steadied, not zoom wobble or rolling-shutter wobble, and there is no per-area warp.
  - A large moving thing covering most of the frame can be taken for camera motion.
  - Motion tracking reads the unsteadied picture, so tracking after stabilizing can be off by the correction.
  - Measuring is as slow as playing the clip on this emulator. Not tried on real hand-held footage or on the phone.

## Built: Motion blur for keyed moves (2027-01-02)

- **Keyframes** panel and **Motion** panel → **Motion blur** slider (Off to 100%), for clips on the main track.
  - While the clip's picture moves (keyed position, scale or turn, or a Motion preset), each frame is averaged over a shutter centred on that frame, as a film camera would do it. At 100% the shutter is 1/15 s, two frames at 30 fps. Still stretches stay sharp.
  - The note under the slider says whether the clip moves yet ("Key a move … and the picture blurs along it").
  - The Transform panel's Reset keeps the amount. Split, duplicate, reverse and new Motion presets keep it.
- Native (`MotionBlur.kt`):
  - The clip's placement matrix now comes from one function, `MotionBlur.pose`, for both the plain placement and the blur.
  - With blur on, the placement is done by `MotionBlurFx`: one GPU pass that reads the picture at up to 48 points along the shutter per pixel. It is given the inverse placement at the start, middle and end of the shutter, joined by a quadratic, so turns follow their arc and eases bend the smear.
  - The number of points follows how far the content travels in output pixels: one per 1.5 px, so a still frame reads once. Very fast moves that hit the 48-point cap get per-pixel jitter, so the smear turns to fine grain instead of showing copies.
  - Outside the picture counts as empty (as with the plain placement), so the frame's own edges smear too.
- Data: `ClipTransform.blur` (0..1), written as `transform.blur` only when on. Older projects read as off.
- Tests:
  - Kotlin `MotionBlurTest` (10): the new pose equals the old post-scale/turn/translate chain exactly for four poses (with flip and half turns); a turn is clockwise and keeps pixel lengths on a wide canvas; inverse; a still pose needs one read at the pose; a slide is smeared over the shutter centred on the frame (11 reads for 16 px); a spin is followed along its arc (error under 0.0002); a whip caps the reads and jitters; a zoom smears the edges and not the centre; shutter and GL column order; the shader is complete.
  - Flutter `motion_blur_test.dart` (6): JSON only when on, with old projects reading as off; out-of-range amounts refused; which clips count as moving; undo, split and the renderer payload; Motion presets keep the amount; the slider row (whole percent, both notes).
- Checked on the emulator, 2027-01-02 (MotionBlurCheck project: a still 1280×720 clip of a white square on grey, keyed to slide from x −0.4 to +0.4 between 0.5 and 1.5 s; the scratchpad `blurqa/make.py` and `check.py`):
  - The slider was set to 100% in the Keyframes panel. `project.json` saved `"blur": 1.0`, and the paused preview at 1.1 s showed the smeared square.
  - The 1080p export was measured along the row through the square:
    - During the move, the edges ramped over 40.5 to 40.9 px (10–90%). A 66.7 ms box shutter at this speed predicts a 51.2 px smear with a 41.0 px ramp.
    - The ramp was straight: slope 3.80 grey levels a pixel (3.79 ideal), at most 1.5 levels off a line. No steps.
    - The square's centre sat where the keys put it, within the same half pixel as with blur off, so the shutter is centred.
    - Frames before and after the move match the export without blur (mean difference 0.001 to 0.002 grey levels).
  - The export with blur off put the square where the keys say in all 8 measured frames, with sharp 1.6 px edges. This shows the shared pose function places clips as before.
- Limits:
  - Only main-track clips blur. Overlay layers (picture in picture), text and stickers are placed by the compositor or drawn as overlays, and don't blur yet.
  - Only the clip's own placement blurs: not the Stabilize correction, not transitions, and not motion inside the footage.
  - Turns and zooms were checked in unit tests only; the emulator check was a slide.
  - Each pixel reads the picture up to 48 times. This was not timed on a phone; fast 1080p previews may drop frames there.

## Built: Picking several clips at once (2027-01-02)

- **Select** in the clip dock (and in All tools) starts picking, with the selected clip ticked.
  - Tap main-track clips to tick or untick them. Ticked clips get a lime border and a check; the others show an empty circle.
  - While picking, clips can't be dragged or trimmed, and a tap on an empty part of the timeline keeps the picks. **All** picks every clip; ✕, Back or picking something else (text, a layer, a sound) stops picking.
- The bar acts on all picked clips. Each action is one undo step:
  - **Duplicate**: copies go straight after the last picked clip, in timeline order, with the transitions between picked neighbours. The copies are picked next.
  - **Speed**: one speed (0.5×–2×) for the picked videos; any speed curve on them is replaced. Photos keep their length.
  - **Mute / Unmute**: the clips' own sound. Photos have none.
  - **Match look**: the first clip picked gives its filter, effects, colour and grade, LUT included, to the others. As with a saved look, their effect keys and keyed grades go. Needs two picks.
  - **Group**: when the picks are neighbours with no gap, they become one group clip with no "how many" question. This uses the existing group render.
  - **Delete**: removes them. Transitions into and out of them go too.
- Fix found on the emulator: a group render asked for "higher" quality, which is 13 Mbps at 1920×1080. The emulator's H.264 encoder refused it ("This phone cannot encode …"), so grouping failed on 16:9 1080p projects. Renders kept inside the project now step down to the best preset the encoder takes (higher, then balanced, then smaller; `ExportSupport.fitQuality`). Exports the user sets up still report the problem as before.
- Code: `EditorController.removeClips / duplicateClips / setClipsMuted / setClipsSpeed / matchLook / groupRun / inTimelineOrder`, `ProjectTimeline.picked`, `lib/ui/pick_bar.dart` (`PickBar`, `showPickSpeed`).
- Tests:
  - Flutter `pick_clips_test.dart` (10): timeline order; delete with its transition and selection repair, one undo; duplicate as a block after the last pick, with the joins between them and the gap dropped; mute videos only; speed for videos only, with curves ended and photos kept; match look (filter, colour, grade with LUT, effects; effect keys dropped, other keys kept); group needs gap-free neighbours; the timeline ticks and taps; the bar's enabled buttons and callbacks; the speed sheet.
  - Kotlin `ExportQualityFitTest` (2): step down to the best accepted preset; never below smaller, never with an explicit bitrate, only ever down.
- Checked on the emulator, 2027-01-02 (PickCheck project: one 8 s clip cut into four coloured 2 s clips, the first with Mono, a vignette and +0.2 exposure; scratchpad `pickqa/make.py`):
  - Select ticked clip 1. Tapping clip 3 gave "2 of 4 picked", with Match look on and Group off (they aren't neighbours).
  - Match look gave clip 3 Mono, the vignette and +0.2 exposure in `project.json`. Speed 2× made both 1.0 s (project 8 → 6 s).
  - Duplicate put copies of clips 1 and 3 after clip 3, picked. Group on those two neighbours made one 2.0 s group, after the quality fix above. Before it, the render failed with the encoder message.
  - Delete of the group plus clip 1 left 3 clips, and one Undo brought both back.
- Not checked on the emulator: Mute (unit-tested), and picking on the phone. Only main-track clips can be picked; text, stickers, layers and sounds are one at a time. (Moving picked clips together came later: see "Moving picked clips together".)

## Built: Linked audio/video (2027-01-02)

- **Extract audio** now links the new sound to its clip (`AudioClip.link`: the clip id and the footage it was taken from; written only when set, so older projects load unchanged). Both tiles show a small chain icon.
- A linked sound follows its clip through every edit, as part of the same undo step:
  - **Move** (drag, reorder, gaps), **trim** either edge, ripple from clips before it: the sound takes the clip's footage range and start.
  - **Split** or **duplicate** the clip: each new piece of the same footage gets its own linked copy of the sound. Split halves stay on one row. (A freeze frame is a still, so it gets no sound; the part after it keeps its own.)
  - **Delete** the clip (one or several picked): its linked sound goes too.
  - When its row is taken at the new place, the sound moves to a free music row.
  - While the clip plays at another speed or on a speed curve, the link rests: the sound stays where it is until the clip plays at 1× again. Reverse swaps in new footage, so the link rests there too (Undo wakes it).
- On the sound itself: no drag, no trim handles, no long-press move; the panel reads "Sound of clip N · moves and trims with it". **Unlink** (first in the sound dock) makes it a normal music clip; Undo links it again. Splitting the sound gives two free halves (a message says so); a duplicate of it is free too.
- **Restore sound** on the clip unmutes it and removes the sound taken out of it, in one step (it only cleared the mute before, leaving the copy playing too).
- Code: `lib/domain/audio_link.dart` (`AudioLink`, `linkedPlacement`, `clipsWithLinkedSound`, `followLinks`, run at the start of `EditorController._commit`), `EditorController.unlinkSound / restoreClipSound`, link icons and locked sound tiles in `timeline.dart`.
- Tests: Flutter `audio_link_test.dart` (10): JSON; follows trims, ripples, moves and undo; split keeps a sound per half on one row; duplicate copies it and delete removes it; rests while retimed; Unlink; Restore sound in one step; sound split and duplicate are free; a taken row moves the sound to a free one; timeline icons and no trim handles while linked.
- Checked on the emulator, 2027-01-02 (LinkCheck: an 8 s clip in four 2 s colour blocks, each with its own tone, 300/500/700/900 Hz, cut into two 4 s clips; scratchpad `linkqa/make.py`, `check.py`, `edges.py`):
  - Extract audio on clip 1: link icons on both tiles. Split at 2.2 s gave two linked sounds on one row.
  - Dragging the red half to the end, then trimming 0.6 s off the green half's start: both sounds took their clips' new footage and places in `project.json`.
  - The export (9.6 s, with a 2.2 s gap) was checked every 50 ms. The tone heard matched the colour on screen everywhere except the three windows straddling a cut. At each cut the tone changes within one frame of the picture (−5 to +27 ms), the same as inside the clip's own, unlinked sound.
  - Dragging the linked sound did nothing. After Unlink the icons went, the handles came back and the drag moved it.
  - Restore sound on the red clip unmuted it and removed its sound; one Undo brought both back.
- Not checked: on the phone; voice-lane sounds are never linked (Extract audio always lands on music).

## Built: Track lock (2027-01-02)

- Tap a row's label at the left of the timeline (V1, V2…, A1…) to lock it; tap it again to unlock. A locked row shows a small lime lock under its label and a dark hatched cover.
- On a locked row nothing can be picked, dragged, trimmed or long-pressed. A tap on it says "A1 is locked. Tap A1 at the left to unlock it." The timeline still scrolls when a swipe starts on it.
- Locking the row of what is selected clears the selection; locking V1 while picking stops picking. **Add media** says V1 is locked instead of opening the picker.
- Carried clips and sounds skip locked rows as drop targets. New sounds and layers (Add audio, Extract audio, Move to layer…) skip locked rows when choosing one.
- Every edit is checked once, in `EditorController._commit`. An edit that would change anything on a locked row is refused and the screen says which row. This covers tools that change many things at once too, such as the transition panel's **Apply to all** (on a locked V1) and deleting a clip whose linked sound sits on a locked row. Titles are not part of V1, so text on a locked V1 clip stays editable.
- A linked sound still follows its clip onto or along a locked row: it is part of the clip. Lock V1 to hold both.
- When a row empties and the rows below close up, a lock moves with its row's content (A2 locked becomes A1 locked). A lock on a row that no longer exists is dropped. Locks are saved in `project.json` (`lockedTracks`, only when set) and each lock or unlock is an undo step.
- Code: `lib/domain/track_lock.dart` (`TrackLock`: keys `video`, `overlay:N`, `music:N`, `voice:N`; `label`, `check`, `prune`), `PikoProject.lockedTracks`, `EditorController.toggleTrackLock / refusal / refusals`, `ProjectTimeline.onToggleLock / onLockedTap` with `_lockCover` and `_LockHatch`.
- Tests: Flutter `track_lock_test.dart` (9): labels match the timeline's; saved and unknown keys dropped; a locked row refuses edits and names itself, the next row stays free; V1 lock keeps clips but not titles; new sounds skip locked rows; a linked sound follows onto a locked row; undo, redo and pruning; the lock follows when rows close up; the timeline shows the lock, covers the row and reports taps.
- Checked on the emulator, 2027-01-02 (LinkCheck project): tapping A1 locked it (lock icon, hatching, message; `project.json` saved `music:0`). A tap on its sound gave the locked message and selected nothing; a drag moved nothing. Locking V1: a tap on a clip and the Media button both gave the V1 message. A swipe starting on the locked V1 row scrolled the timeline. Unlocking both removed the key and clips selected again.
- Not checked: on the phone; the text and sticker rows can't be locked.

## Built: Motion trail effect (2027-01-02)

- New effect in the stack, **Stylized → Motion trail**. Moving things leave copies that fade; still parts of the picture don't change.
  - **Length** (0–100): how much of the trail stays each 1/30 s, from none up to 95%. The fade runs on time, not frames, so a trail lasts as long at 24, 30 or 60 fps, and a dropped frame fades as much as the frames it stands for.
  - **Glow**: 0 gives soft ghosting (an average with the trail), 100 gives bright streaks (only what is brighter than the trail shows). Both sliders can be keyed like other effect settings.
- Engine: `TrailFx` (`TrailFx.kt`) is the one stateful effect. It keeps the last frame it drew in a texture and blends each new frame with it (shader `trail` in `ShaderLib.DEFS`, so the Dart/Kotlin registry test still pairs them). A seek backwards, or a jump of more than 0.25 s, starts clean. A repeated timestamp (a redraw while paused) shows the same frame again without building up.
- Fix found on the emulator: in 8-bit, a faint ghost at about 10/255 rounded back to itself every frame (10 × 0.95 = 9.5 → 10), so the whole path stayed faintly lit. Each frame now also pulls the trail one level closer to the picture, so it always clears.
- Tests: Kotlin `TrailTest` (4): fade per frame at amounts 0, 0.5 and 1; the same fade per second at 30 and 60 fps, and for a dropped frame; start/repeat/continue rules; the shader is neutral at amount 0 and always closes in. Flutter `effect_stack_test` pairs the new id with its shader.
- Checked on the emulator, 2027-01-02 (TrailCheck: a white square gliding 9 px a frame over black, above a still grey bar; scratchpad `trailqa/make.py`, `check.py`). Motion trail at Length 100, Glow 50; `project.json` saved `{"id":"trail","a":1.0,"b":0.5}`. The preview showed the streak behind the square while playing.
  - The export: once the square has passed a point, that point keeps 0.94–0.95 of its value each frame (237 → 224 → 212 …, the 0.95 fade minus one level). The grey bar stayed at exactly 125 in all 120 frames, black stayed 0, and the first frame had no trail. On the last frame the trail is 0 everywhere the square passed more than about 50 frames earlier.
- Not checked: on the phone; Glow at 0 or 100 (the measured decay is the same in both modes behind a moving bright object, by design). In the preview, a trail builds up only while playing: scrubbing to a frame shows it without the frames before.

## Built: Moving picked clips together (2027-01-02)

- **Move here** in the pick bar (second button) moves every picked clip, in timeline order, as one block to the cut nearest the playhead: the start of a clip, or the end of the project. One undo step; the clips stay picked.
  - Inside the block there are no gaps: a gap before a picked clip closes. Clips left behind keep their gaps.
  - Joins between picked neighbours stay; a join a moved clip leaves behind goes (as with any reorder).
  - Linked sounds go with their clips; other sounds stay where they are.
  - Off when every clip is picked. When the block is already at that cut, the message says to put the playhead on another cut.
- Code: `EditorController.moveClips(ids, atMs)`, `PickBar.onMove` (key `pick-move`).
- Tests: Flutter `pick_clips_test.dart` now 11: to the end with their dissolve, to the start with the gap closed inside the block, to a middle cut dropping the join left behind, and the no-change cases; the bar test covers the new button (off with nothing or everything picked).
- Checked on the emulator, 2027-01-02 (LinkCheck: green clip after a 2.2 s gap, the blue/yellow clip, then the red clip with its linked sound at 7.377 s). Picked green and red, put the playhead near the end, tapped Move here: the order became blue/yellow, green, red, and the gap was gone (project 9.6 → 7.4 s). The red clip's linked sound moved to 5.185 s, its clip's new start, while the unlinked sound stayed at 3.771 s. One Undo restored order, gap and sound.
- Not checked: on the phone. Clips still can't be dragged as a group with a finger; Move here is the way to move several.

## Built: Text items on their own row (2027-01-02)

- **Text** in the main dock now adds a text item at the playhead: 3 s long (less near the end), on a **Text row** above the clip-text row, over whatever clips are there. Several can be up at once; a new one at a busy moment lands lower on the picture so it doesn't hide the last.
  - Overlapping items stack in lanes on the row. The renderer deals them into the same lanes (start time, then id), one text layer per lane.
  - Tap a tile to open its panel: Split at the playhead, Duplicate (right after it if it fits, else on top and lower), Delete, then the usual text tabs: Edit, Templates, Font, Style, Color, Animation, Keyframes, Duration. Drag the words on the preview to place them; the size slider works too.
  - Once selected, drag the tile to move it, or its ends to trim it. It stays inside the video; trimming the front keeps keyframes on the same moments.
  - The ◆ quick key works on the open text item.
  - Split gives the in-animation to the first half and the out-animation to the second, so the pair plays like the one before.
  - Adding happens inside the panel's edit, so Cancel removes a just-added item; Done and any timeline drag is one undo step.
  - The clip dock's button is now **Clip text**: the old per-clip title, which moves, trims and splits with its clip.
- Model: `TextItem {id, startMs, title}` in `lib/domain/text_items.dart`. The title is timed from the item's start: source range 0..duration, keys in ms since the start. `PikoProject.texts`, saved as `texts` only when there are any, at most 50. `textLanes` sets the lane order.
- Code:
  - `EditorController.addTextItem/updateTextItem/dragTextItem/removeTextItem/duplicateTextItem/splitTextItem/textItem`. `updateTitle(id, …)` also edits a text item by id, so `TextPanel` and `titleKeyTarget` work on a stand-in clip.
  - `TextPanel.time` holds the item's Duration tab (`TextItemTime`).
  - Timeline: `_RowKind.texts` and a shared `_laneTile` (stickers use it too); keys `texts-row`, `text-tile-<id>`, `text-slot-<id>`.
  - Kotlin `TextPlan.read` deals rows; `TextPlan.spec` builds a `TitleSpec` from any title map, and clip titles now use it too. Text layers are drawn over stickers at composition level.
- Tests:
  - Flutter `text_items_test.dart` (13): JSON, refusals, lanes, spanning keys, add/clamp, drag, updateTitle routing, split, duplicate, a locked row elsewhere, and the row/tile/trim widgets.
  - Kotlin `TextPlanTest` (8): windows, lanes, id tie-break, end cut, keys timed from the start, style and letters, bad input.
- Checked on the emulator, 2027-01-02 (TextCheck: 6 s plain grey clip).
  - Text added ALPHA at 0–3 s; dragged it up on the preview; the preview drew it.
  - Text again at the same time: a second lane, lower on the picture; both drawn at once. Dragging its tile moved it to 0.965 s.
  - Export: ALPHA white in exactly frames 0–89 (0–3.000 s); the second text in frames 29–118 (0.967–3.967 s), no gaps. Frames at 0.5, 2.0, 3.5 and 5.0 s showed ALPHA only, both, the second only, and neither.
  - Tapping the tile reopened the panel. Split at 0.965 s made 0–0.965 + 0.965–3.0 s, and one Undo put it back.
  - A pushed item at 1 s with x keys −0.6→0.6 over its first 2 s exported centred at 2.0 s, at −0.49/+0.49 of half-width at 1.0/3.0 s, moving in even steps, then held.
- Not checked: on the phone; typing with a real keyboard (adb typing dropped letters still being composed when the keyboard closed; the field is the same one clip titles use).
- Not built for text items: motion tracking and text on a drawn path (both still work on clip text); locking the Text row; moving items when clips before them are removed (they keep their time, like stickers).

## Built: Motion blur for video layers (2027-01-02)

- A layer's **Keyframes** tab now ends with the **Motion blur** slider (Off to 100%), the same control clips have. It counts as moving with keyed position, scale or turn, or a slide or zoom in or out; fades and opacity keys don't. The note under the slider says which.
  - Saved as `blur` on the layer only when on. Split, duplicate, moving tracks and Replace media keep it. Dragging a clip from V1 to a layer track, or a layer down to V1, carries the amount both ways.
- Native:
  - With blur off, the compositor places a layer as before.
  - With it on, the layer places itself: `LayerBlurFx`, the last pass of its own effect chain, draws it onto a clear canvas-sized frame, averaged over the shutter like clip blur (up to 48 reads, one per 1.5 px of travel, jitter for whip moves). The compositor then lays that frame over 1:1 at the layer's opacity (`PikoOverlayCompositor.canvasSettings`).
  - Layers carry straight alpha, so colour is averaged weighted by alpha: a smeared edge stays white, not grey.
  - Shutter reads before the layer starts or after it ends use its first and last frames, so a slide-in doesn't smear in from a place it never shows.
  - Shared with clip blur: `MotionBlur.curve` (inverse placement through shutter start, middle and end) and `MotionBlur.taps`. `LayerBlur.pose` builds the layer's matrix from its pose (size, clockwise turn in pixel space, centre). Reads are counted from how far the layer's own corners travel.
- Tests:
  - Kotlin `LayerBlurTest` (8): the matrix spans the layer's rectangle; a turn is clockwise and keeps pixel lengths on 16:9; a still layer reads once at its place; a slide spreads over a centred shutter with the expected read count; a fast spin hits the cap and jitters; `blur` payload checks; the matrix follows the pose and stays inside the layer's window; shader alpha weighting. `MotionBlurTest` (10) still passes after the refactor.
  - Flutter `motion_blur_test.dart`, 3 more: JSON and payload only when on, undo, range checks; what counts as a move; the layer slider and its notes. `cross_track_test.dart`, 1 more: blur goes V1 → V2 → V1.
  - Full suites: Kotlin 428 pass. Flutter 779 pass, 1 failed: a temp-folder delete race in `caption_translation_test` teardown (Windows said the folder wasn't empty). It passed when rerun with the changed files (49 pass, after the carry-over change).
- Checked on the emulator, 2027-01-02 (LayerBlurCheck: grey 4 s clip with a white 320 px square layer, turned 30°, keyed to slide its centre from x −0.6 to +0.6 between 0.5 and 1.5 s; scratchpad `lblurqa/make.py`, `check.py`):
  - Exported once with blur off. Then in the layer's Keyframes tab the slider read Off with the "Smears the layer" note. Set it to 100%: `project.json` saved `"blur": 1.0`, keys unchanged. Exported again.
  - Still frames (before 0.47 s and after 1.53 s) match the blur-off export: mean difference at most 0.10 grey levels, 99.9th percentile 4. So the self-placement, turn included, lands where the compositor put the layer.
  - Moving frames (0.73, 1.0, 1.27 s): the left edge ramps over 62.0–62.2 px against 0.8 px without blur; a 1/15 s box shutter at 1152 px/s predicts 61.4 px. The centre stays within 0.1 px and total brightness within 0.1%.
  - The paused preview at 1.3 s showed the smeared layer.
- Not checked: on the phone; layers with masks, green screen or cut-outs under blur (they run earlier in the same chain, so they should blur along); export time on a real GPU. On the emulator the blurred export took noticeably longer (software GL, one extra canvas-sized pass per blurred layer).
- Not built: motion blur for text and stickers (drawn by the text layer, not a GPU pass).

