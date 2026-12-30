# Piko development log

## Milestone 0: toolchain and first native editing slice

### Host setup

- Windows 11 x64; 16 GB RAM.
- Flutter 3.50.3 stable and Dart 3.14.3, installed at `C:\tools\flutter`.
- Eclipse Temurin JDK 21.0.13.1+2 at `C:\tools\jdk-21.0.13.1+2`; configured specifically for Flutter so the existing Java installation is preserved.
- Android SDK accessed through `C:\tools\android-sdk`, a junction to the existing `%LOCALAPPDATA%\Android\Sdk`. This avoids spaces in SDK tool paths without moving the existing SDK. Command-line tools 22.0, API 35 and 36 platforms, build tools 36.0.0, platform tools, NDK 28.2.13676358, CMake 3.22.1, emulator 37.3.10, and an Android 15 / API 35 x64 system image are installed.
- `piko_api35` virtual device. Hardware virtualization was verified and the emulator booted.
- VS Code Flutter and Dart extensions installed. `.vscode` points to the local Flutter SDK.
- Flutter analytics disabled. No AI or backend credentials are needed.

### Implemented

- Android and iOS Flutter scaffolding named `piko`.
- Dark Material 3 design system and responsive project library.
- Named project creation with landscape, portrait, or square framing.
- Versioned project documents, serialized autosave, and last-good backup recovery.
- Immutable video assets and source-range-based timeline clips.
- Trim, split, reorder, remove, undo, and redo.
- Android system video picker and project-owned media copies.
- Native metadata probing and real frame thumbnails.
- Media3 CompositionPlayer preview and Transformer MP4 export from the same composition builder.
- Android gallery publication, export cancellation, and share sheet.
- Tests for timeline boundaries, non-destructive edits, history, serialization, write failures, and backup recovery.

### Verified

- `flutter doctor -v`: no issues found with the configured toolchain.
- `flutter analyze --no-pub`: no issues found.
- `flutter test --no-pub --concurrency 1`: all 14 tests passed.
- `flutter build apk --debug --target-platform android-x64 --no-pub`: successful. The APK is at `build/app/outputs/flutter-apk/app-debug.apk` and targets x64 Android emulators. A phone build selects its device ABI through `flutter run`, or use the default universal debug build command in the README.
- Created a project through the app, selected two real videos through Android's photo picker, and generated real thumbnails and native preview frames.
- Trimmed one source from 702 to 3335 ms, split it at source time 2110 ms, and reordered the resulting clips around the second source. Verified the saved JSON after move, undo, and redo.
- Reopened the saved project after stopping the emulator and reinstalling the updated APK with its application data preserved. All three clips and source ranges survived.
- Exported the edited project through Media3 to `Movies/Piko` and opened the resulting video in Android's Gallery `MovieActivity`.
- Started and cancelled an actual export. The editor became available again, the private partial MP4 was removed, and the existing gallery export was preserved.
- Completed another export after cancellation with the dedicated Transformer thread, opened it in Gallery, and rechecked the output MP4 track headers and duration.
- Independently inspected MP4 track headers: 1920 × 1080 H.264 (`avc1`), MPEG-4 audio (`mp4a`, requested as AAC), movie duration 10.1985 s, audio duration 10.176 s, video duration 10.19847 s. The planned timeline was 10.174 s; the movie differs by 24.5 ms, less than one source frame.

The media result and screenshots are in [docs/validation](docs/validation/README.md). This verifies a narrow SDR editing slice on an emulator; it is not certification of all formats, frame accuracy, audio sync, HDR, or device performance.

The native proof exposed a stale decoder-release error during rapid timeline replacement. Preview now creates a player for each revision, removes listeners before retiring its predecessor, and keeps callbacks scoped to the active player/view. The transport reports requested playback state so pause remains available during buffering.

Export cancellation also exposed a blocking codec-cleanup path on Android's main thread. Transformer now has a dedicated handler thread for its complete lifecycle, with Flutter results delivered on the main thread and file publication on a separate worker. Cancellation was repeated successfully with this arrangement.

### Tooling notes

Flutter 3.50 Material widgets come from `package:material_ui/material_ui.dart`. File Picker 13 uses the static `FilePicker.pickFiles` API and returns a list. Media3 modules are pinned together at 1.11.1; `CompositionPlayer` is experimental and needs regression checks when upgraded.

Interrupted SDK downloads were retried using official Google archives. The installed packages are registered with the Android SDK manager; API 35's archive matched Google's published checksum. The original SDK location and the existing system Java installation were preserved.

### Platform boundaries

Android requires API 29+. Native playback/export depend on device hardware and format support. iOS has application scaffolding only and has not been built or tested. iOS native media support requires AVFoundation and a macOS/Xcode development environment.

### Not yet implemented

Multiple added audio clips/tracks, recording, text, transitions, color tools, keyframes, proxies, cloud services, and AI. Video uses a sequential clip strip with global scrubbing; it is not yet a scalable multitrack timeline. Undo history is session-local, while the resulting project edits persist. Imported copies are retained for undo and are removed when the project is deleted; unused-media cleanup is deferred. One independent imported audio clip was added in the following milestone.

### Known limits

- Foreground export only; no background service or interrupted-export resume.
- No frame-accuracy claim, HDR fidelity claim, or professional performance claim.
- The software-rendered emulator dropped preview frames and took substantially longer than real time to export. Preview setup and source seeks can also be slow on this host. Physical Android hardware, audio monitoring, and thermal/battery behavior remain untested.
- Storage checks are basic; large files and long exports need device validation.
- No missing-media relink UI yet; native errors preserve the project and originals.
- Debug builds use debug signing. No store-ready identifiers, signing, or distribution are configured.
- A modern emulator plus IDE and compiler can exhaust a 16 GB machine. Gradle is limited to 2 GB heap and two workers; run Flutter tests with concurrency 1.

### Run and verify

See `README.md` and `scripts/piko.ps1`. The acceptance path is: create project → import two short SDR H.264 videos → trim a clip → split another → reorder → undo/redo → leave and reopen → preview → export → play the MP4 from `Movies/Piko`.

