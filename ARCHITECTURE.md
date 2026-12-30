# Piko architecture

## Overlay entrance and exit animation

Schema 14 adds `OverlayAnimation` to the optional video layer: independent Instant/Fade/Slide/Zoom effects, requested durations and slide edges. Schema 13 layers migrate with instant bookends; schemas 1-12 keep no overlay. Effective entrance/exit times fit the exact visible microseconds proportionally without changing saved requests. Value equality makes unchanged Apply a history/save no-op. Main-video duration, source trim, geometry and all audio settings retain their existing meaning.

Pure Dart and Kotlin evaluators sample composition timestamps without mutable playback state. Fade is linear alpha; Slide uses smoothstep motion from/to a fully off-canvas rectangle at the chosen edge; Zoom uses the same easing from 20% to full size about the resting center, combined with a linear fade. Opacity multiplies the fade. The existing compositor applies the sampled geometry and opacity in both preview and export, retaining its lazy input-size scale getter and explicit Java getter forwarding. Clamped background anchors plus compensating overlay-frame anchors allow fully off-canvas motion while respecting Media3's [-1,1] anchor range. See [the pinned matrix implementation](https://github.com/androidx/media/blob/1.11.1/libraries/effect/src/main/java/androidx/media3/effect/OverlayMatrixProvider.java).

`positioningOverlay` is transient preview load state. It samples resting geometry and saved opacity, making fade endpoints selectable. Entering/leaving positioning reloads the preview; Play and Export leave that mode. Export ignores the flag unconditionally, and it is absent from saved documents and export payloads. Staged controls are shared by the dedicated Animate overlay sheet and Overlay settings. Audio is unaffected by picture animation. See [validation](docs/validation/overlay-animation.md).

Piko is a local-first, touch-first video editor. The supplied feature specification is the long-term roadmap; this repository starts with a deliberately small, real editing workflow.

## Repository audit

The directory initially contained only `davinci_style_mobile_editor_feature_spec (2).md`. There was no application, dependency manifest, native media engine, test suite, or existing implementation to preserve.

The development host is Windows x64. Git and a Java 26 runtime were available, along with an older Android SDK. Flutter, Dart, and current Android command-line tools were missing. Android is the first build target. iOS scaffolding is included, but iOS compilation, signing, and device validation require macOS and Xcode.

## Layers

- `lib/domain`: immutable, versioned project and clip records. Timeline positions and source bounds use integer milliseconds. Source media is never modified.
- `lib/application`: editing operations, bounded undo/redo, selection, and autosave orchestration. Every edit produces an ordinary project revision.
- `lib/data`: local project persistence and app-owned copies of imported media. Writes are serialized and use a recoverable temporary/backup file protocol.
- `lib/media`: a typed bridge to native metadata, preview, and export operations.
- `lib/ui`: Material 3 design system, project library, project creation, and an adaptive editor.
- `android`: Kotlin media bridge using AndroidX Media3. Preview and export consume the same validated clip list and clipping configuration.

No backend, account, API key, network media access, analytics, or cloud service is needed for this phase.

## First media slice

Start with a single sequential video track, retaining source audio. Import device videos through a system picker and copy them into project-owned storage so picker cache eviction cannot break projects. Probe duration and dimensions before admitting an asset. Trim through source in/out points, split without changing source media, and reorder clips. Preview uses native Media3 playback. Export concatenates those same clip ranges into a real H.264/AAC MP4 through Media3 Transformer, with cancellation and surfaced errors.

Export is initially Android-only. Unsupported media and decoder/encoder failures must be reported. No fake scopes, exports, waveforms, AI controls, or unsupported tool buttons are shown.

Preview players are scoped to a timeline revision and a platform view. Remove their listeners before release and detach retired surfaces so stale cleanup callbacks cannot disable a newer preview. Transport controls use requested playback state to support pausing while buffering.

Transformer creation, progress, cancellation, and completion state run on a dedicated Android handler thread. Flutter results and player/view operations stay on the main thread. This lets codec cleanup complete without blocking UI and surface callbacks. File inspection and gallery copying use a separate worker.

Export releases the paused preview player before starting so its decoder/surface buffers do not compete with encoding. The editor reloads preview after completion, cancellation, or failure. The project and playhead are kept in Flutter throughout this handoff.

## Main risks and validation

1. Native decoder and encoder availability differs by device. Compile the native bridge early and run a generated multi-clip fixture on an emulator or attached phone when available.
2. Mixed sizes, rotations, HDR, and variable frame rates can diverge between playback and export. The first phase supports basic SDR cuts; normalize output framing explicitly and document unvalidated formats.
3. Seeks near non-keyframe trim boundaries need device testing. UI time values are not a claim of frame-accurate decoding.
4. Export can exhaust storage or be interrupted when the app is backgrounded. Keep export in the foreground, retain originals, clean partial output on cancellation, and report failures.
5. Interrupted writes must not discard projects. Save one project per document, retain a last-good backup, and test recovery.

