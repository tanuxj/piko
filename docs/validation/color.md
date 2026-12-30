# Basic clip color verification

Verified on the existing Android 15 / API 35 x64 emulator with software graphics. No physical phone or iOS validation is claimed.

## Fixture

Generated a static five-second, 640 × 360, 30 fps H.264 chart. Its top row contains gray patches at RGB 64, 128, and 192; its bottom row contains muted red, green, and blue. The source has no audio. A separate seeded **Piko Color QA** project contains five sequential one-second source ranges from that same asset:

| Timeline | Color setting | Other edits |
| --- | --- | --- |
| 0–1 s | Neutral | Baseline |
| 1–2 s | Exposure +1 | Other controls neutral |
| 2–3 s | Contrast −100 | Zoom 50% to check surrounding black canvas |
| 3–4 s | Saturation −100 | Other controls neutral |
| 4–5 s | Warmth +100 | White PIKO title |

The project uses app-owned fixture media and valid schema 5 metadata; it was seeded for repeatable native rendering checks. Existing user projects were retained. This avoids treating hand-positioned slider values as the reference for the native output.

## Actual UI checks

- Opened the selected exposure clip's [Color panel](color-panel.png).
- Applied Reset and inspected saved JSON: exposure became zero. Undo restored +1.
- On the baseline clip, [moved all four sliders](color-controls.png) to exposure +0.5, contrast +25, saturation −50, and warmth +25. Apply saved exactly those four values in one revision; undo restored neutral.
- Sought into every segment: [neutral](color-neutral-preview.png), [exposure](color-exposure-preview.png), [contrast](color-contrast-preview.png), [grayscale](color-saturation-preview.png), and [warmth with title](color-warmth-preview.png).
- Force-stopped and relaunched Piko, reopened the QA project, and inspected all five saved color records. The transform and title remained intact; see [reopened preview](color-reopened.png).
- Exported from the app and reached the real [completion dialog](color-export.png). The output is `Movies/Piko/Piko Color QA-1797782522876.mp4`, 730,742 bytes, 1920 × 1080, 30 fps, 5.000 seconds. Both video and audio streams decoded without errors.

## Independent pixel checks

[check_color.py](check_color.py) streams the export through FFmpeg and compares six patch medians at the midpoint of every segment. All 150 video frames decoded. The [measured results](color-metrics.json) show:

- Exposure +1 changed the dark gray patch from `(64,64,64)` to `(128,128,128)`; highlights reached 255. This is gain in the verified SDR working RGB space, not calibrated scene exposure.
- Reduced contrast changed the dark/light gray spread from 128 to 44 levels. The surrounding canvas stayed exactly black despite lifted source shadows.
- Saturation −100 produced equal R/G/B values on all six patches, including the previously colored bottom row.
- Warmth +100 changed middle gray to `(152,126,101)` while retaining a white title (2075 pixels above 210 in every channel).
- Exported patch values and captured native preview patch values differed by at most 4 levels per RGB channel across all five segments, within expected decoding and viewport sampling differences.

The UI uses a plain exposure adjustment number; it does not present a calibrated camera measurement. These checks cover this controlled SDR fixture, not arbitrary color spaces, HDR, every project aspect ratio, device performance, or perceptual grading quality.

## Repeat

Generate a matching chart with FFmpeg:

```powershell
$ffmpeg = python -c "import imageio_ffmpeg; print(imageio_ffmpeg.get_ffmpeg_exe())"
& $ffmpeg -f lavfi -i 'color=c=0x404040:s=640x360:r=30:d=5,drawbox=x=213:y=0:w=214:h=180:color=0x808080:t=fill,drawbox=x=427:y=0:w=213:h=180:color=0xC0C0C0:t=fill,drawbox=x=0:y=180:w=213:h=180:color=0xA05050:t=fill,drawbox=x=213:y=180:w=214:h=180:color=0x50A050:t=fill,drawbox=x=427:y=180:w=213:h=180:color=0x5050A0:t=fill' -c:v libx264 -pix_fmt yuv420p piko-color-chart.mp4
```

Create the five one-second segments and apply the table's settings, then preview and export. Pull the MP4 and, with development-only Python packages `numpy` and `imageio-ffmpeg`, run:

```powershell
python docs\validation\check_color.py docs\validation\color-export.mp4 docs\validation\color-metrics.json
```

An optional third argument supplies the directory containing the five `color-*-preview.png` screenshots for comparison. That check uses Pillow and the documented 720-pixel emulator viewport. The Flutter app has no Python or FFmpeg dependency. Generated MP4s are ignored by version control.
