# Freeze frames

Select a video clip and put the playhead inside its unblended footage, with at least 0.1 seconds on each side. Freeze frame stages a 0.1–10 second hold with quick duration presets. Closing creates no edit or image. Insert captures the nearest source frame, preserves color/crop/rotation/flip, samples the current Motion pose, captures the visible title and resumes the original footage afterward. Original video sound pauses while music/voice keep their positions. Select the inserted tile for Hold duration. Both edits support undo/redo and reopening.

## Automated checks

All 116 Flutter and 75 Android JVM tests pass; static analysis is clean. Schema 12 retains generated PNG assets; schemas 1–11 retain their old speeds and edits. Focused tests cover source-cut constraints and speed conversion, captured pose/title timing, source/mix preservation, pinning overbooked dissolve requests, history/save/reopen, duration edits, splitting an image, malformed metadata and image-speed rejection. Channel tests cover waveform drain and file ownership/cleanup, while native tests check virtual versus encoded source durations and exclusive target creation. Sheet tests cover staging/cancellation/presets/Apply and a narrow screen.

## Fixture and repeat

The fixture copies only the existing local speed-test media: a four-second, two-color source with a white marker and 880 Hz original sound, plus independent 2640 Hz music and 3300 Hz voice files. No new audio is generated. The selected source range is 500–3500 ms at 1.5×. Rotation, crop, flip, animated zoom/position, color and a yellow HOLD title make look preservation observable. Music/voice retain fades and Medium Voice balance.

`make_freeze_fixture.py` seeds two new owned projects and refuses existing targets. Piko Freeze QA starts with one two-second clip; inserting at 0.8 s and extending the hold to three seconds gives five seconds. Piko Freeze Dissolve QA adds two videos and two 250 ms joins; its two-second freeze gives 9.5 seconds. Existing user projects are not replaced.

```powershell
python docs/validation/make_freeze_fixture.py C:/tools/downloads/piko-speed-fixture C:/tools/downloads/piko-freeze-fixture --seed
# In the actual app, insert at 0.8 s, adjust duration, and capture the saved project.json.
# Export the simple project with default Balanced / 1080p / source frame rate.
python docs/validation/check_freeze.py docs/validation/freeze-cuts.mp4 docs/validation/freeze-cuts-plan.json docs/validation/freeze-cuts-metrics.json source
# Export the dissolve project as Smaller file / 720p / Up to 24 fps.
python docs/validation/check_freeze.py docs/validation/freeze-dissolve.mp4 docs/validation/freeze-dissolve-plan.json docs/validation/freeze-dissolve-metrics.json 24
```

The checker streams RGB frames, verifies held marker/title stability and color/framing against the video before insertion, then checks the source clock resumes afterward. Decoded tone windows verify original-audio silence only during the hold and independent music/voice/ducking gains. Generated MP4s stay ignored local artifacts. Host verification uses the existing development-only numpy, Pillow and imageio-ffmpeg tools.

## Boundaries

Extraction chooses the nearest decoded source frame; it is not a sub-frame reconstruction. Holds are inserted outside blended joins. Existing visible dissolve lengths are preserved by saving effective overlap durations; Undo restores earlier requests. Image pixels are bounded to 1920 on the longest edge, matching the current 1080p export scope. Physical-phone listening/performance, HDR/wide-gamut sources, mixed camera orientations and long/large sources still need device testing.

## Actual controls, image and history

Validated on 2026-12-24 with the Android 15 x64 software emulator. The [Freeze sheet](freeze-controls.png) stages duration choices. Cancelling after choosing three seconds leaves the complete schema-11 document and media directory unchanged. Inserting two seconds captures source 1700 ms from the 1.5× clip; selecting Hold duration extends it to three seconds. Source ranges resume at the same 1700 ms boundary, and all independent audio/mix records remain unchanged. See the [inserted plan](freeze-inserted-plan.json), [extended plan](freeze-cuts-plan.json) and [state checks](freeze-state-checks.json).

Actual paused [before](freeze-before.png) / [after](freeze-after.png) previews have identical marker bounds with the upright HOLD title. Median background channels differ by at most three levels out of 255 across video/image decoding. The retained [raw source PNG](freeze-source.png) is 640 × 360; cropping, user rotation/flip, color and sampled framing are applied by the composition. Each image-insert and duration change undoes once. Two Redo taps reuse the exact same PNG ID, size and modification time; no second extraction is performed.

## Decoded export results

| Measurement | Simple cut project | Dissolve project |
| --- | ---: | ---: |
| Profile | Balanced, 1080p, source rate | Smaller file, 720p, up to 24 fps |
| Video timeline | 5.0 s | 9.5 s |
| Hold interval | 0.8–3.8 s | 0.8–2.8 s |
| Decoded frames | 180 | 228 |
| Last frame timestamp | 4.977778 s | 9.466667 s |
| Decoded AAC duration | 4.958667 s | 9.46 s |
| Interior hold frames checked | 84 | 44 |
| Maximum held marker movement | 0 px | 0 px |
| Maximum mean held RGB change (0–255) | 0.010345 | 0.001582 |
| Background change from preceding video | 2 / 255 | 3 / 255 |
| Marker change from preceding video | 4 px | 6 px |
| Maximum normalized tone-gain error | 0.015031 | 0.013336 |

Every checked held frame retains the title. Small differences from the video immediately before the hold allow source-frame sampling, the moving pose before the selected instant, image/video conversion and encoding. The background changes to the source's later color after the hold, verifying that footage resumes rather than advancing during the frozen interval. Original 880 Hz sound is absent during the hold and returns afterward. Independent 2640 Hz music, 3300 Hz voice, fades and Medium ducking match their saved timeline gains. Both decoded audio lengths are about 40 ms shorter than video, within the existing 120 ms tolerance. The capped export permits one frame of sliding-window boundary tolerance (25), while the uncapped source-rate export reaches 45 fps in 1.5× video sections.

Reports: [cut measurements](freeze-cuts-metrics.json), [dissolve plan](freeze-dissolve-plan.json), [dissolve measurements](freeze-dissolve-metrics.json). Screens: [1080p success](freeze-cuts-export.png), [720p dissolve success](freeze-dissolve-export.png). These fixtures verify engineering behavior; physical-phone listening and color/performance certification remain pending.

## Latest APK and reopening

The final debug APK was rebuilt and installed with data retained. Both exact saved project documents and their PNG sizes/modification times survive reinstall/reopen. A paused seek into the held interval of the dissolve project settles and renders the saved frame with its captured title: [reopened frame](freeze-reopened.png). The [state checks](freeze-state-checks.json) include the reopened marker bounds and title pixels; [before/after preview measurements](freeze-preview-comparison.json) record the original comparison. All 16 projects remain on the device. The emulator is left paused on the held frame.
