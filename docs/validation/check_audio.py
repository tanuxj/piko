"""Check the generated 6000-amplitude PCM tone after Piko AAC export.

Verification utility only; FFmpeg is not an app/runtime dependency.
Pass an FFmpeg executable, a pulled project.json, and the exported MP4.
The project must mute original sound and trim the fixture inside its 440 Hz section.
"""

import argparse
from array import array
import json
import math
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--ffmpeg", required=True)
parser.add_argument("--project", type=Path, required=True)
parser.add_argument("--video", type=Path, required=True)
args = parser.parse_args()
project = json.loads(args.project.read_text(encoding="utf-8-sig"))
clip = project["audio"]
assert project["originalAudioVolume"] == 0
assert 2000 <= clip["sourceInMs"] < clip["sourceOutMs"] <= 8000
assert 0 < clip["volume"] <= 1
duration = sum(c["sourceOutMs"] - c["sourceInMs"] for c in project["clips"]) / 1000
start = clip["startMs"] / 1000
end = min(duration, start + (clip["sourceOutMs"] - clip["sourceInMs"]) / 1000)
assert start >= .5 and end - start >= 1 and duration - end >= .5

raw = subprocess.run([
    args.ffmpeg, "-v", "error", "-i", str(args.video), "-vn", "-ac", "2",
    "-ar", "48000", "-f", "f32le", "pipe:1",
], check=True, capture_output=True).stdout
# Inspect a channel directly: FFmpeg's stereo-to-mono matrix can boost an
# in-phase signal, which would give a misleading gain measurement.
stereo = array("f", raw)
samples = stereo[0::2]

def window(a, b):
    return samples[round(a * 48000):round(b * 48000)]

def rms(values):
    assert values
    return math.sqrt(sum(v * v for v in values) / len(values))

tone = window(start + .25, min(end - .25, start + 1.25))
before = rms(window(.1, start - .15))
after = rms(window(end + .15, min(duration - .05, end + 1)))
measured = rms(tone)
expected = 6000 / 32768 / math.sqrt(2) * clip["volume"]

def strength(frequency):
    real = sum(v * math.cos(2 * math.pi * frequency * i / 48000)
               for i, v in enumerate(tone))
    imag = sum(v * math.sin(2 * math.pi * frequency * i / 48000)
               for i, v in enumerate(tone))
    return math.hypot(real, imag) / len(tone)

frequencies = {f: strength(f) for f in (220, 440, 880)}
active = [i / 48000 for i in range(0, len(samples) - 480, 480)
          if rms(samples[i:i + 480]) > measured * .25]
assert active
onset, ending = active[0], active[-1] + .01
assert before < .001 and after < .001, (before, after)
assert .75 < measured / expected < 1.25, (measured, expected)
assert frequencies[440] > 20 * max(frequencies[220], frequencies[880])
assert abs(len(samples) / 48000 - duration) < .1
assert abs(onset - start) < .1 and abs(ending - end) < .1
print(json.dumps({
    "plannedSeconds": duration, "decodedSeconds": len(samples) / 48000,
    "audioStartSeconds": start, "audioEndSeconds": end,
    "volume": clip["volume"], "rmsBefore": before, "rmsAfter": after,
    "toneRms": measured, "expectedToneRms": expected,
    "measuredOnsetSeconds": onset, "measuredEndSeconds": ending,
    "frequencyStrength": frequencies,
}, indent=2))
