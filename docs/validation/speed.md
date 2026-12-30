# Clip speed

Select a video clip, open Speed, choose 0.5×/1×/1.5×/2×, then Apply speed. The sheet stages presets and Reset, reports resulting clip/video lengths, and discards changes on close. Each Apply creates one revision; equal Apply is ignored. Original audio changes duration with pitch preserved. Music/voice keep their own start positions and rates, stop with video, and retain volume/fades/Voice balance.

## Automated verification

All 102 Flutter and 69 Android JVM tests pass with clean static analysis. The APK builds and installs on the local Android 15 x64 software emulator. Focused checks cover every preset, schema 1–10 migration, malformed speeds, source-preserving trims, split position/minimum length/transition exclusions, no-op/history/persistence, staged presets/Reset/cancellation/Apply and a 320 × 640 screen.

Native duration arithmetic is checked directly against the pinned Media3 SpeedProviderUtil for each preset, including odd source ranges. Both Dart and Kotlin retain microsecond clip/start times rather than repeatedly rounding each clip to milliseconds. A thousand 1000 ms clips at 1.5× total 666666000 µs; rounding each clip first would incorrectly add 334 ms. Dissolves retain requested whole milliseconds and fit against available output durations, preserving existing 1× fitting behavior. Source-anchored title windows and motion curves are tested across every speed, split and backward queries. The original-audio frame cap uses time-stretched output duration and honors seek offsets.

## Repeatable fixture

`make_speed_fixture.py` generates one four-second, 30 fps source with a white marker, a color change at source two seconds, and an 880 Hz original-sound tone. Separate 2640 Hz music and 3300 Hz voice files let the decoded check distinguish original sound from independent placements. Every video clip uses source 500–3500 ms, source-anchored horizontal Motion and a yellow title shown over source 1000–3000 ms.

It seeds two new owned projects and refuses existing targets: Piko Speed QA (cuts) and Piko Speed Dissolve QA (three 250 ms dissolves). The cuts project starts with speeds 1×/1×/1.5×/2× so applying 0.5× through the actual sheet exercises a real change. Final speeds in both are 0.5×/1×/1.5×/2×. Planned durations are 12.5 s for cuts and 11.75 s for dissolves. Existing user projects are not modified.

```powershell
python docs/validation/make_speed_fixture.py C:/tools/downloads/piko-speed-fixture --seed
# Open Speed QA, apply 0.5× to the first clip, and save its actual project.json.
# Export Smaller file, 720p, Up to 24 fps, then pull the resulting MP4.
python docs/validation/check_speed.py docs/validation/speed-cuts.mp4 docs/validation/speed-cuts-plan.json docs/validation/speed-cuts-metrics.json
# Open Speed Dissolve QA and repeat with speed-dissolve filenames.
```

`check_speed.py` streams decoded RGB frames to keep memory bounded. Outside joins it checks every marker rectangle against source-retimed Motion, the background's source-clock color, and retimed title visibility away from edge-frame tolerances. Output timestamps must increase and reach the complete timeline; a frame-rate limit may leave variable cadence on slow footage. Independent audio windows check original tone pitch, music/voice gains and fades, and the fixed-timeline Voice balance envelope. Generated MP4s remain ignored host artifacts. Python verification uses the existing development-only numpy/imageio-ffmpeg tools.

Physical-phone playback/listening, mixed frame rates and longer/mixed-format edits remain unverified. This adds constant per-clip speeds with pitch preservation; speed ramps, reverse playback and optical-flow interpolation remain future work.

## Actual controls and cut export

On 2026-12-23, the running app shows the [Speed sheet](speed-controls.png), [longer timeline after Apply](speed-timeline.png), and [paused 0.5× preview near five seconds](speed-preview.png). Selecting 2× then closing preserves the original document. Reset is staged; selecting 0.5× and Apply changes the first three-second source trim to six presentation seconds, making the four-clip project 12.5 s. All source ranges, transforms, title/motion anchors, assets, transitions, music/voice records and mixing settings remain unchanged. A single Undo restores 1× with no earlier revision; Redo restores 0.5×. See [state checks](speed-state-checks.json).

The actual cut export at 720p / Up to 24 fps decodes to 246 variable-cadence frames through 12.466667 s, covering the complete 12.5 s timeline. All 246 marker rectangles match retimed motion within 1.556 pixels. The checker also passes 232 source-clock color samples and 212 title-visibility checks away from source-frame boundaries. Eighteen audio windows retain the original 880 Hz pitch (within a 5 Hz FFT-bin tolerance) and match original/music/voice/ducking gain within 0.011199. Decoded audio lasts 12.489333 s. See the [saved cut plan](speed-cuts-plan.json), [decoded cut measurements](speed-cuts-metrics.json), and [export success](speed-cuts-export.png).

## Dissolve export

The second actual 720p / Up to 24 fps export combines all four speeds with three 250 ms cross dissolves. All 228 frames decode through 11.733333 s, covering the 11.75 s timeline. Outside ambiguous blended geometry, all 213 marker rectangles match retimed Motion within 3.334 pixels, with 200 source-color and 184 title checks. Seventeen audio windows retain the 880 Hz pitch and match music/voice/ducking/original gains within 0.011418 outside join-phase ambiguity. Decoded audio lasts 11.721333 s, within the 120 ms audio tolerance. See the [dissolve plan](speed-dissolve-plan.json), [decoded measurements](speed-dissolve-metrics.json), and [export screen](speed-dissolve-export.png).

Frame counts intentionally differ from duration × 24: slower footage keeps its available frames and the encoder limit drops excess frames from faster sections. A globally bucketed frame cap can place 25 frames in a sliding one-second window due to boundary alignment; both checks allow that one-frame boundary tolerance. All timestamps increase, source clocks follow the selected rates, and both video tracks reach the planned end. Blended marker geometry is excluded rather than attributing a mixed rectangle to one clip. Native transition tests continue to verify overlap weights separately.

## Reopening and preview seeks

Force-stopping and reopening Piko preserves the exact saved cut-project document and all four speeds. The library still lists all 14 projects. Paused forward seeks into the 1.5× and 2× segments show the correct source-clock backgrounds, title visibility and marker position. Returning backward to the 1.5× segment restores the same green background, 170 yellow-title pixels and marker center at X = 406. The early 2× view is blue with no title and marker center at X = 296. See [1.5× preview](speed-preview-fast.png), [2× preview](speed-preview-twice.png), [backward seek after reopening](speed-reopened.png), and [saved state/pixel checks](speed-state-checks.json). The editor is left paused at the start.
