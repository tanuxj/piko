# Cut and Cross Dissolve validation

Tested on 22 December 2026 using the existing Android 15 x64 `piko_api35`
emulator, software graphics, and a debug APK. User projects were retained.
Only generated tones were used; the emulator host microphone stayed disabled.

## Fixture and saved edits

`Piko Transitions QA` contains red, blue, and green 4-second SDR clips with
440, 880, and 1320 Hz original audio. Each selects source 500–3500 ms.
Their full-range titles alternate bottom/top/bottom, making simultaneous
title visibility measurable during both dissolves. Original gain is 60%.

Both joins were set to 1-second Cross Dissolve using the actual sheet. Starts
are 0, 2, and 4 seconds; duration is 7 seconds, compared with 9 for all Cuts.
The first dissolve fades upper input 0 out; the second fades it back in.

| Lane | Tone | Source range | Timeline start | Volume | Requested fades |
| --- | ---: | --- | ---: | ---: | --- |
| Music | 1760 Hz | 0.5–8 s | 0.5 s | 40% | 0.5 / 1.5 s |
| Voice | 2200 Hz | 0.25–2.25 s | 1.25 s | 50% | 0.5 / 0.5 s |

The QA project was seeded with generated media and metadata. Join changes,
Cut, undo, and redo were exercised through the actual editor. Saved JSON
confirmed transition counts 1 → 2 → 1 → 2 through Cut/undo/redo/undo, while
clips, assets, audio, voice, and original gain remained identical. Reinstalling
the APK retained both joins and the 7-second timeline.

The [actual transition panel](transitions-panel.png) explains overlap and music/
voice placement. [First join](transitions-preview.png),
[middle clip](transitions-preview-blue.png),
[second join](transitions-preview-second.png), and
[last clip](transitions-preview-green.png) are unchanged device screenshots.
The [preview measurements](transitions-preview-metrics.json) record center RGB
after paused seeks to 2.5, 3.5, 4.5, and 5.5 seconds. This software emulator
took approximately 5–14 seconds to settle under development
load. These checks do not certify interactive playback speed or frame accuracy.
The checker converts expected BT.709 encoded RGB to the screenshot's sRGB
display space and requires two consecutive matching captures. The maximum
display-space error was 8.12 levels out of 255, below the 12-level tolerance.

## Decoded export

The corrected [actual export](transitions-export.png) is a 1920×1080 H.264/AAC
MP4, 7.000 seconds, with all 210 video frames at 30 fps. All frames decoded.
Every frame's center color was checked against the predicted dissolve weights;
maximum channel error was 3.67 levels out of 255, below the 12-level tolerance.
Selected frames also verify both titles during each overlap, the blue title
alone at 3.5 seconds, and the green title alone at 5.5 seconds.

Decoded stereo audio lasts 6.964 seconds. Twelve 50 ms windows project onto all
five known tone frequencies to isolate original video, music, and voice gains.
The maximum absolute normalized gain error was 0.03976, below 0.06. This permits
AAC/resampling differences near ramp boundaries; sample accuracy and perceptual
sync are not claimed. Exact observations are in [transitions-metrics.json](transitions-metrics.json).

The first native pipeline attempt could stop video at the first clip while
audio continued. The encoder end gate now waits for composition end and all
accepted packets' output. The independent decoder check would reject that
90-frame output, and the app also checks video-track duration before publishing.
The exported MP4 is retained on the emulator; generated host MP4s are ignored
by source control.

On the final installed build, an early cancel returned to the editor and left
no private temporary MP4. A subsequent export completed, passed the app's
independent video-track duration check, and passed the complete host decoder
check again. The successful final file is
`Movies/Piko/Piko Transitions QA-1797956401583.mp4`. Incorrect development
exports were removed from the emulator gallery.

## Automated checks

Static analysis is clean; 49 Flutter tests and 26 Android JVM tests pass.
Coverage includes schemas 1–6 migration, invalid/stale joins, persistence,
short-clip fitting, 500 randomized native schedules without triple overlaps,
both alpha directions, gap/end boundaries, split preservation and rejection
inside dissolves, history, staged sheet controls, and selectable short clips.
Five encoder handoff tests cover early item boundaries, frames still in flight,
duplicate end signals, and output finishing before an input queue call returns.
The Android x64 APK and the bundled JNI helper build successfully; JNI also
compiles for the requested ARM ABIs. Physical phones have not been tested.

## Repeat

```powershell
python docs/validation/make_transition_fixtures.py C:/tools/downloads
python docs/validation/check_transitions.py docs/validation/transitions-export.mp4 docs/validation/transitions-metrics.json
python docs/validation/check_transition_preview.py
```

The export checker requires numpy and imageio-ffmpeg. The preview checker
additionally needs Pillow and adb, the generated QA project open and paused,
and the editor scrolled to its top at 720×1600. It captures original screenshots
and waits for the expected frame color rather than assuming a fixed seek delay.

## Implementation considerations

Media3 1.11.1's legacy multi-input video graph does not support seeking; see
[the maintainers' explanation](https://github.com/androidx/media/issues/3541).
Transition preview uses its newer frame processor and the matching NDK helper,
built from pinned upstream source with its license retained. All-Cut projects
keep their earlier path. Media3 uses its GL encoder writer on Android 10–12 and
its ImageWriter encoder on Android 13+. Only the latter has been exercised on
this emulator. Older Android versions, mixed media formats/orientations, HDR,
long timelines, cancellation under load, and physical-device playback need
further validation.
