"""Measure independent 440/880 Hz fade envelopes in the documented QA export.

Development only: requires numpy and imageio-ffmpeg. Usage:
  check_fades.py export.mp4 metrics.json
"""
import json
from pathlib import Path
import subprocess
import sys

import imageio_ffmpeg
import numpy as np

rate = 48000
raw = subprocess.run([
    imageio_ffmpeg.get_ffmpeg_exe(), "-v", "error", "-i", sys.argv[1],
    "-vn", "-ac", "2", "-ar", str(rate), "-f", "f32le", "pipe:1",
], check=True, capture_output=True).stdout
samples = np.frombuffer(raw, dtype="<f4").reshape(-1, 2)[:, 0]
assert abs(len(samples) / rate - 5) < .1

def factor(time, start, end, fade_in, fade_out):
    if time < start or time >= end:
        return 0.0
    return min(1.0, (time-start)/fade_in if fade_in else 1.0,
               (end-time)/fade_out if fade_out else 1.0)

rows = []
errors = {"music": [], "voice": []}
for center in [.25, .75, 1.25, 1.75, 2.15, 2.65, 3.15, 3.65, 4.15, 4.65, 4.9]:
    first = round((center-.025)*rate)
    signal = samples[first:first+2400]
    times = np.arange(len(signal)) / rate
    basis = np.column_stack([np.cos(2*np.pi*440*times), np.sin(2*np.pi*440*times),
                             np.cos(2*np.pi*880*times), np.sin(2*np.pi*880*times), np.ones(len(times))])
    coefficients = np.linalg.lstsq(basis, signal, rcond=None)[0]
    music = float(np.hypot(*coefficients[:2]) / (6000/32768*.6))
    voice = float(np.hypot(*coefficients[2:4]) / (4000/32768*.5))
    expected_music = factor(center, .5, 5, 1.5, 2)
    # Requested 2s+2s voice ramps fit proportionally into its 3s audible range.
    expected_voice = factor(center, 1.5, 4.5, 1.5, 1.5)
    errors["music"].append(abs(music-expected_music))
    errors["voice"].append(abs(voice-expected_voice))
    rows.append(dict(seconds=center, musicGain=music, expectedMusic=expected_music,
                     voiceGain=voice, expectedVoice=expected_voice))
assert max(errors["music"]) < .04, rows
assert max(errors["voice"]) < .04, rows
result = dict(decodedAudioSeconds=len(samples)/rate, sampleRate=rate,
              maximumMusicGainError=max(errors["music"]), maximumVoiceGainError=max(errors["voice"]),
              measurements=rows)
encoded = json.dumps(result, indent=2)+"\n"
Path(sys.argv[2]).write_text(encoded, encoding="utf-8")
print(encoded)