### Next milestone

Validate the basic workflow on a physical Android phone, especially mixed orientations, non-keyframe seeks, clips without audio, cancellation/background behavior, and preview/export timing. Add voice-over recording into the independent audio track before connecting any AI provider.

## Milestone 1: independent imported audio

### Implemented

- One project-owned music/narration file, separate from the sequential video clips.
- Source trim, start position, added-audio volume/mute, and original-video volume/mute.
- Apply the mix as one undoable revision; replacement and removal also support undo/redo and autosave.
- Schema 2 persistence with schema 1 migration preserving video timing and full original sound.
- Video determines duration. Shortening video keeps the stored audio range intact, while native playback/export only includes its intersection with the video.
- Shared Media3 audio sequence, silence gaps, and gain processors for preview/export; no new runtime dependencies. JUnit is used for native frame-boundary tests.
- A PCM frame window enforces added-audio source-out when a decoder packet crosses it, including reset after preview seeks.
- Export releases preview decoders and restores preview afterward, reducing simultaneous codec and surface-buffer demand.

### Verified

- Static analysis is clean; all 21 Flutter tests and all five native JVM tests pass. Native tests include whole-frame limits, seeking/restarting, 44.1 kHz fractional frames, empty drain buffers, and byte preservation.
- Android x64 debug APK builds and installs on the API 35 emulator.
- Imported an actual 12-second WAV through Android's file picker; applied trim, placement, and gain through the UI. Inspected saved JSON after undo/redo and reopened the project with those settings intact.
- Exported a real 1920 x 1080 H.264/AAC MP4. Independent AAC decoding found a 440 Hz tone at the expected gain, silence outside the selected range, onset 8 ms after the chosen start, and ending 14 ms after the chosen end. The previous 114 ms decoder-buffer tail is removed.
- Preview restored after export, accepted a seek to approximately 4 seconds, and played past the audio end to 8.73 seconds without a native playback error. Software rendering dropped frames.
- Started and cancelled another audio export. The partial cache file was removed, existing gallery outputs remained, and preview restored at its previous position.

See [audio verification](docs/validation/audio.md) for fixture details, measured durations, screenshots, and repeat commands. Container duration was 10.198 s against a 10.174 s video timeline; decoded audio duration was 10.1341 s. These measurements cover this fixture and do not certify frame accuracy or perceptual sync.

### Scope

Android only; iOS remains scaffolded. The track holds one imported audio clip. Recording, multiple clips, loops, fades, ducking, normalization, and real waveform analysis are deferred. Changes apply together rather than providing live mix adjustments. Physical-device sound monitoring and preview/export sync remain required before production use.

### Next task

Validate listening, source formats, and lifecycle behavior on a physical Android phone, then add voice-over recording into this audio track. No phone was connected during this milestone.

## Milestone 2: shared timeline and voice takes

### Implemented

- Time-aligned video, music and voice lanes with one ruler, zoom, horizontal scrolling, and a shared playhead.
- Tap video to select/seek, hold to reorder, and drag music/voice placement in 100 ms steps with one undo entry per drag.
- Add music / Record voice entry points inside empty lanes; selected video tools wrap instead of hiding in a long horizontal toolbar.
- A separate imported or recorded voice take with independent trim, gain, placement, removal, history, and project-owned storage.
- Foreground AAC/M4A recording using `record` 7.2, explicit microphone permission, stop/use/discard, automatic stop on focus loss or video end.
- Schema 3 migration retaining schema 1/2 video/music edits. Preview and export mix both audio lanes through the shared native composition builder.

### Verified

- Static analysis is clean. All 25 Flutter tests and all five native JVM tests pass. The Android x64 debug APK builds and installs.
- Created a separate QA project through the app and imported the two Flutter sample videos plus the generated music fixture. Existing user projects were preserved.
- Android requested microphone permission only after Start recording. With the emulator's host microphone disabled, capture stopped when Home was pressed. Returning to Piko showed a ready take; Use this take imported a real 22,346-byte AAC/M4A asset with 1195 ms metadata duration. Independent decoding produced 1.19467 s of virtual-input audio.
- Dragged the voice to 900 ms without moving music. Held and dragged video to change its order. Inspected saved JSON after undo/redo; leaving and reopening retained all three lanes.
- Exported video with music and the recorded take, then decoded both streams without errors.
- Imported a separate controlled 880 Hz voice fixture and exported again. Independent analysis confirmed simultaneous 440 Hz music and 880 Hz voice, and the voice signal disappeared after its source ended. The 1920 x 1080 output had 11.577 s container duration against an 11.578 s planned timeline.
- A widget regression test keeps Add music / Record voice visible on a 40-second timeline; those actions no longer sit at the middle of a long empty lane.

See [multitrack verification](docs/validation/multitrack.md) for measurements and captures. Recording QA used virtual emulator input; no laptop microphone audio was captured. Enable the emulator host microphone using the README command to record your own voice.

### Boundaries

One sequential video lane, one music clip, one voice clip. Arbitrary video compositing, multiple clips per audio lane, waveforms, meters, live recording over preview, and take audition remain future work. iOS is still scaffolded only. Physical microphone quality, latency, interruptions, and perceptual sync need phone validation.

### Next task

Validate recording and mixed playback on a phone, then add clip transforms and text overlays with preview/export parity.

## Milestone 3: clip transforms and timed titles

### Implemented

- Per-clip clockwise quarter-turn rotation, 50–300% zoom, horizontal flip, source-edge crop, and canvas position.
- One title per clip with editable text, size, white/yellow/black color, bold, dark background, placement presets, precise position, and timing.
- Staged sheets with Apply/Cancel, common controls first, and expandable advanced controls. Applying creates one undoable edit and native preview reload.
- Schema 4 migration preserves existing video, music, and voice. Transforms and source-anchored title times survive trim, split, reorder, undo/redo, and reopening.
- The shared native composition builder applies transforms per clip and titles after final framing. Titles remain upright when footage rotates. One timed text texture handles sequential titles without growing the GPU sampler count per clip.

### Verified

