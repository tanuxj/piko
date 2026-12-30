"""Decode the documented five-segment color chart exported by Piko.

Requires numpy and imageio-ffmpeg. Usage: check_color.py export.mp4 metrics.json
The source's static patches are identical throughout; each one-second segment
has different clip settings. Measurements compare decoded pixels, not UI labels.
"""

import json
import sys
from pathlib import Path

import imageio_ffmpeg
import numpy as np


def inspect(path, previews=None):
    reader = imageio_ffmpeg.read_frames(str(path), pix_fmt="rgb24")
    metadata = next(reader)
    assert tuple(metadata["size"]) == (1920, 1080), metadata
    assert abs(metadata["fps"] - 30) < .01, metadata
    selected = {}
    names = ["neutral", "exposure", "contrast", "saturation", "warmth"]
    samples = [(320, 270), (960, 270), (1600, 270),
               (320, 810), (960, 810), (1600, 810)]
    count = 0
    for index, data in enumerate(reader):
        count += 1
        if index not in [15, 45, 75, 105, 135]:
            continue
        segment = index // 30
        frame = np.frombuffer(data, dtype=np.uint8).reshape(1080, 1920, 3)
        positions = samples if segment != 2 else [
            (round(960 + (x - 960) * .5), round(540 + (y - 540) * .5)) for x, y in samples]
        selected[names[segment]] = {
            "patchesRgb": [np.median(frame[y-5:y+5, x-5:x+5], axis=(0, 1)).tolist()
                           for x, y in positions],
            "cornerMax": int(frame[10:50, 10:50].max()),
            "titleWhitePixels": int(np.count_nonzero(np.all(frame[800:1000, 700:1200] > 210, axis=2))),
        }
    assert count == 150, count
    values = {name: np.array(measure["patchesRgb"]) for name, measure in selected.items()}
    neutral = values["neutral"]
    exposure = values["exposure"]
    contrast = values["contrast"]
    saturation = values["saturation"]
    warmth = values["warmth"]
    assert np.all(exposure[:3].mean(axis=1) > neutral[:3].mean(axis=1) + 15), selected
    before_spread = float(neutral[2].mean() - neutral[0].mean())
    after_spread = float(contrast[2].mean() - contrast[0].mean())
    assert 0 < after_spread < before_spread * .7, selected
    assert contrast[0].mean() > neutral[0].mean() + 25, selected
    assert selected["contrast"]["cornerMax"] <= 5, selected
    assert np.max(np.ptp(saturation, axis=1)) <= 4, selected
    assert np.ptp(neutral[3:]).max() > 30, selected
    assert warmth[1, 0] > warmth[1, 1] + 5, selected
    assert warmth[1, 1] > warmth[1, 2] + 5, selected
    assert selected["warmth"]["titleWhitePixels"] > 300, selected
    preview_deltas = {}
    if previews is not None:
        from PIL import Image

        for segment, name in enumerate(names):
            screenshot = np.array(Image.open(previews / f"color-{name}-preview.png").convert("RGB"))
            positions = samples if segment != 2 else [
                (round(960 + (x - 960) * .5), round(540 + (y - 540) * .5)) for x, y in samples]
            # This emulator uses a 720-pixel viewport. The actual 16:9 video
            # occupies x=[0,720), y=[200,605), inside a taller player surface.
            rgb = []
            for x, y in positions:
                sx, sy = round(x * .375), round(200 + y * .375)
                rgb.append(np.median(screenshot[sy-3:sy+3, sx-3:sx+3], axis=(0, 1)))
            delta = float(np.abs(np.array(rgb) - values[name]).max())
            preview_deltas[name] = delta
            assert delta <= 5, (name, rgb, values[name], delta)
    return {
        "width": 1920, "height": 1080, "fps": metadata["fps"],
        "durationSeconds": metadata["duration"], "decodedFrames": count,
        "graySpreadBefore": before_spread, "graySpreadAfterContrast": after_spread,
        "previewExportMaxRgbDelta": preview_deltas,
        "samplesAtSegmentMidpoints": selected,
    }


if __name__ == "__main__":
    result = inspect(Path(sys.argv[1]), Path(sys.argv[3]) if len(sys.argv) > 3 else None)
    encoded = json.dumps(result, indent=2) + "\n"
    Path(sys.argv[2]).write_text(encoded, encoding="utf-8")
    print(encoded)
