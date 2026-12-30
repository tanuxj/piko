# Music and voice fades

Verified on the existing Android 15 / API 35 x64 emulator with software graphics. No physical phone, microphone, or iOS validation is claimed.

## Controlled fixture

A separate seeded **Piko Fades QA** project uses the static five-second video from the color fixture and two generated stereo 48 kHz PCM16 WAV files. Original-video volume is zero. Both WAV channels contain the same sine wave; no microphone input is used.

| Setting | Music | Voice |
| --- | --- | --- |
| Frequency | 440 Hz | 880 Hz |
| PCM peak amplitude | 6000 | 4000 |
| Source asset duration | 6 s | 4 s |
| Selected source range | 1–6 s | 0.5–3.5 s |
| Placement | 0.5 s | 1.5 s |
| Volume | 60% | 50% |
| Requested fade in / out | 1.5 s / 2 s | 2 s / 2 s |
| Audible range | 0.5–5 s | 1.5–4.5 s |
| Effective fade in / out | 1.5 s / 2 s | 1.5 s / 1.5 s |

Video cutoff shortens the music's audible source range without modifying its stored out point. The voice's requested fades total four seconds, so both shorten proportionally to fit its three-second audible range. This checks independent placement, nonzero source trim, chosen volume, video cutoff, and fade fitting in one mixed export.

## Actual app checks

- Opened the real [music fade controls](fades-music.png) and [voice fade controls](fades-voice.png). Voice clearly reports the effective 1.5-second ramps while retaining both requested 2-second values.
- Changed music through both sliders to 1.0-second fade-in and 2.4-second fade-out. Apply saved those values, retained 60% volume, and left voice unchanged. Undo restored the original music requests.
- Applied **Reset fades** on voice; saved requests became zero. Undo restored 2000/2000 ms while retaining music settings and both source trims.
- Played preview and sought to 2.5 seconds without a native playback error; see [preview and lane labels](fades-preview.png). The two lanes indicate that fades are present.
- Export completed successfully; see [completion dialog](fades-export.png).
- Force-stopped/relaunched Piko and reopened the project with both sets of requested times preserved; see [reopened voice controls](fades-reopened.png).

Widget tests additionally cover staged changes, Cancel, Reset, trim while editing, and explicit Apply. Domain/native tests cover migration, input rejection, independent history, proportional fitting, zero/one-sided ramps, and integer rounding.

## Independent export measurements

The file `Movies/Piko/Piko Fades QA-1797784011010.mp4` is 796,607 bytes, 1920 × 1080, with 5.000-second container duration. Both audio and video streams decode without errors.

[check_fades.py](check_fades.py) decodes a stereo channel at 48 kHz and separates the known frequencies using sine/cosine least-squares fits in eleven 50 ms windows. It compares measured amplitudes with the predicted linear envelopes, including each track's base volume. [Measured results](fades-metrics.json):

- Maximum absolute music gain error: **0.00905** (0.91 percentage points).
- Maximum absolute voice gain error: **0.01301** (1.30 percentage points).
- Both tones are absent before placement. Voice is absent again after its 4.5-second end while music continues fading.
- Music holds its expected gain between fade-in and fade-out. The voice's two shortened ramps meet without a plateau or overlapping fade shapes.

Decoded audio lasts 4.95602 seconds, approximately 44 ms shorter than the video container. The checker allows up to 100 ms for codec/resampling boundaries and 0.04 absolute gain error. This verifies the controlled export's envelope shape and mix, not sample accuracy, perceptual synchronization, or captured preview audio. Preview/export share the composition and processors; physical-device listening and seek behavior still require validation.

## Repeat

Generate the WAV files without third-party Python packages:

```powershell
python docs\validation\make_fade_fixtures.py C:\tools\downloads
```

Use the five-second chart described in [color verification](color.md). Import it and both WAV files into a separate project, then apply the table's ranges, placements, volumes, and fades. Preview, seek, undo/redo, reopen, and export. Pull the MP4 and, with development-only packages `numpy` and `imageio-ffmpeg`, run:

```powershell
python docs\validation\check_fades.py docs\validation\fades-export.mp4 docs\validation\fades-metrics.json
```

The generated MP4 is ignored by version control. Piko has no FFmpeg or Python runtime dependency. This slice provides linear fades on one music clip and one voice clip; original-video fades, curve choices, ducking, crossfades between audio clips, and gain keyframes remain future work.
