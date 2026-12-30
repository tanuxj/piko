# Multiple music clips and voice takes

Verified on 23 December 2026 using the Android 15 / API 35 x64 software emulator. All 68 Flutter tests and 46 Android JVM tests pass, static analysis is clean, and the Android debug APK builds and installs retaining projects. This checks generated media, not microphone recordings or personal footage. Physical-phone listening and performance remain unverified.

## Fixture and UI edits

`make_audio_clips_fixture.py` creates a new, owned **Piko Audio Clips QA** project and refuses to overwrite an existing target. The nine earlier projects remain in the library; this fixture adds a tenth. It starts with two 3-second video cuts, two overlapping music placements and three voice takes, including a gap between takes. Each file contains a distinct generated sine tone at amplitude 2000/32768 per channel.

Performed through the emulator UI:

- Split the first music placement at 1000 ms, inside its 2000 ms fade-in. The left source range is 500–1500 ms and the right 1500–4500 ms. Both retain the original source envelope, 500–4500 ms, with 2000 ms in and 1000 ms out. See [the split fade explanation](audio-clips-split-fades.png).
- Edited the other music file independently: gain 30% → 25%, source-out 4500 → 4000 ms, retaining source-in 1000 ms and start 2500 ms.
- Dragged the third voice take from 1500 → 2000 ms. The other takes retained their start times.
- Used Music → Android's audio picker → Downloads to import the one-second 3960 Hz fixture at playhead 4997 ms. This appended a fourth music placement and retained all existing sounds.
- Reopened the saved project after restarting the app/emulator. All four music and three voice placements retained their edits. The [reopened clip list](audio-clips-reopened.png) exposes each independent entry.
- Removed only music placement 4 through its menu, leaving three music and three voice placements. Undo restored the fourth placement. A saved JSON comparison found every project value unchanged except updatedAt. Playback subsequently reached the six-second end with Replay available and no preview error.

The [initial overlapping timeline](audio-clips-timeline.png) shows separate selectable rows for simultaneous sounds. The final [sanitized expectation plan](audio-clips-plan.json) includes four music placements, three voice placements and every source range, volume, fade and split envelope used by the checker. Disjoint placements share native audio sequences; the seven placements use four added-audio sequences plus the original video sequence.

## Decoded export

Exported the edited project using Smaller file, 720p and the 24 fps limit. The H.264/AAC MP4 is 551,230 bytes. All 144 video frames decode at 1280 × 720; presentation times span 0–5.966667 seconds and the average is 24 fps for the six-second timeline. The AAC stream decodes to 5.982667 seconds.

The independent checker measures seven frequencies (440, 880, 1760, 2200, 2640, 3300 and 3960 Hz) in 19 windows covering fades, overlap, the split boundary, silence gaps, the later take, and the imported sound. It compares measured gains with the saved plan, including source-anchored split envelopes. Maximum normalized gain error is **0.013903**, below the 0.065 tolerance. Peak decoded PCM is 0.087485. See [audio measurements](audio-clips-720p24-metrics.json) and [video timestamps](audio-clips-720p24-video-metrics.json).

The checker examines one original stereo channel. It deliberately avoids FFmpeg's default stereo-to-mono sum, which boosts identical stereo channels and would misstate placement gains. The complete MP4 is decoded; tone measurements sample the listed windows and do not constitute a perceptual audio certification.

During the resumed test session the emulator loaded an older snapshot that lacked the recent generated QA projects. Only the three missing, generated QA directories were restored from saved manifests and source fixtures, with overwrite refusal and owned-path checks. Existing project directories were not replaced. The restored schema-7 transition, schema-8 motion and schema-9 audio projects all loaded in the library alongside the seven older projects.

## Automated coverage

Flutter tests cover all pre-schema-9 migrations, deterministic legacy IDs, full-array persistence, duplicate/missing IDs, immutable lists, repeated placements of a shared file, targeted edits/removal, stale IDs, undo/redo, reopening, video cutoff, native payloads, overlap row layout, per-tile movement/selection, and clip menus. Split tests cover boundaries, splitting inside a fade, further splits, retaining envelopes on movement/volume edits and retiming only the clip whose range/fades change. Existing motion, transition, color, visual, playback and export tests remain passing.

JVM tests independently cover packing touching/gapped clips, separate overlap sequences, video cutoff, mute/out-of-range exclusions without deleting source edits, malformed requests, duplicate IDs and source-envelope gain values. Encoded tone measurements exercise the actual Media3 item processors, inter-item gaps, source clipping and mixer together.

## Repeat

```powershell
python docs/validation/make_audio_clips_fixture.py C:/tools/downloads/piko-audio-clips-fixture --seed
# In the emulator, perform the edits above and export, then pull the MP4.
python docs/validation/check_audio_clips.py docs/validation/audio-clips-720p24.mp4 docs/validation/audio-clips-plan.json docs/validation/audio-clips-720p24-metrics.json
python docs/validation/check_export_profile.py docs/validation/audio-clips-720p24.mp4 1280 720 6 24 docs/validation/audio-clips-720p24-video-metrics.json
```

The seed command requires a fresh owned QA target and an attached emulator. Generation without `--seed` only creates host fixtures. Python, NumPy and imageio-ffmpeg are installed on this host. MP4s are ignored local artifacts. Saved legacy projects migrate on load and write schema 9 on their next edit.

Audio overlaps sum at the chosen clip gains. Waveforms, ducking, automatic loudness normalization, audio effects, and recording over moving preview remain future work. Device decoder resources bound simultaneous playback; large mixes, mixed formats/sample rates, long timelines and real-phone interruptions still need hardware validation.
