"""Check paused seeks in the 720x1600 API35 QA editor, after dismissing export.

Requires adb, Pillow and numpy. The editor must be scrolled to its top and the
three-clip transition fixture open. Only generated QA media should be used.
Screenshots are captured unchanged; device rendering may take several seconds.
"""
import io
import json
from pathlib import Path
import subprocess
import sys
import time

import numpy as np
from PIL import Image

adb = [r"C:\tools\android-sdk\platform-tools\adb.exe", "-s", "emulator-5554"]
out = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).parent
out.mkdir(parents=True, exist_ok=True)
results = []
def display_rgb(encoded):
    # Android presents the SDR BT.709 surface in the screenshot's sRGB space.
    value = np.asarray(encoded, dtype=float)/255
    linear = np.where(value < .081, value/4.5, ((value+.099)/1.099)**(1/.45))
    return 255*np.where(linear <= .0031308, linear*12.92, 1.055*linear**(1/2.4)-.055)

for seconds, expected, name in [
    (3.5, [0, 0, 255], "blue"),
    (4.5, [0, 127, 127], "second"),
    (5.5, [0, 255, 0], "green"),
    (2.5, [127, 0, 127], "first"),
]:
    expected = display_rgb(expected)
    subprocess.run(adb + ["shell", "input", "tap", str(round(42+636*seconds/7)), "848"], check=True)
    started = time.monotonic()
    matches = 0
    while True:
        time.sleep(.5)
        capture = subprocess.run(adb + ["exec-out", "screencap", "-p"], check=True, capture_output=True).stdout
        image = np.asarray(Image.open(io.BytesIO(capture)).convert("RGB"))
        assert image.shape == (1600, 720, 3), image.shape
        median = np.median(image[410:450,340:380], axis=(0,1))
        error = float(np.abs(median-expected).max())
        elapsed = time.monotonic()-started
        matches = matches+1 if error < 12 else 0
        if matches >= 2:
            path = out / ("transitions-preview.png" if name == "first" else f"transitions-preview-{name}.png")
            path.write_bytes(capture)
            result = dict(targetSeconds=seconds, centerRgb=median.tolist(), expectedDisplayRgb=expected.tolist(), maximumRgbError=error,
                          seekSettledSeconds=round(elapsed, 3), screenshot=path.name)
            print(result, flush=True)
            results.append(result)
            break
        assert elapsed < 30, dict(seconds=seconds, rgb=median.tolist(), error=error, elapsed=elapsed)
(out / "transitions-preview-metrics.json").write_text(json.dumps(results, indent=2)+"\n", encoding="utf-8")
