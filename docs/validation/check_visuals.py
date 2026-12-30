"""Inspect the documented four-second quadrant fixture after Piko export.

Requires numpy and imageio-ffmpeg. Streams frames to keep memory bounded.
Usage: python docs/validation/check_visuals.py export.mp4 metrics.json
"""

import json
import sys
from pathlib import Path

import imageio_ffmpeg
import numpy as np


def inspect(video):
    frames = imageio_ffmpeg.read_frames(str(video), pix_fmt="rgb24")
    metadata = next(frames)
    width, height = metadata["size"]
    assert (width, height) == (1920, 1080), metadata
    visible = []
    counts = []
    bounds = None
    for index, data in enumerate(frames):
        frame = np.frombuffer(data, dtype=np.uint8).reshape(height, width, 3)
        # The white title sits below the transformed colored video.
        title_pixels = np.all(frame[800:1000, 700:1200] > 180, axis=2)
        count = int(np.count_nonzero(title_pixels))
        counts.append(count)
        if count > 50:
            visible.append(index)
        if index == 0:
            mask = frame.max(axis=2) > 60
            ys, xs = np.nonzero(mask)
            bounds = [int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1]
            assert all(abs(a - b) <= 3 for a, b in zip(bounds, [1164, 270, 1716, 810])), bounds
            # Clockwise rotation puts blue/red above yellow/green. The source
            # left crop leaves only a narrow top band of the first two colors.
            samples = {name: frame[y, x].tolist() for name, (x, y) in {
                "blue": (1300, 290), "red": (1600, 290),
                "yellow": (1300, 500), "green": (1600, 500),
            }.items()}
            assert samples["blue"][2] > 180 and max(samples["blue"][:2]) < 40, samples
            assert samples["red"][0] > 180 and max(samples["red"][1:]) < 40, samples
            assert min(samples["yellow"][:2]) > 180 and samples["yellow"][2] < 40, samples
            assert samples["green"][1] > 80 and max(samples["green"][::2]) < 40, samples
    fps = metadata["fps"]
    assert len(counts) == 120, len(counts)
    assert visible == list(range(30, 90)), visible
    return {
        "width": width, "height": height, "fps": fps,
        "decodedFrames": len(counts), "durationSeconds": metadata["duration"],
        "coloredBoundsExclusive": bounds, "colorSamplesRgb": samples,
        "firstTitleFrame": visible[0], "lastTitleFrame": visible[-1],
        "titleStartSeconds": visible[0] / fps,
        "titleEndExclusiveSeconds": (visible[-1] + 1) / fps,
        "whitePixelCountsAtFrames": {str(i): counts[i] for i in [0, 15, 30, 60, 89, 90, 105, 119]},
    }


if __name__ == "__main__":
    result = inspect(Path(sys.argv[1]))
    encoded = json.dumps(result, indent=2) + "\n"
    Path(sys.argv[2]).write_text(encoded, encoding="utf-8")
    print(encoded)
