# Voice balance / audio ducking

The new control lives under MUSIC beside Add music. Open Voice balance, turn on Lower music during voice, select Light/Medium/Strong, and Apply. Closing discards the staged settings. Each Apply is one undoable edit, and toggling off retains the chosen strength. Schemas 1–9 open with ducking off; schema 10 saves the settings.

The mix follows voice-clip placement, including pauses in a take. Muted/out-of-video takes and source time outside an inherited split envelope do not trigger it. Music eases down over the 200 ms before voice, stays low across overlapping/nearby takes (gaps up to 800 ms), then recovers over 600 ms. Light/Medium/Strong lower by 6/12/18 dB. Existing music volume/fades multiply this factor; original video sound and voices retain their chosen gains. This is clip-based automation rather than speech detection or loudness analysis.

## Automated checks

On 2026-12-23, static analysis is clean, all 94 Flutter and 62 Android JVM tests pass, and the x64 debug APK builds and installs on the Android 15 software emulator while retaining 12 local projects. The local Flutter Gradle plugin required a non-incremental in-process rebuild after a Kotlin cache failure; the app build then succeeded without a dependency/version change.

Flutter tests cover migration of all previous schemas, strict settings parsing, all preset round trips/native payloads, no-op Apply, undo/redo, persistence, edit preservation, staged UI cancellation/Apply, disabled editor controls and a 320 × 640 screen. Native JVM tests cover preset gain values, short/start/end boundaries, overlapping and nearby takes, separated recovery, mute/out-of-range exclusion, inherited voice envelopes, sample-rate conversion, forward/backward gain queries and the gain-provider unity-span contract.

## Reproducing the emulator check

`make_ducking_fixture.py` creates known stereo tones and seeds only a new owned Piko Voice Balance QA project, refusing an existing target. No user project is changed. Two video cuts give eight seconds. Three independent music placements include overlapping tracks, a silence gap, nonzero source-in and an inherited split fade. Seven voice placements exercise overlap, nearby takes, a later separated take, a muted take, an out-of-video take, and source time outside an inherited envelope. The initial project is schema 9 with no ducking field, exercising actual migration when Apply saves schema 10.

```powershell
python docs/validation/make_ducking_fixture.py C:/tools/downloads/piko-ducking-fixture --seed
# Open the QA project; use the actual Voice balance sheet, then capture its saved project.json.
# Export Smaller file / 720p / Up to 24 fps through Piko and pull the resulting MP4.
python docs/validation/check_ducking.py docs/validation/ducking-on.mp4 docs/validation/ducking-on-plan.json docs/validation/ducking-on-metrics.json
python docs/validation/check_export_profile.py docs/validation/ducking-on.mp4 1280 720 8 24 docs/validation/ducking-on-profile.json
# Switch off through the sheet and repeat with ducking-off filenames.
```

`check_ducking.py` independently decodes the exported AAC and measures original-video, both music, voice and excluded-take frequencies against the saved clip gains/fades and the fixture's known voice groups. It checks 26 windows, including attacks, holds, recovery, overlapping voices and the muted-take interval. Generated MP4s remain ignored local artifacts. Host Python dependencies are development-only numpy/imageio-ffmpeg, already used by the earlier validation tools.

## Actual emulator controls

The actual screens show [Voice balance under MUSIC](ducking-music-control.png) and the [enabled Strong setting](ducking-sheet.png). Changing the switch and strength then closing preserves the complete schema-9 file. Applying Strong writes schema 10 while preserving all source assets, music/voice ranges, placement, gains, fades and split envelopes. A single Undo returns off/medium and leaves no earlier revision; Redo restores on/strong. See [state checks](ducking-state-checks.json) and [enabled saved plan](ducking-on-plan.json).

After the Off export, Undo restores enabled/Strong. Force-stopping and reopening Piko preserves the exact project document, and the reopened sheet shows Strong enabled: [reopened control](ducking-reopened.png). The QA editor is left paused with Voice balance enabled.

Preview playback reached the eight-second end with Replay available and no preview/runtime errors reported during the check. This confirms that the composition runs; measured mix verification uses the decoded exports rather than claiming emulator listening quality.

## Measured on/off exports

The same saved mix was exported through the actual settings sheet as Smaller file / 720p / Up to 24 fps, first with Strong enabled and then switched off (retaining Strong as the saved strength). Only `ducking` and the modification timestamp differ between the [on plan](ducking-on-plan.json) and [off plan](ducking-off-plan.json). The decoded checks pass for both.

| Measurement | Strong on | Off |
| --- | ---: | ---: |
| Canvas | 1280 × 720 | 1280 × 720 |
| Decoded H.264 frames | 192 | 192 |
| Maximum frames in a checked second | 24 | 24 |
| Last frame timestamp | 7.966667 s | 7.966667 s |
| Decoded AAC duration | 7.966667 s | 7.966667 s |
| File bytes | 607024 | 607024 |
| Maximum normalized tone-gain error, 26 windows | 0.041288 | 0.041273 |

The planned video duration is eight seconds; decoded audio is about 33 ms shorter, within the existing 120 ms audio tolerance. Tone-gain tolerance is 0.065. The largest enabled-music gain error is 0.017423; the overall maximum above is on the voice tone. Reports: [on audio](ducking-on-metrics.json), [off audio](ducking-off-metrics.json), [on frames](ducking-on-profile.json), [off frames](ducking-off-profile.json), and [actual export success screen](ducking-export.png).

Comparing hold sections directly, enabled music is 0.122669–0.127798 of the off level, against the requested −18 dB amplitude factor 0.125893. Original-video gain differs by at most 0.000386 and voice by 0.000499 between the two AAC exports. The excluded 3300 Hz take remains effectively silent. This directly checks that ducking reaches every placed music item and preserves voices/original sound, while the reference-window checks also cover ramps and existing fades. See [on/off comparison](ducking-on-off-comparison.json).

Physical-phone listening/performance, long edits and mixed-format hardware remain unverified.
