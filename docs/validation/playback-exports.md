# Playback and export profiles

Verified on 23 December 2026 with the API 35 Android x64 software emulator on this Windows laptop. Static analysis is clean, 60 Flutter tests and 41 Android JVM tests pass, and the debug APK builds and installs retaining projects. No physical phone was available.

## Playback

Used the existing generated **Piko Motion QA** fixture described in [motion.md](motion.md): split source-anchored motion, one 1-second dissolve, timed titles, original sound, and independent music/voice fades. No microphone recording or personal media was used.

- Clear preview rendered the first paused frame. Switching to Fast retained the project and displayed its lower-resolution native canvas.
- Three bidirectional slider drags ended at 3498 ms. Native debug logs recorded seeks at 2078, 1991, 1006, 2630 and finally 3498 ms; the settled UI remained at 70%, paused, without Preparing preview. The marker and AGAIN title matched that point in the clip. See [Fast preview after scrubbing](preview-fast-scrubbed.png).
- Playback reached 5 seconds and exposed Replay. Replay returned to zero. Sending the app to the background immediately after Replay, then resuming, retained a paused player at zero.
- Export completion restored preview. The preparing label appears while a new player/frame catches up. Emulator scheduling and software rendering still introduce noticeable delays; this is functional verification, not a phone performance benchmark.
- Closing a changed export draft left published files unchanged. Cancelling a subsequent 1080p encode at 51% left the published file list unchanged, removed the private temporary MP4, and restored paused preview at 3 seconds. See [preview after cancellation](preview-export-cancelled.png).
- Removing the QA dissolve for the cut-only test and then using Undo restored it. A comparison with the pre-test project JSON found every edit value unchanged; only updatedAt differed. The project library still contained the same nine projects.

Flutter tests cover latest-only timer behavior and cancellation of delayed drag requests, export draft cancellation, preset selection, frame-rate selection, and option validation. JVM tests cover latest-only seek state, replacing an older pending target with the current position, profile dimensions/bitrates, malformed requests, global frame buckets and downstream retry behavior.

## Export

[Export settings](export-settings.png) is a real emulator capture of Smaller file, 720p and the 24 fps limit. Resolution, title rendering and frame timestamps were checked on decoded MP4s, not inferred from the settings panel or nominal FPS metadata. The FFmpeg checker uses passthrough output and records every presentation timestamp. Actual file sizes are well below the estimates for this simple synthetic scene; estimates are bitrate budgets, not promises.

| Settings | Canvas | Duration | Decoded frames | Actual average | Size |
| --- | --- | ---: | ---: | ---: | ---: |
| Smaller file, 24 fps limit, dissolve | 1280 × 720 | 5 s | 120 | 24 fps | 721,092 bytes |
| Higher quality, Keep source, dissolve | 1920 × 1080 | 5 s | 150 | 30 fps | 926,330 bytes |
| Smaller file, 24 fps limit, cuts | 1280 × 720 | 6 s | 144 | 24 fps | 690,670 bytes |

The 720p export checks all 96 unambiguous non-overlap frames against the predicted moving rectangle: maximum spatial error is 2.20 pixels. The 1080p export checks 120 such frames with maximum error 2.55 pixels. Timed yellow titles remain stationary at both sizes. Both exports' decoded audio envelopes have maximum normalized gain error 0.04638, within the existing 0.06 tolerance. The secondary video lane permits one source-frame sampling offset, and identical-frequency original sound at cuts/overlaps is phase-ambiguous, as documented in the original motion check.

Measurements: [720p timestamps](export-720p24-metrics.json), [720p motion/audio](export-720p24-motion-metrics.json), [1080p timestamps](export-1080p-higher-metrics.json), [1080p motion/audio](export-1080p-higher-motion-metrics.json). Generated MP4s are local ignored artifacts in this directory.

The final APK's cut-only export checks all 144 frames with maximum geometry error 2.20 pixels and maximum audio gain error 0.03820. Its [timestamps](export-cuts-720p24-metrics.json), [motion/audio measurements](export-cuts-720p24-motion-metrics.json), and [sanitized split-clip plan](export-cuts-plan.json) are retained. The global frame processor is used even for a single video sequence when a frame-rate limit is selected; uncapped single-video exports retain the existing path.

Frame-rate limits preserve source timestamps, so the result can be variable-rate. No extra frames, optical flow or constant-rate conversion is added. The global limiter handles cuts and gaps together; per-item SDK frame-rate settings exceeded the selected cap near a split during testing. Skipped packets return original buffer identities and fences, and do not enter encoder end-of-stream accounting.

## Repeat

Open the generated Motion QA project, select the stated export profile, then press Export video. Pull the resulting file from Movies/Piko and run:

```powershell
python docs/validation/check_export_profile.py docs/validation/export-720p24.mp4 1280 720 5 24 docs/validation/export-720p24-metrics.json
python docs/validation/check_motion.py docs/validation/export-720p24.mp4 docs/validation/motion-dissolve-plan.json docs/validation/export-720p24-motion-metrics.json docs/validation/export-720p24-metrics.json
python docs/validation/check_export_profile.py docs/validation/export-1080p-higher.mp4 1920 1080 5 30 docs/validation/export-1080p-higher-metrics.json
python docs/validation/check_motion.py docs/validation/export-1080p-higher.mp4 docs/validation/motion-dissolve-plan.json docs/validation/export-1080p-higher-motion-metrics.json
python docs/validation/check_export_profile.py docs/validation/export-cuts-720p24.mp4 1280 720 6 24 docs/validation/export-cuts-720p24-metrics.json
python docs/validation/check_motion.py docs/validation/export-cuts-720p24.mp4 docs/validation/export-cuts-plan.json docs/validation/export-cuts-720p24-motion-metrics.json docs/validation/export-cuts-720p24-metrics.json
```

The checkers require Python, NumPy and imageio-ffmpeg, already installed on this host. The optional final argument to check_motion supplies actual presentation timestamps for capped/VFR exports. Without it the existing 1080p/30 fps regression remains unchanged.

Remaining device validation includes physical-phone playback/audio listening, mixed source rates and orientations, HDR/camera formats, long timelines, low storage and interruptions during export. Only 720p/1080p H.264/AAC is exposed; codec capabilities still depend on the device.