## Phases

1. Toolchain and native media proof: Flutter/Dart, compatible JDK, Android build tooling, scaffolds, native probe/preview/export bridge.
2. First editing flow: project library and creation, local import, timeline selection/seek/trim/split/reorder/delete, undo/redo, autosave, playable Android export.
3. Reliability milestone: real-device preview/export parity tests, lifecycle and recovery, mixed-source media, export storage and thermal limits.
4. Useful creator tools: dedicated music and narration tracks, voice-over recording, text, transforms, basic color, and transitions with export parity.
5. Advanced tools and AI: typed edit-plan schema and validation before any AI provider integration; review proposals and apply them through the same command history.

Each phase updates `DEVELOPMENT.md` with actual verification and remaining limitations. The initial implementation is not the complete Release 1 feature set in the specification.

## Independent audio slice

Schema 2 adds typed video/audio assets, one independent `AudioClip`, and original-video volume. Schema 1 documents load as video assets with unchanged source ranges, no added audio, and full original volume. Saving writes schema 2; a newer schema is still rejected. Audio placement and source bounds use integer milliseconds. Gains are finite values from 0 to 1.

Video continues to determine project duration. An audio clip retains its complete chosen source range and start position when video is shortened. The native builder plays only the overlap with the video and adds silence before/after it. This preserves reversible video edits and prevents a long music file from extending the export.

The first audio track holds one imported music or narration clip. Replace, trim, move, mix, and remove are ordinary project revisions. Imported originals are retained for undo; there is no destructive audio processing. The mix sheet stages changes until Apply so one adjustment creates one undo entry and native reload.

Both CompositionPlayer and Transformer use the same additional audio sequence, source clipping, silence gaps, and per-item gain processors. Original-video gain is independent of added-audio gain. Each item receives its own processor instance. There is no automatic ducking, normalization, waveform, recording, or looping in this slice.

Added audio also passes through a PCM frame window. Some decoders return a final buffer crossing source-out; container clipping alone can let that buffer's tail remain audible. The window caps whole decoded frames to the chosen duration and resets from Media3's stream position on preview seeks. Empty drain buffers and fully discarded packets are consumed without requesting an output buffer. JVM tests cover these cases, byte preservation, oversized packets, seeking/restarting, and fractional frame counts at 44.1 kHz. End-to-end tone analysis still allows small AAC/resampling boundary differences; this is not a frame-accuracy claim.