- Static analysis is clean. All 30 Flutter tests and eight native JVM tests pass.
- Android x64 debug APK builds and installs on the existing emulator with application data retained.
- Applied crop, rotation, zoom, position, and a 1–3 second title through the actual UI in a separate QA project. Inspected schema 4 JSON after Apply, undo, and redo; reopened and relaunched with edits preserved.
- Native preview showed the transformed quadrants and upright title at 2 seconds. Preview restored after export and hid the title after its end.
- Exported a 4.000-second, 1920 × 1080 H.264/AAC MP4. Independent decoding checked all 120 video frames: transformed bounds and quadrant orientation matched predictions, and title pixels appeared on frames 30–89 only, exactly `[1.000, 3.000)` seconds for this fixture.

See [visual verification](docs/validation/visuals.md) for settings, screenshots, decoded metrics, and the repeat script.

### Boundaries and next task

Android only; one static title per clip. No animated titles, keyframes, arbitrary fonts, automatic captions, transitions, or color grading yet. Physical-device performance, mixed orientations, and preview/export parity across portrait/square projects still need validation. Next creator tool: basic exposure, contrast, and saturation with a simple reset and the same preview/export path.

## Milestone 4: basic clip color

### Implemented

- A Color tool for the selected video clip: exposure, contrast, saturation, warmth, and Reset.
- Short explanations beside each control; neutral at zero. Apply saves one revision and reloads native preview; Cancel discards the draft. Reset is staged until Apply.
- Schema 5 migration retains existing video, music, voice, transforms, and titles. Color follows the source through split, trim, reorder, undo/redo, and persistence.
- Shared Media3 color effects for preview/export, applied before framing and titles. Exposure uses working RGB gain, warmth balances red/blue, contrast has bounded strength, and saturation supports full grayscale. Neutral settings add no effects.

### Automated verification

- Static analysis is clean. All 35 Flutter tests and 11 native JVM tests pass.
- Tests cover schema 1–4 migration, audio/visual preservation, finite/range validation, bridge payloads, no-op history, split/trim/reorder, save/reload, staged Reset/Cancel/Apply, exposure stops, and native input rejection.
- Android x64 debug APK builds and installs with application data retained.

### Scope

Static per-clip adjustments on Android. Warmth is a creative color balance, not calibrated temperature or camera white balance. No curves, scopes, masks, LUTs, selective color, or grading keyframes. Physical-device performance, HDR behavior, and mixed-source color management remain unverified.

### Native preview/export verification

- Created an isolated, seeded five-segment chart project with neutral, exposure, contrast, grayscale, and warmth segments. Existing projects were retained.
- Moved all four sliders through the actual UI and verified the exact saved values; undo restored the original color. Applied Reset on the exposure segment and undid it. Force-stopping/relaunching retained all final settings, framing, and the title.
- Exported a real 1920 × 1080, 5.000-second MP4. Both streams decoded without errors, including all 150 video frames. Patch measurements at each segment midpoint confirmed brighter exposure, reduced contrast, grayscale, and warmer red/blue balance. Contrast's surrounding canvas remained black and the title retained white.
- Patch medians in native preview and export differed by at most four RGB levels across all five segments.

See [color verification](docs/validation/color.md) for fixture construction, screenshots, measurements, and repeat commands. Exposure uses gain in the verified SDR working RGB space; it is not a calibrated camera exposure control.

### Next task

Physical Android preview/export and color checks remain a reliability priority. The next creator tool is independent music/voice fades, followed by transitions and keyframes.

## Milestone 5: music and voice fades

### Implemented

- Independent fade-in/out controls for music and voice inside the sound-mix sheet, with readable durations, Reset, Cancel, and explicit Apply.
- Linear ramps bounded by 10 seconds and source length. Requests stay saved through trims and placement changes; effective ramps shorten proportionally when their sum exceeds the audible range.
- A clear fit explanation in the sheet and a fades indicator on populated timeline lanes.
- Schema 6 migration from schemas 1–5 retains existing media, edits, gain, color, transforms, and titles; legacy fades default to zero.
- Shared native Media3 gain automation multiplies fade shapes by each clip's chosen volume. Ramps follow clip-local time and audible end, while the existing PCM frame cap prevents decoder tails. No new runtime dependencies.

### Verified

- Static analysis is clean. All 41 Flutter tests and 16 native JVM tests pass. Android x64 debug APK builds and installs with project data retained.
- Applied both music sliders, inspected exact saved values, and undid them without changing voice. Applied voice Reset and undid it without changing music.
- Voice requested 2-second in/out ramps on a 3-second audible range; the UI retained those requests and displayed effective 1.5-second ramps.
- Preview played and accepted a seek to 2.5 seconds without a native playback error. Reopening after a full app restart retained both tracks' requested fades.
- Exported a real 5-second 1920 × 1080 MP4 with independently placed 440 Hz music and 880 Hz voice tones. Both streams decoded successfully. Eleven measured windows matched predicted gain envelopes with maximum absolute errors of 0.00905 for music and 0.01301 for voice.

See [fade verification](docs/validation/fades.md) for fixtures, screenshots, decoded measurements, tolerances, and repeat commands. Decoded AAC output was approximately 44 ms shorter than the container; sample accuracy and perceptual sync are not claimed.

### Boundaries and next task

Android only; linear fades for the single music and voice clips. Original-video fades, multiple audio clips, fade-curve choices, ducking, and keyframes remain future work. Physical-device listening, preview seeks, and interruption behavior need validation. Next creator tool: video crossfade transitions, followed by keyframes.

## Milestone 6: adjacent video transitions

### Implemented

- Join buttons in the video timeline open staged Cut / Cross Dissolve controls, duration, effective overlap, Reset, and Apply. Fully overlapped short clips retain selectable timeline tiles.
- Requested dissolves up to 2 seconds, fitted to the neighboring footage without triple overlaps. Timeline length, seeks, original-audio ramps, and export duration use the same fitted schedule.
- Schema 7 migration retains earlier media, visuals, titles, music/voice placement, and fades. Transitions participate in autosave, undo/redo, split, trim, reorder, removal, and reopening.
- Two alternating native video lanes blend footage, titles, and original sound. Music and voice retain their independent timing and fades, bounded by the shortened project.
- Transition preview/export use Media3's newer frame processor. The legacy multi-input graph does not support seeking. The matching upstream JNI helper is built from source using the already installed Android NDK and CMake; all-Cut projects keep the earlier native path.

