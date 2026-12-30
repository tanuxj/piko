# Independent audio verification

The test uses the same Android 15 x64 emulator and three-clip video project as the first media proof. Original sources remain unchanged. Screenshots: [audio track](audio-track.png), [mix controls](audio-mix.png), [encoding](audio-export.png), [restored preview](audio-preview.png), [cancelled export](audio-cancelled.png), and [Gallery playback](audio-playback.png).

## Fixture and UI path

The local fixture is mono, 16-bit PCM WAV at 48 kHz, with sample amplitude 6000. It contains 220 Hz at 0–2 s, 440 Hz at 2–8 s, and 880 Hz at 8–12 s. It is generated without external dependencies:

```powershell
python .\docs\validation\make_audio_fixture.py C:\tools\downloads\piko-fixtures\piko-audio-test.wav
```

The file was copied to the emulator's Downloads directory, then selected through Android's file picker using the editor's Audio tool. The app probed its real duration and copied it into project-owned storage.

The sound mix was applied through the UI:

| Setting | Saved value |
| --- | ---: |
| Source in | 2413 ms |
| Source out | 6217 ms |
| Start in video | 2482 ms |
| Added-audio gain | 0.5 |
| Original-video gain | 0 |
| Planned audio end | 6286 ms |
| Video duration | 10174 ms |

Undo returned the audio to its full range at time zero, gain 0.7, and original sound at 1. Redo restored the table above. The saved JSON was inspected after each operation. Leaving and reopening the project retained these settings. Preview played the new composition and displayed actual video frames; software rendering dropped frames on this host.

## Export check

The first measurement exposed a decoder-buffer tail crossing audio source-out. Added audio now uses a PCM frame window before gain/resampling, and the same processor is used by preview and export. A native JVM test covers oversized input packets and reset behavior when seeking.

`check_audio.py` decodes the actual exported AAC track through an FFmpeg executable already present on the development host. It inspects a stereo channel directly; a stereo-to-mono downmix would raise the level of this in-phase tone. It checks silence before/after the chosen range, the expected gain, a dominant 440 Hz tone, onset/end within 100 ms, and total decoded duration within 100 ms of the video timeline.

```powershell
$pikoFfmpeg = python -c 'import imageio_ffmpeg; print(imageio_ffmpeg.get_ffmpeg_exe())'
python .\docs\validation\check_audio.py --ffmpeg $pikoFfmpeg --project C:\tools\downloads\piko-audio-project.json --video .\docs\validation\audio-export.mp4
```

The JSON argument is a read-only copy of the actual saved emulator project. The MP4 is an ignored generated artifact. FFmpeg and Python verification tools are not app runtime dependencies.

All 21 Flutter tests and five Android JVM tests pass. The debug APK builds successfully. The corrected export was published in `Movies/Piko`; its local ignored copy is [audio-export.mp4](audio-export.mp4). The complete analysis is saved in [audio-metrics.json](audio-metrics.json).

| Check | Result |
| --- | --- |
| File size | 11,565,973 bytes |
| Video dimensions | 1920 x 1080 |
| Android container duration | 10.198 s |
| Decoded audio duration | 10.1340625 s |
| Expected audio range | 2.482–6.286 s |
| Measured tone range (10 ms analysis windows) | 2.49–6.30 s |
| Tone RMS, per channel | 0.064426 |
| Expected tone RMS at 50% gain | 0.064738 |
| RMS before/after audio | 0 / 0 |
| Dominant fixture frequency | 440 Hz; excluded 220/880 Hz sections absent |

The original video timeline was 10.174 s. Container and decoded-audio duration differences were +24 ms and -40 ms respectively. The fixture passes the 100 ms verification bounds; these values are not a frame-accuracy or perceptual-sync certification.

After export, preview was restored, a seek to approximately 4 s was accepted, and playback advanced past the audio end to 8.73 s without a native playback error. Another export was started and cancelled: the private partial MP4 was removed, existing gallery exports remained unchanged, and preview restored at its prior position.

## Remaining checks

Physical-device listening, preview/export perceptual sync, different source codecs/sample rates, lifecycle interruptions, and long recordings remain unvalidated. iOS native media support is not implemented. This is one imported audio clip, with no recording, fades, ducking, or looping yet.
