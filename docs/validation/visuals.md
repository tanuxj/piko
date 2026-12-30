# Clip transforms and timed titles

Verified on the existing Android 15 / API 35 x64 emulator with software graphics. No physical phone or iOS validation is claimed.

## Fixture and edits

Created a separate **Piko Visual QA** project. The generated source is a four-second, 30 fps, 640 × 360 H.264 video with red/green top quadrants and blue/yellow bottom quadrants. It contains no source audio. Existing projects were retained.

Applied these settings through the actual Flutter sheets:

| Control | Value |
| --- | --- |
| Rotation | 90° clockwise |
| Zoom | 50% |
| Horizontal position | +0.5 normalized canvas units |
| Vertical position | 0 |
| Crop left | 45% of source width |
| Other crop edges | 0 |
| Flip | Off |
| Title | PIKO, white, bold, dark background, size 54 |
| Title placement | X 0, Y +0.7 |
| Title source timing | 1000–3000 ms |

The source crop leaves 352 × 360 pixels. Clockwise rotation produces 360 × 352; fitting, scaling, and positioning predict a colored rectangle at `[1164, 270, 1716, 810)` in the 1920 × 1080 export, allowing integer raster rounding. Blue/red form a narrow top band above yellow/green.

Captured the real [transform sheet](visual-transform.png), [title sheet](visual-title.png), [native preview at 2 seconds](visual-preview.png), [native preview after title end](visual-after-title.png), and [export completion](visual-export.png). The [decoded export frame](visual-frame.png) is extracted from the MP4 at 2 seconds.

Undo removed the title while retaining the transform; redo restored its text, timing, and styling. Saved schema 4 JSON was inspected after both operations. Leaving/reopening and force-stopping/relaunching retained the settings; see the [reopened project](visual-reopened.png). Native preview restored after export and accepted a seek beyond the title's end.

## Independent output checks

The exported `Piko Visual QA-1797765607768.mp4` is 575,647 bytes. It contains 1920 × 1080 H.264 video at 30 fps and AAC stereo audio; Media3 supplies silence for this source without audio. Container duration is exactly 4.000 seconds.

[check_visuals.py](check_visuals.py) streams all decoded video frames and asserts geometry, quadrant orientation, and title visibility. [Measured results](visual-metrics.json):

- All 120 video frames decoded.
- Colored bounds exactly matched `[1164, 270, 1716, 810)`.
- Sampled RGB values were blue `(1, 0, 253)`, red `(250, 0, 0)`, yellow `(252, 254, 0)`, and green `(0, 126, 0)` at the expected positions.
- Title pixels appeared on frames 30–89 only: `[1.000, 3.000)` seconds.
- The title remained horizontal while the source video rotated.

These checks cover this controlled SDR fixture. They do not certify every format, orientation, project aspect ratio, font/glyph, source timing boundary, device, or professional performance requirement. Split/trim/reorder title timing is additionally covered by domain and native timing tests.

## Repeat

Generate the fixture with FFmpeg (the development host uses the binary supplied by `imageio-ffmpeg`):

```powershell
$ffmpeg = python -c "import imageio_ffmpeg; print(imageio_ffmpeg.get_ffmpeg_exe())"
& $ffmpeg -f lavfi -i 'color=c=red:s=640x360:r=30:d=4,drawbox=x=320:y=0:w=320:h=180:color=green:t=fill,drawbox=x=0:y=180:w=320:h=180:color=blue:t=fill,drawbox=x=320:y=180:w=320:h=180:color=yellow:t=fill' -c:v libx264 -pix_fmt yuv420p piko-quadrants.mp4
```

Copy it into Android Downloads, select it through Piko's video picker, and apply the table's settings. Seek before, during, and after the title. Undo/redo, reopen, export, and pull that MP4. With Python packages `numpy` and `imageio-ffmpeg` available, run:

```powershell
python docs\validation\check_visuals.py docs\validation\visual-export.mp4 docs\validation\visual-metrics.json
```

The generated MP4 is ignored by version control. The Flutter app has no FFmpeg or Python dependency.