### Verified

- Static analysis is clean; all 49 Flutter tests and 26 Android JVM tests pass.
- Applied two 1-second dissolves through the emulator UI, shortening a three-clip timeline from 9 to 7 seconds. Cut/undo/redo/undo changed join counts 1/2/1/2 while retaining all source edits, music/voice placement, gains, and fades. Reinstalling retained the saved project.
- Paused preview seeks reached both blended joins and the blue/green-only regions. Pixel measurements allow for Android's BT.709-to-sRGB display conversion. This software emulator took 5–14 seconds per seek under development load; phone performance remains unverified.
- A real 7-second, 1920×1080 H.264/AAC export decodes to all 210 frames. Every frame's center follows predicted blend weights with maximum channel error 3.67/255; selected frames verify both overlapping titles. Twelve measured audio windows covering five generated tones match predicted envelopes with maximum normalized gain error 0.03976.
- The encoder handoff waits for composition end and all accepted composite packets' frames before sending EOS once. Native output inspection checks video-track duration independently of audio/container duration.

See [transition validation](docs/validation/transitions.md) for fixture settings, original screenshots, measurements, tolerances, and repeat scripts.

### Boundaries and next task

Android only; adjacent linear cross dissolves and Cuts. No transition browser, wipes, easing, arbitrary video layers, or animated keyframes yet. Physical Android performance, mixed orientation/HDR sources, and lifecycle behavior still need device validation. Next creator tool: basic position/zoom keyframes with readable start/end controls and matching preview/export.

## Milestone 7: preview efficiency and Motion

### Implemented

- Motion tool with staged Start/End zoom and position controls, linear timing, Zoom in / Pan right presets, Reset, Apply, and Remove. Static crop, rotation, flip, color and titles remain independent.
- Schema 8 migration and source-anchored keyframes that survive trim, split, reorder, save/reopen, undo and redo. Equal motion values do not create extra history. Removing motion retains the Start view.
- Half-width/half-height preview canvas and correctly scaled title rasterization; full-resolution exports. Identical paused-state events no longer rebuild the Flutter editor.
- Narrow normalization of equivalent 8-bit SDR color hints fixes the Media3 external-texture error seen on tagged BT.709 footage. Different color spaces, ranges, transfers and bit depths remain distinct.

### Verified

- Clean static analysis; all 55 Flutter tests and 34 Android JVM tests pass. Android x64 APK builds and installs while retaining projects.
- Applied Pan right, changed only the End zoom to 175%, and chose 0.5–2.5 seconds into a 3-second trim through the real UI. Saved source keyframes are 1000–3000 ms. A UI split at 1.5 seconds preserves the curve on both halves.
- Six-second cut export: 180 decoded frames, every frame checked against predicted marker bounds; maximum geometry error 2.5 pixels. Titles stay fixed and measured tone gains remain within 0.0232 of predictions.
- Five-second split-and-dissolve export: all 150 frames decode; 120 non-overlap frames have geometry error at most 2.55 pixels, allowing the SDK's one-frame secondary-input selection. Independent music/voice gains remain within 0.0464. Same-frequency original audio at cuts/overlaps is phase-ambiguous and separately reported.
- The original three-color transition regression passes all 210 frame checks and five-tone audio checks at full 1080p after the preview and color-hint changes.
- A four-seek software-emulator comparison took 19.64 seconds before and 17.23 after (about 12% less), with unchanged expected colors. This single development-load check is not a hardware benchmark; preview still takes several seconds to settle.

See [motion validation](docs/validation/motion.md) for settings, screenshots, plans, tolerances, and repeat scripts.

### Boundaries and next task

Android only; two linear keyframes for footage zoom/position. No keyframe graph, extra points, easing, animated grading/titles, or arbitrary video layers. Physical-device playback, mixed formats/orientations, HDR and interruption behavior remain reliability work. Validate the current creator tools on a phone before expanding keyframe complexity.

## Milestone 8: playback controls and export choices

Implemented live, coalesced slider scrubbing with a final-position flush, decoder scrubbing mode, revision-scoped player events, preparing/replay state, and Fast/Clear preview. Export now stages Smaller file / Balanced / Higher quality presets with independent 720p/1080p resolution and optional source/24/30/60 fps limits. Native encoder bitrate budgets and display-dimension checks follow the selected profile; settings do not change saved project metadata or edit history.

Static analysis is clean; all 60 Flutter and 41 Android JVM tests pass, and the Android x64 APK builds and installs retaining projects. On the API 35 software emulator, rapid bidirectional drags settled at the final 3498 ms target, Fast preview rendered the expected motion/title, end/replay worked, and background/resume retained a paused player. Real 720p/24 fps and 1080p/source exports pass independent decoded-frame, motion/title and audio checks. Frame caps apply across the composition: a per-item implementation initially exceeded 24 fps near a split and was replaced with a global packet limiter for multi-video exports. See [playback/export validation](docs/validation/playback-exports.md) for final files, measurements and repeat commands.

Physical-phone performance and audio listening remain unverified. Frame-rate limits preserve timestamps and can produce variable-rate MP4s; there is no optical flow, frame interpolation or constant-rate conversion. Only 720p and 1080p H.264/AAC are offered. Unsupported encoder settings fail instead of silently changing resolution. Next reliability work is a real-phone pass with mixed camera formats, longer edits, interruptions and storage pressure before adding more complex creator tools.

## Milestone 9: multiple music clips and voice takes

Schema 9 stores independent placement arrays with stable IDs and migrates schemas 1–8 without losing earlier edits. Music imports and recorded/imported takes append at the playhead. Every clip can be moved, trimmed, mixed, faded, split or removed independently. The shared timeline stacks overlaps into selectable rows, and the numbered lists expose all clip actions. Undo/redo and autosave include every placement. Splitting inside a fade retains its source-anchored curve; changing the edited clip's source range or fades retimes that clip only.

