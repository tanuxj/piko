"""Create solid-color SDR clips with distinct tones, plus music/voice WAVs.

Development only; requires imageio-ffmpeg. No microphone is used.
"""
import argparse
import math
from pathlib import Path
import struct
import subprocess
import wave

import imageio_ffmpeg

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("directory", type=Path)
args = parser.parse_args()
args.directory.mkdir(parents=True, exist_ok=True)

def tone(name, seconds, frequency, amplitude):
    path = args.directory / name
    with wave.open(str(path), "wb") as output:
        output.setnchannels(2); output.setsampwidth(2); output.setframerate(48000)
        output.writeframes(b"".join(
            struct.pack("<hh", value, value) for index in range(seconds*48000)
            for value in [round(amplitude*math.sin(2*math.pi*frequency*index/48000))]))
    return path

for name, color, frequency in [("red","red",440),("blue","blue",880),("green","lime",1320)]:
    audio = tone(f"piko-transition-{name}.wav", 4, frequency, 4000)
    target = args.directory / f"piko-transition-{name}.mp4"
    subprocess.run([imageio_ffmpeg.get_ffmpeg_exe(), "-hide_banner", "-loglevel", "error",
        "-f", "lavfi", "-i", f"color=c={color}:s=640x360:r=30:d=4", "-i", str(audio),
        "-t", "4", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac",
        "-b:a", "128k", "-movflags", "+faststart", "-y", str(target)], check=True)
    print(target)
print(tone("piko-transition-music.wav", 8, 1760, 1000))
print(tone("piko-transition-voice.wav", 3, 2200, 1000))
