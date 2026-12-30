# Shared timeline and voice verification

Windows host, Android 15 / API 35 `piko_api35` emulator, Flutter 3.50.3. Checks: clean analysis, 25 Flutter tests, five native JVM tests, and a successful x64 debug APK build.

Captures: [three lanes](multitrack.png), [take after background stop](record-ready.png), [completed export](multitrack-export.png).

## Recording and editing

A new **Piko Multitrack QA** project was created through the UI, preserving the existing projects. The real bee and butterfly sample videos were imported with a planned combined duration of 11578 ms. The generated music WAV from the previous milestone was added at time zero and 70% gain.

The emulator console's `avd hostmicoff` disabled laptop microphone input for this test. Android's permission dialog appeared after Start recording. Pressing Home stopped capture; returning to Piko showed a ready take. Use this take created an app-owned AAC/M4A asset. Its file size was 22346 bytes, Android metadata duration 1195 ms, and independently decoded duration 1.19467 s. Its low-level virtual-input signal is not a physical microphone-quality test.

Dragging moved voice placement from 0 to 900 ms while music stayed at zero. Undo/redo restored the original and changed values. Long-pressing and dragging video reversed bee/butterfly order; undo and redo were checked against saved JSON. The three lanes survived leaving and reopening the project. Schema 3, migration, source bounds, independent gain, and history are also covered by tests.

## Real exports

The first 1920 x 1080 MP4 included music and the recorded take. FFmpeg decoded all its audio/video streams successfully. The local generated artifact is [multitrack-export.mp4](multitrack-export.mp4).

A second voice fixture used 3000-amplitude, 48 kHz mono PCM at 880 Hz for three seconds. Importing it replaced voice through the ordinary history system while preserving music. During 2.3–2.8 s the music fixture produces 440 Hz, so the two sources can be measured independently. The exported MP4 also decoded completely without errors.

| Measurement, one decoded stereo channel | Result |
| --- | ---: |
| Music 440 Hz peak amplitude during overlap | 0.127923 |
| Expected music amplitude at 70% | 0.128174 |
| Voice 880 Hz peak amplitude during overlap | 0.090903 |
| Expected voice amplitude at 100% | 0.091553 |
| Voice 880 Hz after its end, at 4–4.5 s | 0.0000533 |
| Container duration | 11.577 s |
| Planned video duration | 11.578 s |
| Decoded audio duration | 11.52933 s |

Full values: [multitrack-metrics.json](multitrack-metrics.json). Generated mixed artifact: [multitrack-mix.mp4](multitrack-mix.mp4). MP4 artifacts are ignored by version control. The test fixture replacement was undone afterward, returning the QA project to its recorded take at 900 ms.

These measurements demonstrate this narrow editing and mixing path. Physical-device listening, microphone latency, perceptual sync, long timelines, interruptions, and performance still need validation. The emulator host mic remains disabled; the README includes the command to enable it when the user wants to record their own voice.