Native audio sequences pack disjoint clips with silence gaps and mix overlaps separately, sharing the same composition for preview and export. Every item retains independent clipping, gain, fade envelope and PCM frame cap. No additional dependency was required.

All 68 Flutter and 46 Android JVM tests pass; static analysis is clean and the APK builds. On the emulator, split music during a fade-in, independently changed another clip's trim/gain, dragged a voice take, and appended a sound through Android's picker. The resulting four-music/three-voice project exports a real six-second, 720p/24 fps H.264/AAC file with all 144 video frames. Seven decoded tone envelopes in 19 windows match the saved plan with maximum gain error 0.013903. See [multi-clip audio verification](docs/validation/audio-clips.md).

Physical-phone listening/performance, larger simultaneous mixes, mixed formats/sample rates and long edits remain unverified. Ducking, loudness normalization and recording over playback are not implemented.

## Milestone 10: audio waveforms and timeline trim handles

Music and voice now show real source waveforms from a cancellable background Android decoder, reused between placements and persisted in a validated private cache. Drawing uses the visible viewport and source trim rather than stretching the whole source. Silence remains visible as a baseline; preparing/unavailable states and Retry keep the rest of editing available. No package was added and project schema remains 9.

Lime edge handles trim source ranges directly, while the middle moves the sound. Snap on/off aligns nearby edits with the playhead, other sound edges and video boundaries. A live start/length readout, stable rows, millisecond free placement, accessible handle adjustments, zoom for short clips, and one undo revision per released gesture keep the interaction readable. Cancelled/stale gestures do not commit. Existing per-clip fade retiming rules still apply.

All 87 Flutter and 53 Android JVM tests pass with clean static analysis. Tests cover PCM encodings/channel peaks, bounded cache parsing and invalidation, sequential/cancelled requests, viewport drawing, trim constraints, snapping, history gestures and media-command ordering. Emulator checks and independently decoded waveform/export measurements are recorded in [waveform validation](docs/validation/waveforms.md).

Physical-phone listening, long-file extraction, mixed camera formats, storage pressure and background interruptions remain reliability work. These are source waveforms, not mixed-output meters or loudness analysis. The following milestone adds audio ducking with simple speech/music controls.

## Milestone 11: Voice balance

The MUSIC panel now opens a staged Voice balance sheet with Lower music during voice and Light/Medium/Strong reduction. It eases music down before voice takes and recovers afterward, holding through overlapping takes and short pauses. Muted/out-of-video takes and source ranges outside inherited voice envelopes are excluded. Music's current volume, fades and source edits remain independent; voice and original-video levels retain their chosen values. This follows take timing rather than detecting spoken content.

Schema 10 stores the switch and strength. Earlier schemas migrate with ducking disabled. Apply, undo/redo, atomic autosave and reopening retain the settings; equal Apply is ignored. Native preview/export share an immutable composition-time plan and multiply its gain into the existing music provider, with per-placement offsets and seek-safe sample lookup. No runtime dependency was added.

All 94 Flutter and 62 Android JVM tests pass and static analysis is clean. The focused tests include all previous schema migrations, presets/payloads, history, persistence, staged cancellation/Apply, a narrow-screen UI, voice interval merging, timing boundaries, split envelopes and seek-safe gain lookup. The APK builds and installs retaining existing projects. Native and emulator verification details are recorded in [Voice balance validation](docs/validation/ducking.md).

On the emulator, cancelled drafts retain the old schema-9 document, Apply migrates with all clip edits intact, one Undo/Redo restores off/on, and preview reaches Replay at the end. Independently decoded Strong-on and Off exports each contain all 192 expected 720p/24 fps video frames. Across 26 audio windows the mix matches the saved plan within 0.041288 normalized gain. Strong music holds measure 0.122669–0.127798 of the off level (−18 dB requests 0.125893), while original-video and voice changes between exports remain below 0.0005.

Physical-device listening/performance, long edits, mixed formats and interruption/storage-pressure testing remain the next reliability work. Loudness normalization, automatic speech detection and recording over playback remain future features.

## Milestone 12: clip speed

Video clips now have a staged Speed sheet with 0.5×/1×/1.5×/2× presets, Reset, resulting clip/video duration and Apply. Active speed is visible on the tool and timeline tile. Schema 11 saves it; schemas 1–10 migrate at 1×. Speed changes preserve source selections, motion/title anchors, requested transitions, music/voice placements and mixing choices. Undo/redo, split, trim and reopening retain speed. Source-aware splits enforce audible minimums and exclude dissolve spans after source-millisecond rounding.

Native preview/export use Media3's per-item SpeedParameters with pitch preservation. Video scheduling retains microsecond durations and gaps; existing transition requests remain whole milliseconds and fit the output footage. Motion and title windows map through source time, and original-audio caps/fades operate after time stretching. Independent audio remains at its chosen rate and placement, bounded by the resulting video length.

All 102 Flutter and 69 Android JVM tests pass; static analysis is clean and the debug APK builds and installs retaining projects. Focused checks include direct parity with the SDK's duration flooring and a 1000-clip fractional-timing case, earlier schema migration, presets, malformed inputs, history/persistence, split boundaries, titles/motion across speeds and seeks, and staged UI controls on a narrow screen. Actual emulator/source-clock/pitch verification is recorded in [clip speed validation](docs/validation/speed.md).

On the emulator, presets/Reset/cancellation and a single speed Apply/Undo/Redo preserve every source/mix field. Actual 720p/24 fps exports with all four speeds decode to 246 frames over 12.5 s of cuts and 228 over 11.75 s with three 250 ms dissolves. Source-clock colors and title visibility follow the retimed footage; marker geometry is within 1.556 pixels for cuts and 3.334 outside dissolves. All 35 checked audio windows retain the original 880 Hz pitch within 5 Hz and match original/music/voice/ducking gains within 0.011418. These are decoded fixture measurements, not physical-device listening certification.