Media3 references: [audio sequence builder](https://developer.android.com/reference/androidx/media3/transformer/EditedMediaItemSequence.Builder), [gain processor](https://developer.android.com/reference/androidx/media3/common/audio/GainProcessor), [constant gain provider](https://developer.android.com/reference/androidx/media3/common/audio/DefaultGainProvider.Builder).

## Timeline and voice recording

Schema 3 preserves the video and music fields and adds a separate optional voice clip. Schema 1/2 documents migrate with no voice clip. Music and voice have independent source ranges, placement, gain, and undo history, and remain bounded by video duration during rendering. This milestone provides one sequential video lane plus one music and one voice clip; arbitrary video layering and multiple clips per audio lane remain future work.

The timeline places all lanes on a shared pixels-per-second scale. Video clips can be selected or reordered with a long press; audio drags stage placement and commit once at the end. Ruler taps seek the native player. Zoom and horizontal scrolling change only the view.

Voice recording uses [record 7.2](https://pub.dev/packages/record), requests Android microphone permission only after Start recording, and writes a temporary AAC/M4A take. Stop ends capture; Use this take imports and probes a project-owned copy before saving a normal voice edit. Discard removes the temporary file. Losing app focus or reaching video end stops capture. Failed import/save retains the temporary take. The first recording flow pauses preview; synchronized recording over moving video, live meters, and take audition are not implemented.

The native composition builder renders both music and voice as separate audio sequences with the same clipping, silence gaps, gain processing, and PCM frame caps already used by the editor. No independent export-only interpretation is introduced.

## Free clip placement and gaps (schema 17)

Main video clips have an optional nonnegative `gapBeforeMs`. Zero retains the previous packed timeline; schemas 1–16 load with zero gaps. Schema 17 saves the spaces explicitly, without generating placeholder media or changing source trim points. `TimelineLayout` and native `TransitionTimeline` include gaps in clip starts and project duration. A positive gap separates a join, so transitions only connect touching clips.

`VideoPlacement` plans a move from absolute existing clip times. It leaves the vacated space, retains unaffected times, and pushes subsequent video clips only when they would collide. Unaffected adjacent transitions retain their fitted overlap; moving a transition endpoint removes that join. Music, voice, overlays, captions and markers keep their independent timeline times. Split, duplicate, silence cleanup and freeze-frame insertion give newly created right-hand pieces a zero incoming gap.

The native builder uses Media3 sequence gaps for both preview and export. Its compositor keeps the output canvas size fixed while a gap supplies a tiny black placeholder frame. Single-input visibility includes every main clip, including odd indices, and clears during gaps. The same plan also places original audio and source-bound titles at the new clip times. Processor selection checks custom compositor settings as well as the number of video inputs: the legacy `SingleInputVideoGraph` cannot apply these settings even when there is only one main video sequence. This applies to both preview and keep-source-rate export. References: [Media3 1.11.1 sequences](https://raw.githubusercontent.com/androidx/media/1.11.1/libraries/transformer/src/main/java/androidx/media3/transformer/EditedMediaItemSequence.java), [CompositionPlayer processor selection](https://raw.githubusercontent.com/androidx/media/1.11.1/libraries/transformer/src/main/java/androidx/media3/transformer/CompositionPlayer.java).

Timeline gestures stage a ghost and commit once on release. Selected video clips support immediate horizontal dragging; unselected clips support holding and dragging. Time scrolling at viewport edges includes the scroll travel in the final position. Audio has the same edge scrolling, and its collision preview agrees with the controller's nearest free position. A cancelled gesture, project replacement or pinch discards the staged move.

## Clip transforms and titles

Schema 4 adds `ClipTransform` and an optional `ClipTitle` to each video clip. Schemas 1–3 migrate with identity transforms and no title, retaining both audio lanes. Modal sheets stage changes and Apply creates one revision, save, and native preview reload. Split copies visual settings to both source ranges; trim preserves stored settings.

Transform order is source-edge crop, clockwise quarter-turn rotation, fit to the project canvas, then canvas-relative zoom, horizontal flip, and position. Position uses normalized coordinates: positive X moves right and positive Y moves down. Crop removes 0–45% from each source edge. Zoom ranges from 50–300%. Native validation duplicates the domain bounds. The per-item effect chain and final framing are shared by preview and export.

Titles use source-relative integer millisecond in/out points. The builder intersects these with each trimmed clip and offsets the result onto the composition timeline. Half-open intervals avoid duplicate boundary frames after splitting. Fully trimmed-out titles stay stored for reversible editing but are not rendered. A single timed `TextOverlay` switches styled text and placement, keeping GPU texture use constant as clips are added. It follows final framing, so rotating footage does not rotate text. Text is limited to 120 UTF-16 code units and three explicit lines, wraps within the canvas, and reduces font size if needed to fit. Placement anchors retain a margin near frame edges.

This slice provides one static title per clip, three colors, bold, optional dark background, size, position, and timing. It does not provide title animation, fonts, arbitrary graphics, or keyframes. JVM tests cover source/composition timing; Flutter tests cover migration, validation, edit history, persistence, and sheet Apply behavior.

## Clip color

Schema 5 adds a `ClipColor` record to every video clip. Schemas 1–4 load with neutral settings and preserve their existing audio, transforms, and titles. Every value must be finite. Exposure ranges from −2 to +2; contrast, saturation, and warmth use −1 to +1 with zero neutral. The sheet displays the latter controls on a −100 to +100 scale. It stages edits until Apply, including Reset, and commits once through ordinary save and undo history. Split/trim/reorder retain color with the footage.

Native validation is independent of the Flutter domain. Exposure multiplies Media3 working RGB by `2^exposure`. In the verified SDR path these are encoded RGB values: a neutral 64-level patch becomes 128 at +1. This is a creative gain control rather than calibrated scene exposure. Creative warmth adjusts red by `1 + 0.2w` and blue by `1 − 0.2w`, preserving green; it is not calibrated Kelvin white balance. Media3 `Contrast` receives half the stored contrast to avoid its singular upper endpoint. `HslAdjustment` receives saturation × 100, an additive HSL saturation change. Processing order is exposure/warmth, contrast, saturation, source crop/rotation, canvas framing/position, then final titles. Neutral color creates no additional effects. The same builder serves preview and export; originals and audio remain untouched.

References: [RGB channel scaling](https://developer.android.com/reference/androidx/media3/effect/RgbAdjustment.Builder), [contrast](https://developer.android.com/reference/androidx/media3/effect/Contrast), [HSL saturation](https://developer.android.com/reference/androidx/media3/effect/HslAdjustment.Builder).

## Music and voice fades

Schema 6 adds requested integer `fadeInMs` and `fadeOutMs` to each independent audio clip. Schemas 1–5 migrate with both zero, retaining existing visuals, audio timing, and gain. Each request is nonnegative and bounded by 10000 ms and full source-asset duration. Trimming a source range, moving audio, or shortening video preserves these requested values.

The audible duration is the intersection of the selected audio range with the video after its placement. If the requested fade sum exceeds that duration, both ramps shorten proportionally: fade-in receives the floor of its share and fade-out receives the remainder. This prevents overlap, preserves one-sided fades, handles fully inaudible clips, and gives identical millisecond results in Dart and Kotlin. The sheet reports effective times when they differ; Apply and Reset remain single staged revisions.

The shared native composition builder uses Media3 `GainProcessor` with `DefaultGainProvider` linear fades at clip-local times. Fade shapes multiply the clip's chosen volume explicitly because provider shapes replace the default gain in their intervals. Fade-out is anchored to the audible end, including video cutoff. A preceding PCM frame window continues to cap decoded tails. Both processors use Media3 stream-position metadata after a seek; placement silence gaps remain outside the processors. Original-video gain is unchanged. No custom PCM format conversion or new runtime dependency is introduced.

References: [gain automation](https://developer.android.com/reference/androidx/media3/common/audio/DefaultGainProvider.Builder), [GainProcessor](https://developer.android.com/reference/androidx/media3/common/audio/GainProcessor), [stream position metadata](https://developer.android.com/reference/androidx/media3/common/audio/AudioProcessor.StreamMetadata).

## Adjacent video transitions

Schema 7 stores cross dissolves as adjacent clip-ID pairs with requested durations of 1–2000 ms. An absent pair is a Cut. Schemas 1–6 migrate to an empty transition list. Validation rejects duplicate, reversed, stale, or non-adjacent pairs. Reorder and removal retain only pairs that remain adjacent; undo restores the complete earlier project. Splitting outside a dissolve retains incoming timing, transfers the outgoing join to the right-hand clip, and inserts an internal Cut. Splits inside a dissolve are rejected.

`TimelineLayout` and native `TransitionTimeline` calculate the same integer-millisecond schedule. First bound every overlap by both neighboring clip lengths, then walk left to right, proportionally reducing each clip's incoming/outgoing overlaps if their sum exceeds its length. Stored requests remain unchanged. Reductions cannot invalidate earlier constraints, and at most two clips are active at once. Clip starts subtract effective overlaps; project duration, preview seeks, audio cutoff, and export checks use that shortened schedule. Music and voice retain absolute starts and requested fades.

All-Cut projects without an active overlay retain the existing single-video composition path. Dissolves distribute footage across two alternating audio/video sequences, inserting gaps so both cover the final duration. One compositor uses a fixed project canvas. Input 0 is the upper layer and fades in/out; input 1 stays opaque while active, avoiding the dark dip caused by fading both layers under alpha-over blending. Original source audio uses per-item linear ramps multiplied by original gain and capped to the selected source duration. Independent music/voice keep their existing processors.

Color and transforms precede per-clip titles, then compositing. Titles use composition-global timestamps even within item effects, and blend with their footage. The same composition and frame-processor factory serve preview and export. Media3 1.11.1's legacy `MultipleInputVideoGraph` cannot seek reliably; transition projects instead use `DefaultGlFrameProcessor`. Each processor owns an ordered GL executor and context. Cleanup queues after Media3's asynchronous releases and then shuts down that executor. Android NDK/CMake builds the matching upstream hardware-buffer JNI helper from the pinned source; provenance and Apache license are in `android/app/src/main/cpp`.

The newer pipeline can pass item-effect end signals to the output writer while later clips still have frames to process. `FrameWriterEndGate` permits encoder EOS once, only after the composition input ends and every accepted aggregate packet has produced its output frame. The current color, transforms, titles, and compositor emit one output per packet. Preview has no encoder gate, so its seek/replay lifecycle stays with CompositionPlayer. Output validation independently inspects the encoded video track's duration before publishing; container duration alone can be extended by audio and hide truncated video.

Reference: [Media3's explanation and recommended multi-sequence preview path](https://github.com/androidx/media/issues/3541).

## Preview efficiency and two-keyframe motion

Schema 8 adds optional `ClipMotion` inside each clip transform. Schemas 1–7 without this record stay static. Two validated `MotionPose`s contain zoom (0.5–3), X and Y (−1 to 1), plus source-relative integer start/end milliseconds bounded by asset duration. The values interpolate linearly and clamp to endpoint poses outside that interval. Trim, split, reorder, and transitions preserve source anchors. Splitting samples the original curve on both halves; it does not stretch each half into a new animation.

Motion sheets stage Start/End edits, presets, timing, Reset, and explicit removal. Apply creates one revision, persistence operation and preview reload. The static zoom/position fields mirror the chosen Start pose so removing motion keeps that view; static crop/rotation/flip remain independent. Value equality of nested motion records prevents no-op Apply from growing undo history. Transform disables its static zoom/position sliders while animated; the Motion tool edits those keyframes.

The native matrix effect maps composition microseconds back to source time using the clip's scheduled start and source-in. It samples the same curve for preview and export after source crop/rotation and canvas framing. Titles remain downstream and stationary. Pure JVM tests cover source/sequence offsets, backwards seeks, split continuity, clamping and rejected inputs; decoded marker exports exercise actual matrix and timestamp behavior.

`PreviewCanvas` scales both canvas dimensions on load: Clear uses one half (one quarter of the pixels), Fast one quarter (one sixteenth of the pixels). Exports independently use the selected 720p/1080p canvas. Title raster sizes and minimum auto-fit size scale with the canvas while stored settings remain unchanged. The Flutter screen also skips identical paused-player state events, avoiding rebuilding the editor every 150 ms while idle.

Media3 1.11.1's external-texture copier rejects otherwise equivalent SDR color descriptions when only declared 8-bit versus unspecified bit-depth hints differ. `FrameColorHints` normalizes only the same BT.709 / limited-range / SDR descriptions with 8-bit or unspecified depths and no HDR metadata. Different spaces, ranges, transfers and deeper formats are never relabeled. A hardware-frame facade changes only the format hint, preserving buffer ownership; processed-frame callbacks unwrap to the original input identity. This handles ordinary tagged SDR footage in the newer multi-video path without performing or claiming an unsupported color conversion.

## Playback control and export profiles

View/export settings are session state; schema 8 project records and edit history are unchanged. Clear preview scales each canvas dimension by one half, Fast by one quarter. Export independently scales the project canvas to 720p or 1080p, including title raster sizes. Native validation checks the requested dimensions against the encoded display dimensions before publication.

The Flutter scrubber coalesces drag requests over 80 ms. Gesture start pauses playback and enables Media3's decoder scrubbing mode; gesture end cancels the Flutter timer, sends the final position, and disables scrubbing mode to flush the SDK's pending seek. Ordinary ruler/start seeks coalesce over 90 ms, with the latest target replacing earlier ones. Player revisions carry request IDs; retired loads and events cannot update the active editor. Native generation IDs also reject retired frame callbacks. State events include preparing/ended and play intent while buffering, and identical states do not rebuild Flutter. The multi-video writer reports first/seek-frame readiness; the single-video path uses READY. Replay seeks to zero, and losing focus pauses playback.

ExportOptions validates resolution, quality and optional maximum frame rate independently in Dart and Kotlin. The selected pixel count, rate budget (30 when keeping source), and quality factor produce a bounded H.264 target bitrate; AAC requests 128 kbps. Encoder format fallback is disabled, so an unsupported requested format reports failure. Estimates use these target budgets and may differ substantially from actual sizes for simple scenes.

Frame-rate limits operate across clip boundaries. All capped exports use the newer frame processor and limit aggregate input packets to one per global time bucket before GPU processing and encoder EOS accounting. Keep-source single-video exports retain the legacy graph. Dropped packets return every original frame identity and acquire fence through the listener; no GPU read or extra output is scheduled. Backpressure advances the bucket only after acceptance. Kept packets still produce exactly one output for FrameWriterEndGate. Per-item frame-rate caps can reset at cuts/gaps, and the tested legacy composition effect also failed to cap the resulting sequence reliably, so neither is used. The limiter does not interpolate frames or retime audio.

References: pinned [FrameProcessor ownership contract](https://github.com/androidx/media/blob/1.11.1/libraries/common/src/main/java/androidx/media3/common/video/FrameProcessor.java) and [CompositionPlayer scrubbing API](https://github.com/androidx/media/blob/1.11.1/libraries/transformer/src/main/java/androidx/media3/transformer/CompositionPlayer.java).

## Multiple audio placements

Schema 9 replaces the optional saved music/voice objects with immutable audioClips and voiceClips arrays. Every placement has an ID independent of its source asset. Schemas 1–8 migrate to zero or one clip per lane with deterministic legacy IDs, retaining ranges, placement, gain, fades, all video edits and assets. Schema 9 requires IDs and rejects duplicates within a lane. Canonical persistence and the native payload contain all placements; the first-clip convenience accessors/constructor parameters support earlier Dart integrations and are not persisted as competing fields.

Imports and voice takes append at the playhead. Controller edits address lane plus clip ID, so two placements using the same file remain independent. Source assets remain available for undo. Trimming, gain/fade edits, movement, removal, splitting and import each commit one revision with the existing 50-entry undo history and serialized atomic autosave. Removing or shortening video preserves stored audio edits; render duration is the intersection with video, and out-of-range clips remain editable.

The timeline packs disjoint placements into shared rows and gives overlaps separate rows. All rows share the video ruler, zoom, scroll and playhead. Invisible placements get their own edit row and remain in the numbered clip lists. Drag updates are staged and commit once on release; touch slop does not discard the initial distance. Each clip list exposes trim/mix, Split at playhead, and removal. A new voice take appends without replacing existing takes.

An audio split keeps the left ID, assigns a new right ID and divides the source at the playhead with 100 ms on each audible side. For faded clips, both halves share a validated source-anchored AudioEnvelope sampled from the pre-split audible range and fitted fades. This preserves the curve even when splitting inside a fade. Additional splits retain those anchors; moving or changing gain retains them. Explicit source-range or fade changes reset the edited clip to ordinary local fade timing. A sheet explanation makes this distinction visible. Anchors may retain silence outside the original audible envelope after moving an overlong split; adjusting the source range or fades retimes it for that clip.

Native AudioSequencePlan independently validates every clip and envelope before excluding muted or fully out-of-range placements. Each lane's disjoint clips reuse an audio sequence with leading/intermediate/trailing silence gaps; overlaps use additional sequences and mix. Each item has its own source clipping, gain provider and PCM frame cap. Split envelopes are evaluated at source time over the item's audible duration, multiplied by placement gain. The same composition builder serves preview and export. No new package dependency or custom PCM conversion is introduced. The number of simultaneous clips that a device can decode still depends on its media resources.

## Source waveforms and direct audio trimming

Schema 9 remains unchanged. Waveforms are disposable view data, never project metadata or undo revisions. `WaveformStore` serializes requests for distinct source assets and shares one result across that asset's placements. A native background executor uses MediaExtractor plus MediaCodec (or raw PCM directly), accumulating the maximum absolute sample across channels into timestamped bins. Opposite-phase stereo cannot cancel. Supported decoded PCM encodings are unsigned 8-bit, signed 16/24/32-bit and float. Bins are at least 10 ms, coarsened to at most 60000 per asset; silent time retains zero bins.

The private binary cache validates version, canonical source path, size, modified time and requested fallback duration, with bounded counts and finite peaks. Malformed/truncated entries become misses. Extraction cancellation releases the codec before preview load, playback, scrubbing or export proceeds. Flutter serializes those commands so waiting for a waveform worker cannot reverse play/pause or scrub start/end. Export cancellation bypasses that queue, including while export waits to start. Retired load/request generations cannot publish stale results. Unavailable waveforms leave audio editing functional and can be retried.

The painter max-pools source-time bins into bars, accounting for source trim, visible video cutoff and the horizontal viewport. Asset-relative amplitude normalization improves readability with a 0.05 floor; these displays are source peaks, not output loudness meters, and do not represent gain/fades. Cached source data survives trim, movement, zoom and undo. Wide offscreen clips only paint visible bars.

`editAudio` derives every draft from the original project/clip and cumulative raw gesture distance. Start trimming advances timeline start and source-in together, preserving the right edge. End trimming changes source-out. Bounds enforce the source, video end and 100 ms minimum audible length (or an existing shorter visible length). A stationary handle preserves hidden source tails. Movement preserves source range. Explicit source-range changes retain requested fade durations but reset split-envelope anchors through the existing controller rule.

Snapping defaults on, with an 8-logical-pixel tolerance converted through zoom. Targets include playhead, other sound edges, video boundaries, start and end. Movement considers both clip edges; ties prefer the playhead. Snap off retains millisecond placement precision. Rows remain stable during a draft and each release commits once; cancellation or project replacement discards it. Pointer cancellation clears the draft before Flutter's accepted-drag end callback. Handle semantics provide accessible 100 ms adjustments. Short clips expose handles after zooming or retain the mix-sheet alternative.

## Voice balance / music ducking

Schema 10 adds project-level `ducking: {enabled, strength}`. Schemas 1–9 migrate with disabled/medium settings, preserving the previous mix. New records validate the Boolean switch and known light/medium/strong strength even when disabled. Disabled retains the strength for re-enabling. The dedicated sheet stages all changes until Apply; semantic equality prevents redundant history/save/reload. Settings participate in ordinary project undo/redo and atomic persistence, while music clips retain their independent source ranges, gains, fades and split envelopes.

The shared native composition builder reads all voice placements before building music effects. `DuckingPlan` intersects positive-volume takes with the video and any inherited source envelope, then merges overlapping takes and pauses up to 800 ms. It constructs immutable piecewise linear composition-time points: a 200 ms lead-in reaches the selected reduction at voice start, the level holds through the voice group, and a 600 ms recovery restores unity. A voice at timeline zero starts reduced; a short available lead-in fits the attack to time zero. Final recovery may extend beyond video cutoff and is naturally truncated by export duration. Light/Medium/Strong are −6/−12/−18 dB amplitude gains (`10^(-dB/20)`). Merging avoids stacked attenuation and pumping between close takes.

`DuckedGainProvider` multiplies existing Media3 clip gain/fade automation by the ducking curve, in one GainProcessor. It maps item-local sample positions to composition time by the music placement's timeline start, independently of source-in. Media3 stream metadata restores local sample positions after seeks; the provider is stateless across forward/backward queries. Conservative one-sample unity spans cannot skip a ramp boundary. Each music placement, including overlaps and separate items packed into a sequence, gets its own offset. Voice/original-video effects remain independent. Disabled settings or no active voice intervals retain the earlier processor behavior. Trim, split, move, mute, removal or video-duration changes recompute the plan on the usual composition reload.

This follows voice clips rather than detecting spoken content or measuring loudness. Silence within a take still lowers music. No runtime package, waveform analysis dependency or project gain rewrite is involved. See [ducking verification](docs/validation/ducking.md).

Reference: the pinned [Media3 GainProcessor source and GainProvider contract](https://github.com/androidx/media/blob/1.11.1/libraries/common/src/main/java/androidx/media3/common/audio/GainProcessor.java), including sample positions restored from stream metadata on flush.

## Constant clip speed

Schema 11 adds validated per-video-clip `speed` values 0.5, 1, 1.5 or 2. Schemas 1–10 migrate at 1× without changing their timing or mix. `sourceDurationMs` remains source-out minus source-in; presentation `durationUs` uses an integer rational speed and floors microseconds exactly like Media3. `durationMs` is a rounded view. TimelineLayout/TransitionTimeline accumulate precise clip durations and starts, avoiding per-clip millisecond rounding drift. Transition requests and fitted overlaps remain whole milliseconds; fitting uses floor capacities so incoming/outgoing dissolves never exceed the available presentation duration. Existing 1× fitting is preserved.

The Speed sheet stages presets/Reset and shows resulting clip/project lengths. Apply creates one revision and returns the playhead to that clip's start; unchanged Apply does nothing. Saved speed participates in trim, split, reorder, removal, undo/redo and reopening. Split maps the selected timeline position back through speed to a source-millisecond cut, retains speed and source anchors on both halves, and validates audible 100 ms minimums plus dissolve exclusions after quantization. Sources, requested transitions, independent music/voice placement, gain and ducking settings remain unchanged by a speed edit.

The shared native builder uses `EditedMediaItem.Builder.setSpeed(SpeedParameters(provider, true))`, with a constant SpeedProvider and pitch preservation. It introduces no additional speed-changing effect. Media3 handles video timestamp conversion and original-audio time stretching before user effects. Original-audio PCM caps and dissolve fades therefore use output duration. Alternating video lanes insert exact microsecond gaps. Title windows scale source offsets into presentation time; Motion maps precise composition timestamps back through speed into its saved source anchors. Cut-only final titles and dissolve per-item titles retain their existing stages. Time readouts for title/motion and trim now reflect presentation time while source selections remain in source milliseconds.

Music/voice keep their own rate and absolute starts, naturally intersecting the new video length. Waveforms remain raw source peaks, and Voice balance recomputes against the resulting timeline as before. Slow motion displays available source frames; there is no optical-flow interpolation, reverse, speed ramp or editable pitch control. See [speed validation](docs/validation/speed.md).

Pinned references: [EditedMediaItem speed API](https://github.com/androidx/media/blob/1.11.1/libraries/transformer/src/main/java/androidx/media3/transformer/EditedMediaItem.java), [pitch-preserving SpeedParameters](https://github.com/androidx/media/blob/1.11.1/libraries/common/src/main/java/androidx/media3/common/SpeedParameters.java), and [microsecond duration flooring](https://github.com/androidx/media/blob/1.11.1/libraries/common/src/main/java/androidx/media3/common/util/SpeedProviderUtil.java).

## Freeze frames

Schema 12 adds image assets to the existing video lane. Earlier schemas retain their video/audio kinds, speeds, source anchors and mix. An image asset is a project-owned PNG with a 10000 ms virtual source capacity; selected source-in/out define its hold length. Image speed remains 1×. Frozen images can be split, reordered, removed, styled and saved with the ordinary clip machinery. The Hold duration sheet replaces Speed/Trim for these tiles; its edits retain the image file and virtual source anchors.

`ClipCut.at` centralizes source-boundary calculation for video splitting and freezing. It maps timeline microseconds through clip speed to a source-millisecond cut, checks audible 100 ms edges, and excludes incoming/outgoing dissolve regions before and after quantization. Freeze insertion appends one image asset and replaces the source clip with left video, held image, and right video. The two video pieces retain the original source range continuously, speed, color, motion/title anchors and source audio. The held image gets the sampled motion pose as a static transform, the same crop/rotation/flip/color, and a copy of the title only when visible at the cut. Its title covers the image's virtual source so later duration changes keep the captured text.

Every join request is pinned to the pre-edit effective overlap before insertion, with the source clip's outgoing join transferred to the right piece. This keeps the visible schedule stable: retaining overbooked requests can otherwise grow other dissolves after a clip is divided. Undo restores the prior requests. Independent music/voice positions, gains, fades and ducking settings remain unchanged, and intersect the extended video duration as usual. The hold is silent on the original-video lane.

Frame extraction runs through the ordered native command queue after waveform drain, on a background Android worker. MediaMetadataRetriever requests the nearest source frame, bounded to 1920 pixels on the longest edge, and writes a lossless PNG in the project's media directory. Color/transforms/titles are applied later by the common composition builder, once. The target is created exclusively; native failures delete only a newly created target. Uncommitted successful extractions are removed if the editor retires; committed images remain for undo/redo and save-error recovery. Reopening uses the saved PNG and does not re-extract.

`VideoSourceSpec` validates video/image payloads. Images use MediaItem image duration and a 30 fps source cadence, with the selected virtual range represented by the item's duration rather than encoded-video clipping. Their original audio is absent; the SDK fills the audio/video sequence gap. Video clipping/speed remain unchanged. Titles and optional later motion on an image still use its virtual source clock. Both uncapped single-video and capped/multi-input export paths retain the existing native pipeline choices. See [freeze validation](docs/validation/freeze.md).

References: [Media3 image duration/frame-rate contracts](https://github.com/androidx/media/blob/1.11.1/libraries/transformer/src/main/java/androidx/media3/transformer/EditedMediaItem.java) and [Android frame extraction](https://developer.android.com/reference/android/media/MediaMetadataRetriever).


## Picture-in-picture video overlay

Schema 13 stores one optional `VideoOverlay`: an owned video asset reference, source trim, timeline start, normalized top-left position and width, opacity and independent volume. Source aspect determines height in project coordinates. Validation rejects missing/wrong-kind assets, nonfinite levels, invalid ranges and off-canvas geometry. Schemas 1?12 load with no overlay. Placement does not extend the video; a dormant placement keeps its chosen trim for later timeline edits.

Controller commands add/replace, edit or remove the layer through the existing atomic save and history path. Replaced assets remain available for undo. A gesture uses a local outline draft and commits once on release. Cancelled pointers, retired projects and busy preview states discard the draft. The native picture updates after release; it does not follow the outline continuously during the gesture. Sheet edits are staged until Apply.

The shared native composition validates `VideoOverlaySpec` and clips its visible microseconds to the main timeline. Its audio/video sequence is input 0, above base input 1 (or base inputs 1/2 for dissolves). Leading/trailing gaps retain composition timing. A source-aspect Presentation bounds decode output size; the compositor calculates scale from actual input dimensions, normalized size and project canvas. Its anchor converts top-left project coordinates to centered GL coordinates. Alpha is zero outside the placement. Base dissolve alpha maps to the existing transition plan. Base titles render per item while an overlay is active so the extra footage is the top layer.

Overlay audio starts muted, has independent gain and a PCM duration cap, and is excluded from music ducking. Existing original/music/voice settings remain intact. Multiple video inputs use the established frame processor in preview and export, preserving frame ownership, source timestamps and encoder EOS rules. Dormant or fully silent/invisible placements omit the extra sequence. See [overlay validation](docs/validation/overlay.md) and [Media3 compositor geometry](https://github.com/androidx/media/blob/1.11.1/libraries/effect/src/main/java/androidx/media3/effect/OverlayMatrixProvider.java).


Media3 1.11.1's frame processor constructs overlay settings before calling `getOutputSize` for the same packet. The overlay scale getter therefore resolves lazily at draw time, after that packet's input size is known. A gap can use a one-pixel texture; eagerly caching its dimensions would magnify the first real overlay frame after a paused seek. The compositor and getter run on the same ordered GL thread. See [the SDK call order](https://github.com/androidx/media/blob/1.11.1/libraries/effect/src/main/java/androidx/media3/effect/DefaultGlTextureFrameCompositingProcessor.java).


The lazy settings wrapper explicitly forwards every OverlaySettings getter. Kotlin interface delegation does not forward Java default methods here; relying on it would apply the default centered anchor and full opacity while retaining only the custom size. Paused forward/backward seek images and decoded export bounds exercise the actual native settings path.


Positioning mode temporarily disables vertical page scrolling, while retaining programmatic scrolling to the preview. This lets the guide own diagonal pans; otherwise the parent's vertical recognizer can accept before the two-dimensional pan recognizer. Done positioning restores page scrolling. Removing the overlay also restores scrolling even if positioning state was active.
