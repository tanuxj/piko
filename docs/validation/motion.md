# Motion and preview validation

Tested on 23 December 2026 using Android 15 x64 `piko_api35`, software graphics,
and the debug APK. Existing projects were retained. No microphone or user media
was used to create the fixtures.

## Controls and saved edits

The new `Piko Motion QA` project uses generated 640×360 SDR H.264 footage:
a 100×60 white rectangle centered at (320,180) on a dark background. Its BT.709
color tags exercise the equivalent-8-bit SDR compatibility fix. Both selected
source ranges are 500–3500 ms from a four-second video.

Through the actual Motion sheet, Pan right established a 120% Start view at
X=−20%, Y=0. End zoom was changed independently to 175%, retaining X=20%, Y=0.
The timing thumbs were moved to 0.5–2.5 seconds into the trim; saved source
keyframes are exactly 1000–3000 ms. [Actual controls](motion-controls.png).
The second clip was seeded with the same requested animation to test a
nonzero composition start independently of the first.

The controller preserves source anchors through split/trim/reorder and
save/reload. Widget tests verify independent endpoints, staging, Reset/Cancel,
unchanged off-trim keyframes, Apply, and explicit removal. Removing an animation
keeps its Start view. Static crop/rotation/flip remain independent. Titles are
stationary downstream of the animated footage.

## Actual exports

| Case | Duration | Decoded frames | Geometry checks | Maximum spatial error |
| --- | ---: | ---: | ---: | ---: |
| Two animated clips with a Cut | 6.000 s | 180 | All 180 frames | 2.50 px |
| First clip split, then Cross Dissolve into the second | 5.000 s | 150 | 120 non-overlap frames | 2.55 px |

The second case was created by splitting at timeline 1.5 seconds through the UI
and adding a one-second dissolve between the right half and the second video.
The split source ranges are 500–2000 and 2000–3500 ms; both retain the same
1000–3000 ms keyframes. The other clip starts at timeline 2 seconds.

Both exports are real 1920×1080 H.264/AAC MP4s. The independent decoder checker
projects marker bounds from the intended poses and normalized canvas positions.
It also checks that yellow title bounds stay fixed while the footage moves.
Overlapping markers are skipped for single-marker geometry because they occupy
two different positions during a dissolve.

Media3's [frame aggregator](https://github.com/androidx/media/blob/1.11.1/libraries/transformer/src/main/java/androidx/media3/transformer/FrameAggregator.java)
selects secondary input at or after the primary timestamp. For that lane only,
the checker accepts the intended pose at the primary time or one source frame
later (33.33 ms at 30 fps), retaining a seven-pixel spatial tolerance for each.
The primary lane and cut-only export receive no such timing allowance. Frame
offset counts are recorded; this is not a frame-accuracy certification.

Original audio is a 440 Hz tone at 40% volume, with independent 1760 Hz music
and 2200 Hz voice at their previously verified placements and fades. The cut
export's maximum normalized gain error is 0.0232; the dissolve export's checked
gains have maximum error 0.0464, below 0.06. Same-frequency source tones can
change phase at cuts or interfere during overlap, so their separate gain cannot
be inferred from a single spectral projection in those windows. Those source
measurements are marked ambiguous; independent music and voice remain checked.
The separate five-frequency transition regression passes all 210 frame checks
and all audio checks with the new build.

Artifacts: [cut export](motion-cuts-export.png), [cut measurements](motion-cuts-metrics.json),
[cut input settings](motion-cuts-plan.json), [dissolve export](motion-dissolve-export.png),
[dissolve measurements](motion-dissolve-metrics.json),
[dissolve input settings](motion-dissolve-plan.json),
[actual preview](motion-preview.png), and
[transition regression](motion-transitions-regression.json).
The [reopened demo](motion-reopened.png) retains all three animated clips and the
dissolve after the final APK reinstall; the private temporary-export cache is empty.
Plans omit private file paths. Generated host MP4s are ignored by source control;
the successful exports remain in the emulator's Movies/Piko.

## Preview work

Preview canvases change from 1920×1080 to 960×540 for landscape, and use half
dimensions for portrait/square too. This reduces rendered pixels to one quarter.
Title raster sizes scale accordingly; exports stay at the full project canvas.
The editor also skips identical paused-state events instead of rebuilding every
150 ms. Ordinary tagged BT.709 8-bit SDR inputs no longer hit Media3's
external-texture color-description mismatch. Different color models and bit
depths are not relabeled.

The same four paused seeks were measured on the existing three-color transition
fixture before and after, requiring two matching screenshots per seek:

| Target | Before | After |
| --- | ---: | ---: |
| 3.5 s | 5.094 s | 5.234 s |
| 4.5 s | 4.578 s | 3.422 s |
| 5.5 s | 3.078 s | 3.062 s |
| 2.5 s | 6.890 s | 5.515 s |
| Total | 19.640 s | 17.233 s |

That is about 12% less total wait in one development-load check, with matching
expected display colors. It is an indicative software-emulator comparison,
not a device benchmark. Individual seeks still take several seconds. Raw
captures/measurements are in [baseline](motion-baseline/transitions-preview-metrics.json)
and [after](motion-preview-performance/transitions-preview-metrics.json), with a
[comparison summary](motion-preview-performance/summary.json).

## Repeat and boundaries

Static analysis is clean. All 55 Flutter tests and 34 Android JVM tests pass.
Native tests include motion timing, source/sequence offsets, split continuity,
backwards sampling, rejected inputs, full-size export canvases, and narrow color
hint normalization. Android x64 builds/install retain saved projects.

```powershell
python docs/validation/make_motion_fixtures.py C:/tools/downloads
# --seed creates a new QA project and refuses to overwrite an existing one.
python docs/validation/check_motion.py docs/validation/motion-cuts-export.mp4 docs/validation/motion-cuts-plan.json docs/validation/motion-cuts-metrics.json
python docs/validation/check_motion.py docs/validation/motion-dissolve-export.mp4 docs/validation/motion-dissolve-plan.json docs/validation/motion-dissolve-metrics.json
```

The preview checker requires the transition fixture open and paused, at the top
of the editor on a 720×1600 emulator. It accepts an optional capture directory.
Checking needs numpy/imageio-ffmpeg; preview capture also needs Pillow and adb.
Physical-device performance, HDR/mixed formats, portrait/square visual parity,
long timelines and interruptions still need validation. Motion currently has two
linear keyframes for footage zoom/position; easing, extra points and animated
titles/color are not implemented.