Force-stop/reopen retains the exact saved project and all four speeds. Paused forward and backward seeks into the 1.5×/2× segments reproduce the expected source colors, title visibility and marker positions. All 14 projects remain listed. The editor is left paused at the start.

Constant speeds only; speed ramps, reverse and interpolated slow motion remain future work. Physical-phone listening/performance, mixed-format footage, longer projects and interruption/storage-pressure checks remain reliability work.

## Milestone 13: freeze frames

The Freeze frame tool inserts a chosen 0.1–10 second silent hold at an interior, unblended source point, then resumes the same footage. It preserves the selected moment's color, crop/rotation/flip, sampled motion position and visible title. An inserted tile opens Hold duration for later changes. Video pieces retain source/speed/animation anchors, independent music/voice keep their timeline positions and mix, and existing visible dissolve lengths are pinned before insertion. Undo restores the earlier requests and clip graph.

Schema 12 introduces owned PNG image assets with a virtual ten-second source capacity and normal speed. Older schemas preserve their video/audio edits and speeds. Native background extraction is bounded to 1920 pixels on the longest edge and uses exclusive file creation; only uncommitted extracted files are cleaned up. Committed images remain available for history and save-error recovery. A shared source-cut helper keeps split/freeze quantization and dissolve boundaries consistent. Native video/image source validation chooses the correct item duration and silent image cadence, sharing the same preview/export composition.

All 116 Flutter and 75 Android JVM tests pass; static analysis is clean. The app builds and installs while retaining projects. Emulator insertion/cancellation/hold editing/Undo/Redo retain source edits and reuse the same image. Paused before/after marker bounds match exactly, with at most 3/255 background variation across decoding paths. Actual default 1080p/source and capped 720p/dissolve exports decode to 180 frames over five seconds and 228 over 9.5 seconds. All 128 checked interior hold frames have zero marker movement and retain the title. Original audio is silent during the hold; resumed footage and independent music/voice/fades/ducking match the saved plan within 0.015031 normalized gain. See [freeze validation](docs/validation/freeze.md).

The final APK is installed. Both saved QA documents and their PNG size/timestamp survive reinstall/reopen unchanged; seeking into the held interval of the dissolve project settles with the captured title and marker visible. All 16 projects remain listed and the emulator is left paused on the frame.

Physical-phone listening/performance, HDR/wide-gamut colors, camera metadata orientations and long/large footage remain reliability work. Frame extraction uses the nearest decoded source frame and current 1080p scope; it does not reconstruct unavailable frames or capture a blended dissolve.


## Milestone 14 - Picture-in-picture video overlay

One optional video overlay can be imported at the playhead, trimmed, placed, resized, mixed, replaced and removed. The Overlay tool and timeline lane open staged settings; Apply commits once. Position in preview returns to the picture and exposes a move outline with a corner resize handle. The draft outline moves during a gesture; native rendering updates on release. Presets offer corner/center placement without dragging. Page scrolling pauses during positioning so diagonal drags reach the guide; Done positioning restores it. Portrait sources start smaller and retain aspect ratio.

Schema 13 preserves overlay source selection, geometry, opacity and independent muted-by-default volume. Schemas 1-12 load without a layer. All overlay changes share undo/redo and atomic saving. Replaced assets remain for history. Main video still controls export duration. Overlay audio is separate from original audio and music voice balance. A placement beyond the video stays saved, with zero visible duration, so it can become active after later timeline edits.

Preview and export use the same extra video sequence and canvas compositor, including the existing two input dissolve path. Source-aspect sizing avoids project-shaped black borders around the layer. Titles belong below the overlay. Decoding and encoding continue to use the established multi-input frame processor and frame ownership rules.

Current scope is one rectangular, aspect-preserving video layer at normal source speed. Multiple overlay clips, masks, blend modes, overlay transforms/keyframes and direct continuously rendered drag feedback remain future work. Physical-phone performance, camera-format compatibility and listening/lifecycle checks are still required. See [overlay validation](docs/validation/overlay.md).


Verification: all 124 Flutter tests and 79 Android JVM tests pass, and analysis is clean. Actual 720p/24-limit exports with a base freeze and base dissolves decode to 168 frames over seven seconds and 132 over 5.5 seconds. All 288 checked interior frames match the overlay window and composite within 3/255; 45 measured audio levels match within 0.013881 normalized gain. Forward/backward paused preview pixels match exactly. See [overlay validation](docs/validation/overlay.md) for evidence and the emulator codec/resource limitations; PiP at 1080p and physical-phone performance remain unverified.


Final emulator checks also cover importing through Android's system picker/Downloads, muted defaults, private media ownership, one-step import Undo/Redo, exact saved-overlay reopening, and diagonal resize movement after the batched-event fix. A 100x80-pixel inward drag matches the aspect-preserving resize calculation to floating-point precision. The final APK is installed; the owned QA editor is left paused with positioning mode closed and all 18 projects retained.

## Milestone 15 - Captions

Schema 15 adds a project-level `captions` track: timed, non-overlapping lines (0.1 s minimum, 120 characters, three lines) with one shared style (size, color, bold, background, height). Schemas 1-14 open with an empty track. Captions use project time, not clip time, so they do not follow clips when the video is rearranged; cues past the end of the video stay saved and are not rendered. SRT import tolerates BOMs, CRLF, `<i>`/`{\an8}` markup and `.`/`,` decimals, trims overlaps, clips to the video and reports skipped cues. Copy SRT puts the track on the clipboard.

Native: `CaptionPlan` converts the payload to the existing `TitleSpec`/`PikoTitleOverlay` path as a separate final overlay, so preview and export render identically and clip titles are unaffected.

Verification: `captions_test.dart` (model, migration, gap finding, SRT) and `CaptionPlanTest.kt` pass, analysis is clean. **Not yet verified on the emulator or a phone**: visual placement, long-line wrapping at 1080p, and SRT import through the system picker.

## Milestone 16 - Silence removal and unused-media cleanup

