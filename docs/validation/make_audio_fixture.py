"""Generate the local PCM fixture used by check_audio.py (no dependencies)."""

import argparse
import math
from pathlib import Path
import struct
import wave

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("output", type=Path)
args = parser.parse_args()
args.output.parent.mkdir(parents=True, exist_ok=True)
with wave.open(str(args.output), "wb") as output:
    output.setnchannels(1)
    output.setsampwidth(2)
    output.setframerate(48000)
    output.writeframes(b"".join(
        struct.pack("<h", round(6000 * math.sin(2 * math.pi * frequency * i / 48000)))
        for i in range(12 * 48000)
        for frequency in [220 if i < 2 * 48000 else 440 if i < 8 * 48000 else 880]
    ))
print(args.output)
