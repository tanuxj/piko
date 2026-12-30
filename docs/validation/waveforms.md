# Audio waveforms and direct trim

Validated on 2026-12-23 with the local Android 15 x64 software emulator. No physical phone has been tested. Screenshots are from the running app: [loaded waveforms](waveforms-ready.png) and [trimmed clips](waveforms-trimmed.png).

## Fixture and source peaks

`make_waveform_fixture.py` creates a new, separately named QA project and refuses to replace an existing project. Two three-second video cuts give six seconds of timeline. Original sound is a 440 Hz tone at 20%; two music placements share one eight-second 880 Hz PCM WAV, and a voice placement uses an eight-second 1760 Hz AAC file. Audio amplitude changes every half-second, including silent sections. Stereo channels have opposite phases to detect cancellation errors in waveform generation. No user project is modified.

The actual native cache has 800 PCM bins and 803 AAC bins at 10 ms. Every PCM bin matches independent maximum-absolute-channel calculation exactly. AAC section-interior median peaks differ from independent FFmpeg decoding by at most 0.000014365; packet edges are excluded from this AAC comparison because decoder priming may differ. These are amplitude comparisons, not perceptual listening tests. See [cold-cache measurements](waveform-cache-cold.json).

Only two sources are decoded for the three placements. After trim, undo/redo, zoom and scroll, both cache modification times and peak data remain unchanged: [cache reuse](waveform-cache-after-trim.json). PCM encodings, malformed cache records, changed source metadata, range bounds, cancellation, errors and retry also have focused automated tests.

Force-stopping and reopening the app retains the edited project. Native logs report cache hits for both files on reopening, rather than decoding them again.

## Actual timeline gestures

The first music clip initially starts at 1000 ms with source range 1000–4000 ms. Dragging its right handle snaps the end to the next music clip at 5000 ms. Dragging its left handle snaps to the playhead at 1500 ms. The final clip starts at 1500 ms and uses source 1500–5000 ms. Requested 500 ms fades remain unchanged. Its neighboring music clip and overlapping AAC voice retain their own ranges, positions and gains.

Two Undo taps restore first the right-only edit, then the original range. Two Redo taps restore both changes, proving one revision per released gesture. Zooming and scrolling exposes the short neighboring clip's handles without changing the saved project. See [gesture checks](waveform-gesture-checks.json) and the [saved final plan](waveform-trim-plan.json).

Automated widget/domain tests additionally cover free millisecond trim, snapping ties, source/video bounds, minimum length, stable rows, handles retained during shrink, no-op/cancelled/stale drafts and viewport-limited waveform painting. Media-channel tests verify play/pause, scrub start/end, load/seek ordering and cancellation before/during export while waveform draining is involved.

## Export measurement

The final saved trim plan was exported through Piko as Smaller file, 720p, Up to 24 fps. Independent decoding finds all 144 H.264 frames across six seconds, 1280 × 720 pixels, with no more than 24 frames in any checked one-second window. The file is 551575 bytes. See [frame measurements](waveform-export-profile.json).

The AAC output was decoded to stereo PCM and measured on its left channel against independently decoded source files. Twenty-four windows cover the initial silence, new trim boundary, source amplitude steps, fitted fades and overlapping music/voice. All 440/880/1760 Hz gains match the saved plan within 0.010006 normalized gain (0.06 allowed). See [audio measurements](waveform-trim-metrics.json). This verifies that the new handle edits reach export while the neighboring placements retain their gains and timing; it does not certify perceptual quality on a phone.

## Reproducing the checks

From the project directory, with the emulator running and Piko installed:

```powershell
python docs/validation/make_waveform_fixture.py C:/tools/downloads/piko-waveform-fixture --seed
python docs/validation/check_waveform_cache.py C:/tools/downloads/piko-waveform-fixture docs/validation/waveform-cache-cold.json
# Open the QA project, perform the two handle edits and inspect/save its project JSON.
python docs/validation/check_waveform_cache.py C:/tools/downloads/piko-waveform-fixture docs/validation/waveform-cache-after-trim.json --reuse docs/validation/waveform-cache-cold.json
# Export Smaller file, 720p, Up to 24 fps through Piko, then pull that MP4.
python docs/validation/check_waveform_trim.py docs/validation/waveform-trim-export.mp4 docs/validation/waveform-trim-plan.json C:/tools/downloads/piko-waveform-fixture docs/validation/waveform-trim-metrics.json
python docs/validation/check_export_profile.py docs/validation/waveform-trim-export.mp4 1280 720 6 24 docs/validation/waveform-export-profile.json
```

Reusing an already seeded fixture does not require `--seed`. Generated MP4s remain ignored local artifacts. Python verification uses the existing development-only numpy/imageio-ffmpeg tools; these are not app dependencies.