**Remove silence** (video clip tool): reads the clip's audio waveform, previews what would be kept for a chosen threshold (-55..-15 dB), shortest gap (0.2-3 s) and speech padding (0-400 ms), then replaces the clip with one clip per spoken stretch. The first piece keeps the clip's identity and incoming dissolve, the last carries the outgoing dissolve; color, framing and titles are copied to every piece. One undo step restores the original. The analysis reuses the native waveform extractor on the video file; clips without a decodable audio track report a message.

**Unused media**: leaving the editor now drops assets that no clip, sound or overlay references and deletes their files, but only files inside the project's own folder. Undo history ends at that point, so nothing the user could undo to is removed.

Verification: `silence_cleanup_test.dart` passes (finder, `keepOnly`, pruning). **Not yet verified on-device**: waveform extraction on video files and real speech thresholds.

## Not built yet

Speed ramps, curves/wheels, masks, general keyframes, multiple video tracks, proxies, chroma key, tracking, stabilization, scopes, project interchange, reverse playback, automatic speech captions (captions are typed or imported SRT) and cloud features. (Animated titles, extra transitions, filter looks, brand kit and AI edit are now built: see milestones 18-22.)

## Milestone 17 - Template Studio (phases 1-6 and 8 of the Reels brief)

**Architecture.** A template is data, never a rendered video: `lib/templates/template_models.dart` (`TemplateDef`: slots with timing/motion/text, grade preset, transition, palette, BPM, music note, frame, fps; JSON round-trip so new templates can be imported without editor changes), `template_catalog.dart` (34 original templates across cinematic, aesthetic, trending creator, business and typography/storytelling), and `template_engine.dart`. `TemplateEngine.instantiate` converts a definition plus the user's media into a brand-new, independent `PikoProject` (new ids, the template is never mutated), using only existing editor features: per-slot cover-crop (no stretching, with a focus offset), slow push/pull/pan motion keyframes, color grade presets, a title per slot, and cuts or cross dissolves. Dissolves pad clips so every slot keeps its full time on screen. Short or missing media raises a `TemplateException` naming the slot. Because the output is an ordinary project, every element is editable in the existing editor.

**UI.** `TemplateStudioScreen` (header, search, favorites, recently used, the 20 category tabs, a lazy visual grid with long-press/hover preview, one animation at a time), `TemplateDetailScreen` (looping preview, facts, music note, Customize, full-screen preview that replays on tap), and `TemplateCustomizeScreen` (a slot per clip with thumbnail, suggested content, replace, preview, trim/frame sheet, drag to reorder, multi-select auto-distribution, "repeat my media to fill", Generate Reel). Photos are converted to PNG still assets in Dart (`PhotoImport`), videos use the native probe. Favorites and recents persist in `template_state.json` next to the projects folder. The library has an "Explore templates" entry. Media imported for a reel that is never generated is deleted.

**Beat sync (phase 8, partial).** `BeatDetector` estimates tempo and a beat grid from the existing waveform peaks (onset autocorrelation with harmonic correction and a fractional period/phase search); `BeatSync.snapCuts` and `EditorController.syncCutsToBeats` move clip boundaries onto beats in one undo step; the editor has a **Sync to beat** tool using the first music clip. A grid can be shifted or nudged in code but there is no on-timeline beat marker UI yet.

Verification: 34 templates validate, instantiate and round-trip; cover crop, short media, photos, error paths, studio browsing/search/favorites/persistence, detail facts, customize→generate, beat detection (90/120/140 BPM), snapping and the controller operation are covered by `template_engine_test.dart`, `template_studio_test.dart` and `beat_sync_test.dart`.

**Honest limits.**
- Previews are drawn from the template definition (palette scenes, real timing, motion, grade tint, titles), not footage, so they approximate how the finished reel looks.
- Free/Premium is a label only; there is no billing gate.
- Superseded by milestones 18-22: the editor now has title fonts/stroke/shadow/animations, nine transitions, filter looks, blur/vignette/grain, a brand kit with logo, Edit with AI and Instagram formats. Still missing: reverse playback and per-word (karaoke) animation of captions.
- Beat detection suits music with clear transients; speed-changed clips block syncing.

**On-device check (Android 15 emulator, 2026-12-24).** From the library: Explore templates → Cinematic Travel Film → Customize → Add media through the system picker (4 real videos imported with native thumbnails and auto-distributed) → Repeat to fill → Generate Reel opened the Piko editor with 6 clips, 19 s, dissolve joins; the preview played in 9:16 with landscape sources cover-cropped and the template's "CHAPTER ONE" title visible at 2.5 s. Not yet checked on a device: photos through the picker, Sync to beat with real music, export of a generated reel, full-screen preview, drag-reorder, and a physical phone.


## Milestones 18-22 - the rest of the Reels brief (phases 7, 9, 10, 11, 12)

All additions are optional JSON keys with defaults that are omitted when unchanged, so the project schema stays 15 and old projects load unchanged. Free/Premium stays a label; nothing is gated.

**18 - Text styling and animation (phase 7).** `TitleLook` (font family, tracking, line height, alignment, fill/stroke/shadow, entrance/exit animation with easing, per-letter or per-word reveal) in `lib/domain/title_style.dart`, mirrored natively in `TitleStyle.kt` and drawn by `PikoTitleOverlay` with spans. The Title sheet has live preview. Gotcha: a `ReplacementSpan` paint does not carry the foreground colour, so the outline span takes an explicit fill colour.

**19 - Transitions and effects.** Nine join kinds (dissolve, dip to black, swipe, push, zoom, whip pan, film burn, glitch, match cut) with directions, evaluated by pure maths (`TransitionFx`) and drawn on the two alternating video lanes plus a flash overlay. Media3 requires overlay anchors in [-1,1], so offsets up to +-2 are split across the background and overlay anchors. Per-clip effects (`ClipFx`): ten filter looks as a 17^3 LUT, blur, vignette and grain. Templates choose their transitions.

**20 - Brand kit (phase 9).** Colours, fonts, tagline and logo stored once for all projects (`brand/brand_kit.json`). "Apply" restyles titles, adds a logo watermark to every clip and generates intro/outro cards (Dart-rendered PNG stills with a native animated title on top) in one undo step; applying again replaces the old cards.

