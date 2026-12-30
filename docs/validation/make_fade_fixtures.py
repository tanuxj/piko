"""Generate stereo PCM test tones; no microphone or runtime app dependencies."""
import argparse
import math
from pathlib import Path
import struct
import wave

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("directory", type=Path)
args = parser.parse_args()
args.directory.mkdir(parents=True, exist_ok=True)
for name, seconds, frequency, amplitude in [
    ("piko-fade-music.wav", 6, 440, 6000),
    ("piko-fade-voice.wav", 4, 880, 4000),
]:
    path = args.directory / name
    with wave.open(str(path), "wb") as output:
        output.setnchannels(2)
        output.setsampwidth(2)
        output.setframerate(48000)
        output.writeframes(b"".join(
            struct.pack("<hh", value, value)
            for index in range(seconds * 48000)
            for value in [round(amplitude * math.sin(2 * math.pi * frequency * index / 48000))]
        ))
    print(path)
