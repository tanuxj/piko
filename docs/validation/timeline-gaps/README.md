# Timeline dragging and spaces

29–30 December 2026. Fix for video clips only reordering instead of leaving spaces, and audio placement being difficult to control near the viewport edges.

## Behavior

- Tap a video clip and drag its middle, or hold and drag an unselected clip. The source position dims and a ghost shows the drop position.
- Moving a video clip leaves the vacated time empty. A drop into occupied time pushes following video clips forward. Independent music and voice placements retain their times.
- Gaps are saved as `gapBeforeMs`, visible in V1 and included in preview/export. Space before the first video is supported. Old projects load with zero gaps.
- Audio drags keep their first movement delta, show the same collision-resolved position as the controller, and include horizontal edge scrolling. Holding still carries sounds between music/voice tracks.
- Time scrolling at the viewport edges works while moving video/audio or carrying overlays. Cancellation, project replacement and pinch discard the draft. A completed move is one Undo entry.
- New split/ramp/cleanup pieces do not duplicate the incoming gap. Beat sync excludes gaps from source footage length. Brand intros, AI edits and bulk transitions avoid joins across empty time.

## Verification

The automated suites exercise gesture callbacks, hold vs quick drag, edge scrolling, cancellation, collision placement, fitted transitions, source preservation, fractional speed timing, save/load, migration, undo/redo and matching preview/export payloads. Native tests cover explicit gap timing, blank intervals, visibility of odd and even clips in a single sequence, and malformed bridge values.

The Android review uses a new **Timeline Drag QA** project. Its files are copied from the existing multitrack QA library; original project documents are compared against [the baseline](projects-before.json). The fixture has two main video clips, two short music placements, muted original audio and no voice or overlays, allowing actual exported black pictures and audio silence to be checked independently.

The export checker [check_export.py](check_export.py) decodes real output, checks picture content inside leading/middle gaps and both real clips, then measures decoded audio within each music clip and the space between them. It generates no media.

## Results

- **362 Flutter tests passed** in one complete run; **230 native JVM tests passed** with zero failures, errors or skipped tests. Static analysis is clean. The [checks record](checks.json) identifies the final APK and run logs.
- Actual Android drags created a **997 ms leading video gap** and **2413 ms middle video gap**, with audio placements unchanged. Moving the second music clip from 4000 ms to **5207 ms** left the video placements and first music clip unchanged. One Undo restored the audio placement; Redo restored the move. The placements survived leaving and reopening the editor. See [interaction results](interactions.json).
- The native player traversed the middle gap and reached 14.9 s of the 14.988 s project. A first device review caught the legacy single-input renderer rejecting custom compositor settings. Preview and export now select the compositor-capable processor whenever the composition requires it, including a single main track with gaps.
- Exported through the UI at **1280×720 with Keep source frame rate**, exercising the compositor path without a frame-rate limiter. [Decode metrics](export-metrics.json) confirm 449 frames with increasing timestamps, a last timestamp of 14.954 s, and 14.941 s of decoded audio. Both sampled video gap intervals have mean pixel value **0**. Both music clips decode to nonzero audio; their sampled intervening interval has RMS **0**.
- All **25 pre-existing project documents remain unchanged**, against both the initial and resumed-review snapshots. See [preservation results](project-preservation.json). The emulator retains its original 720×1600 override and 1.0 font scale. No sharing or publishing was invoked.

## Captures

| Check | Actual capture |
| --- | --- |
| Working timeline | [Final editor overview](editor-overview.png) |
| Video movement | [Leading gap](leading-gap.png), [space between clips](video-spacing.png) |
| Audio movement | [Music clip moved with an empty interval](audio-spacing.png) |
| Preview and persistence | [Black gap at the playhead](black-gap-preview.png), [reopened project playing after its leading gap](reopened-leading-gap-playback.png) |
| Export | [Keep source settings](export-settings.png), [saved MP4 confirmation](export-success.png) |
| Decoded output | [First video](decoded-first.png), [black middle gap](decoded-gap.png), [second video](decoded-second.png) |

The [exported project plan](project-exported.json) and [local MP4](timeline-gaps-export.mp4) are retained for review. Binary validation videos are excluded from version control. Audio continues to be bounded by the main video timeline; these changes do not turn an audio-only placement into a longer video project. Physical-phone performance has not been measured.
