Latest creator tool: [picture-in-picture overlays](overlay.md).

# First Android media proof

The following records the first video milestone. See [independent audio verification](audio.md) for the subsequent music/narration track, its saved edits, and decoded export checks.

The latest [shared timeline and voice verification](multitrack.md) covers recording, three time-aligned lanes, drag edits, and actual two-source audio mixing.

[Transform and title verification](visuals.md) covers native preview, saved visual edits, and independently decoded rotation, crop, placement, and title timing in a real MP4 export.

[Clip color verification](color.md) covers all four controls, Reset and undo, reopening, and pixel comparisons between native preview and the exported chart.

[Audio fade verification](fades.md) covers independent music/voice ramps, shortened fades, staged controls, undo, persistence, and measured gain curves in a real mixed export.

[Transition verification](transitions.md) covers Cut and Cross Dissolve, fitted timeline timing, saved history, paused preview seeks, and the generated three-clip test.

[Motion and preview verification](motion.md) covers Start/End animation, source continuity after split, measured marker exports, tagged SDR compatibility and before/after seek timings.

[Playback and export profiles](playback-exports.md) covers live scrubbing, Fast/Clear preview, Replay, export presets, selected canvas sizes and decoded frame-rate limits.

[Multiple audio clips](audio-clips.md) covers independent music/voice placements, overlaps, splitting inside a fade, clip edits and a seven-tone decoded export.

[Audio waveforms and direct trim](waveforms.md) covers real PCM/AAC peaks, source-cache reuse, snapped handles, undo/redo and an independently measured trimmed export.

[Voice balance](ducking.md) describes music ducking, migration, controls, automation boundaries and the known-tone verification fixture.

[Clip speed](speed.md) covers constant speed presets, source-anchored timing, precise timeline arithmetic, pitch preservation and repeatable source-clock fixtures.

[Freeze frames](freeze.md) covers captured looks, held-image timing, silent original audio, resumption, image ownership and migration.

Host: Windows 11, Flutter 3.50.3, Dart 3.14.3, Java 21. Device: local `piko_api35` Android 15 x64 emulator with software graphics. No physical phone or iOS device has been tested.

The app's actual screens are captured in [home.png](home.png), [editor.png](editor.png), [export.png](export.png), and [playback.png](playback.png). These are emulator captures, not design mockups.

## Fixtures

The two public Flutter API documentation sample videos were downloaded to the development host and copied into the emulator's Downloads folder:

- [bee.mp4](https://flutter.github.io/assets-for-api-docs/assets/videos/bee.mp4), inspected duration 4037 ms, 1280 × 720.
- [butterfly.mp4](https://flutter.github.io/assets-for-api-docs/assets/videos/butterfly.mp4), inspected duration 7541 ms, 1280 × 720.

Android's photo picker selected both files in one operation. Picker-generated display names were used by the app; imported files were copied into the project's private media directory.

## Edits and persistence

The first video was trimmed to 702–3335 ms and split at source time 2110 ms. Clip order was changed through the editor, undone, and redone. The saved project was inspected after each operation and reopened after an emulator restart and APK update.

| Export order | Source | Source in | Source out | Duration |
| --- | --- | ---: | ---: | ---: |
| 1 | Bee | 2110 ms | 3335 ms | 1225 ms |
| 2 | Butterfly | 0 ms | 7541 ms | 7541 ms |
| 3 | Bee | 702 ms | 2110 ms | 1408 ms |

The planned timeline totals 10174 ms. Both original asset records retain their full source duration.

## Export

Media3 exported a real MP4 into Android's `Movies/Piko` folder. The system Gallery `MovieActivity` opened and decoded it. A local copy is available as [export.mp4](export.mp4), an ignored generated artifact.

| Property | Inspected result |
| --- | --- |
| File size | 11,566,410 bytes |
| Movie duration | 10.1985 s |
| Video codec | H.264, MP4 sample entry `avc1` |
| Video dimensions | 1920 × 1080 |
| Video track duration | 10.19847 s |
| Audio sample entry | `mp4a`, exported with AAC requested |
| Audio track duration | 10.176 s |

Track types, dimensions, durations, and MP4 box boundaries were inspected independently on the host. The 24.5 ms difference from the planned timeline is less than one 29.97 fps source frame. This is not a frame-accuracy or perceptual audio-sync certification.

## Cancellation

A second export was started and cancelled while encoding. The editor returned to its available state, the private temporary MP4 was removed, and the existing file in `Movies/Piko` remained unchanged. See [export-cancelled.png](export-cancelled.png). Transformer runs on a dedicated Android handler thread so its synchronous codec cleanup does not block main-thread surface callbacks.

Another export was then completed and opened in Gallery with the same app session. Its independently inspected file size, codecs, dimensions, and track durations match the table above. No partial MP4 remained in the private cache after completion.

## Repeat

1. Run `scripts/piko.ps1 Emulator`, then `scripts/piko.ps1 Run`.
2. Copy two short SDR videos to the emulator and create a landscape project.
3. Import both videos through the picker. Trim, split, reorder, undo, and redo.
4. Leave and reopen the project; verify its clips and source ranges.
5. Preview, export, and play the result through the system Gallery.
6. Test unsupported media, low storage, long timelines, device lifecycle, and physical hardware before treating this as a production editor.