**21 - Edit with AI (phase 10).** The assistant only produces a typed plan (`EditPlan`) from a fixed whitelist: look, transitions, title style, intro, clear effects, beat sync. Anything outside the whitelist rejects the whole plan. The plan is shown first and applied through `applyEditPlan` as ONE undo step. Look tweaks set values rather than add, so repeating a request is a no-op. The offline `RuleBasedPlanner` needs no network. The optional `RemoteEditPlanner` is user-supplied (https endpoint + key held in memory only) and sends only counts, never names, paths or media.

**22 - Instagram formats (phase 11).** `InstagramPreset` (Reels 9:16 up to 90 s, Stories 9:16, Feed 4:5, Square 1:1) switches the canvas as one undo step (new `ProjectFrame.feed`, 1080x1350; native `PreviewCanvas` accepts it). A safe-zone overlay shows the areas Instagram's interface covers; it is preview-only and never exported. "Save cover" writes the source video frame at the playhead (no titles) to Pictures/Piko.

**Performance notes (phase 12).** Template previews are drawn lazily and one at a time; effects and transitions run in the same single Media3 pass as before; LUT cubes and title reveal variants are cached; cards are rendered once. No measurements on a physical phone have been taken.

**Verification and what is NOT verified.** Static analysis clean; Flutter and native JVM suites pass (see the run recorded in the final report). Checked on the Android 15 emulator in preview: push and dip-to-black joins, sepia/vignette/grain, typewriter and outline text, brand card plus logo watermark. NOT verified: swipe, zoom, whip, film burn, glitch and match-cut joins on a device; blur and the other filter looks; any export of these features; the AI sheet and the Instagram sheet on a device; saving a cover; photos through the picker; Sync to beat with real music; captions/silence on a device; a physical phone. Cover is a source frame, not a render of the composed timeline.

## Milestone 23 - Editor UI/UX revamp (preview-first, inline panels)

- `lib/ui/editor_screen.dart`: header, persistent preview, playback row, multi-track timeline, contextual dock. Tool panels replace the old bottom sheets (only captions, AI edit, brand kit, silence, freeze, export options and beat sync stay as sheets).
- `lib/ui/panels.dart`: Speed, Motion (presets, start/end), Transform, Crop, Adjust, Filters, Transition, Text, Overlay, Audio, Mixer, Trim. `lib/ui/canvas_layer.dart`: drag/pinch on the preview for pose, title and crop.
- Transactions (`EditorController.begin/commit/cancelTransaction`): a panel session is one undo step; Cancel restores; undo/redo are ignored while open.
- Design tokens in `lib/ui/theme.dart`; shared widgets in `lib/ui/kit.dart`.
- Known limit: the native player reloads the whole timeline after an edit, so the preview refreshes ~220 ms after the finger pauses and goes black briefly.
- Verified on the emulator (720x1600): editor layout, clip selection, motion panel + canvas drag + single undo, transition panel. Not yet verified on a device: text/overlay/crop gestures, inline recording, fullscreen, small/large screens, export vs preview. Export UI not redesigned. Old sheet files (`visual_sheets.dart`, `motion_sheet.dart`, `speed_sheet.dart`, `overlay_sheet.dart`, ...) are unused by the app and still tested.

## Milestone 24 - Midnight Cinema product redesign

The library now uses a compact real-thumbnail grid/list with search, sorting, rename and independent project duplication. The editor separates transport, timeline controls, contextual actions and searchable **All tools**. Its inspector stays below the video on phones and beside it on tablets. Preview and timeline state survive tool changes; timeline zoom has shared accessible buttons and pinch behavior. Undo remains available after removing the last clip.

Shared tokens, components and typography apply the dark neutral palette throughout the editor, template flows and export sheet. Color tools use flat categories and a larger active wheel on phones. Filters, basic effects, fonts and titles have visual samples; Android system fonts show the user's words. Mixer strips use vertical faders with real native group meters. Curve and mixer dimensions follow the inspector's height. Preset semantics avoid duplicated sample labels. `PlayerView` retains its last picture during nonempty composition preparation and clears on an empty timeline; native composition rebuilding remains unchanged.

No styling dependency, backend, project-schema change or replacement media engine was introduced. The latest full Flutter run passes **343 tests**, and static analysis is clean. The [design inventory](docs/design-midnight-cinema.md) and [screen review](docs/validation/midnight-cinema/README.md) record implementation, actual captures, final build identity, device checks and remaining limits. Physical-phone performance and iOS editing are not certified by this work.

## Milestone 25 - Free video placement, gaps and reliable audio dragging

Schema 17 adds optional `gapBeforeMs` to main video clips. Old projects default to a packed timeline. `VideoPlacement` preserves the vacated time and independent audio placements, pushes following video clips only on collision, and retains unaffected fitted transitions. Split, duplicate, freeze insertion, speed ramps and silence cleanup keep the incoming gap only on the first piece. Beat sync excludes empty time from source length; brand intros, bulk transitions and AI plans skip joins across gaps.

Selected video clips move by dragging their middle; holding an unselected clip also moves it. A staged ghost, visible gap durations, stable snapping and horizontal edge scrolling make placement easier. Audio previews agree with the controller's free position, include edge scrolling, and still support holding to change tracks. Release commits one move; cancellation discards it.

Preview and export use the same explicit gap timing and fixed canvas compositor. The device review exposed `SingleInputVideoGraph` rejecting compositor settings on a one-sequence project. Both player and exporter now select the existing compositor-capable frame processor by settings as well as input count, including keep-source-frame-rate exports.

Verification: **362 Flutter tests**, **230 native JVM tests**, clean static analysis, successful Android build and install. Actual emulator drags created leading/middle video gaps and an audio gap, with other placements unchanged. Undo/Redo and reopening passed. A 1280×720 keep-source export decoded with the expected black intervals, audible music placements and silent interval. All 25 pre-existing project documents remained unchanged. See [captures, metrics and build identity](docs/validation/timeline-gaps/README.md). Physical-phone performance remains unmeasured; audio remains bounded by the main video timeline.
