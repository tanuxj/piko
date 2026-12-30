# Picture-in-picture verification - 2026-12-24

Piko now stores one optional video overlay in schema 13. It has independent source trim, start time, position, size, opacity and volume. Imported overlays start muted. Main video controls the final duration. Closing settings discards the draft; Apply and each released positioning gesture save one undoable change.

## Automated checks

- 124 Flutter tests pass. The eight overlay tests cover geometry, source validation, schema compatibility, bridge data, saving/history, staged sheet changes, movement, resizing and cancellation. The full suite was rerun after the final resize accumulation correction.
- All 79 Android JVM tests pass, including four overlay tests for canvas aspect, precise visible timing, dormant placements and malformed inputs.
- Static analysis is clean. The debug APK builds and installs with the existing projects retained.

Preview and export share the native composition builder. The overlay is above the base video and its titles; underlying dissolves keep their existing timing and alpha plan. Overlay sound is excluded from music ducking. Geometry uses the actual input size at GL draw time: Media3 reports that size after requesting overlay settings. The settings wrapper explicitly forwards Java interface getters so Kotlin does not replace position or opacity with their defaults.

## Paused preview and sheet controls

The owned six-second fixture places a 35% wide overlay at (10%, 10%), with 50% opacity and volume. Its source range is 0.5-3.5 seconds, starting at one second in the timeline. The existing local fixture contains a white marker and changes background color; no new music or audio was generated.

Forward and backward seeks produce identical preview pixels. Before/after-placement pictures also match exactly. Measured bounds are `[72, 39, 324, 183]`, within one pixel of the requested bounds. The white-marker opacity estimate is 0.511-0.515 for a requested 0.5. See [preview metrics](overlay-preview-metrics.json), [preview](overlay-preview.png), [backward seek](overlay-backward.png), [before](overlay-before.png) and [after](overlay-after.png).

Through the real settings sheet, source-out changed from 3.5 to 3 seconds, start from 1 to 3 seconds, opacity to about 80%, volume to 25%, and size to 50.5% at the top right. One Undo restored the prior source/mix/geometry; Redo restored the applied values. Cancel left the saved project unchanged. History timestamps intentionally advance. See [sheet results](overlay-ui-sheet.json) and [settings](overlay-settings.png).

## Freeze integration export

A one-second hold was inserted at one second through the existing Freeze frame UI. The overlay retains its one-second start and plays above the held picture before the footage resumes. Original sound is muted; music and voice keep their independent timing and gains.

The actual 720p export with a 24 fps limit decodes to 168 video frames over seven seconds. Timestamps increase, the video reaches the planned end, and audio duration agrees. Overlay bounds `[128, 72, 576, 324]` exactly match the requested rectangle. White-marker opacity estimates are 0.4955-0.4976. All 162 checked interior video frames match expected background/marker blending within 1/255, including the held picture and the overlay ending at four seconds.

The 880 Hz overlay remains at half volume while voice balance lowers the independent 2640 Hz music. The 3300 Hz voice keeps its own level. Audio windows also confirm silence on the overlay track before/after placement and music continuing to the final video end. See [export metrics](overlay-freeze-720-24.json), [saved plan](overlay-freeze-project.json) and [held PNG](overlay-hold-frame.png). The local rendered file is `overlay-freeze-720-24.mp4`; validation MP4s are ignored by Git.

## Dissolves and export comparison

A second actual export keeps the overlay above three base clips joined by two 250 ms dissolves. All 126 checked interior frames match the base blend, overlay source clock, geometry and marker opacity within 3/255. This exercises three simultaneous video inputs. See [dissolve metrics](overlay-dissolve-720-24.json) and [saved plan](overlay-dissolve-project.json). The local movie is `overlay-dissolve-720-24.mp4`.

| 720p / up to 24 fps | Duration | Decoded frames | Checked interior frames | Maximum pixel error |
| --- | ---: | ---: | ---: | ---: |
| Cuts plus one-second freeze | 7.0 s | 168 | 162 | 1/255 |
| Two dissolves | 5.5 s | 132 | 126 | 3/255 |

Across both exports, 45 measured tone levels match the saved mix within 0.013881 normalized gain. The frame limit preserves timestamps; it does not promise constant frame spacing. Both files reached the native success dialog and were independently decoded on the host.

## Import and positioning controls

An overlay was replaced through Android's photo picker and Downloads browser. The MP4 was copied into the project's private media directory with a generated asset ID. Its default opacity is 100% and volume is zero; source-out matches the probed media duration (4021 ms). Main clips, music, voice, transitions and ducking stayed unchanged. One Undo restored the earlier layer; Redo restored the imported layer and its retained file. See [import results](overlay-import.json).

Real diagonal move/resize gestures were exercised, with one Undo per released gesture. During positioning the page stays at the preview so the vertical scroll recognizer cannot steal diagonal gestures. A further regression test sends multiple resize updates before a redraw and checks their total movement; the draft now accumulates every update rather than replacing earlier movement from the same frame. See [gesture results](overlay-ui-gestures.json), [moved layer](overlay-moved.png) and [resized layer](overlay-resized.png).

After installing the final APK and restarting the app/emulator, the imported overlay reopened with the same asset reference, trim, start, geometry, opacity and mute setting. A (-100, -80) pixel diagonal resize produced width 0.197016155621496, against 0.197016155621497 expected. One Undo restored the prior layer; main tracks stayed unchanged. All 18 projects remain present. See [final UI measurements](overlay-final-ui.json), [resize precision](overlay-resize-precision.png) and [final editor](overlay-final.png). The editor is left paused with positioning mode closed.

## Reliability limits

A prolonged emulator session with repeated full preview reloads encountered Goldfish decoder failures, player-release timeouts and an AAC encoder initialization failure during a 1080p attempt. No partial export was published. Restarting only Android also produced System UI stalls. A cold restart of the emulator process with software graphics, two cores and 1536 MB RAM restored the isolated 720p export checks. All 18 project directories were retained; the existing 16 projects were not edited.

This is not physical-phone performance or listening certification. PiP at 1080p, prolonged rapid editing, mixed camera formats, HDR, portrait camera footage and interruptions need device testing. One rectangular layer at normal speed is supported; masks, multiple overlays and overlay animation remain future work. During positioning, page scrolling pauses so diagonal pans reach the guide. Done positioning restores scrolling. The outline updates during a drag; native video updates on release.

## Repeat

Use the existing local speed-test fixture files. `make_overlay_fixture.py` creates two new owned projects and refuses to replace either existing ID. Change the QA identities deliberately for another independent run; never overwrite a user's project.

```powershell
python docs/validation/make_overlay_fixture.py C:/tools/downloads/piko-speed-fixture C:/tools/downloads/piko-overlay-fixture --seed
python docs/validation/check_overlay_preview.py docs/validation docs/validation/overlay-project.json
python docs/validation/check_overlay.py docs/validation/overlay-freeze-720-24.mp4 docs/validation/overlay-freeze-project.json docs/validation/overlay-freeze-720-24.json 24
```

The preview checker uses raw 720x1600 emulator captures with positioning guides hidden. The export checker independently decodes frame timestamps, geometry, opacity, tiny background/marker crops for every frame, audio duration and tone levels. It does not treat a saved JSON file or a successful export dialog as sufficient evidence.
