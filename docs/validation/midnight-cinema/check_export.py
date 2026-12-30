"""Decode the actual 720p/24-limit UI-review export (movie, saved plan, metrics).

This review project uses ordinary clips with at most one unshortened dissolve.
The check covers decode, timestamps, dimensions, duration and audio presence.
"""
from array import array
import json
import math
import re
import subprocess
import sys
from pathlib import Path
import imageio_ffmpeg

movie, plan, output = map(Path, sys.argv[1:4])
project = json.loads(plan.read_text(encoding='utf-8-sig'))
duration = sum((c['sourceOutMs'] - c['sourceInMs']) / 1000 / c.get('speed', 1)
               for c in project['clips'])
duration -= sum(t['durationMs'] / 1000 for t in project.get('transitions', []))
ff = imageio_ffmpeg.get_ffmpeg_exe()
inspection = subprocess.run([ff, '-hide_banner', '-i', str(movie), '-map', '0:v:0',
    '-vf', 'showinfo', '-fps_mode', 'passthrough', '-f', 'null', '-'],
    capture_output=True, text=True, check=True).stderr
frames = re.findall(r'n:\s*\d+\s+pts:.*?pts_time:([\d.]+).*?s:(\d+)x(\d+)', inspection)
assert frames
times = [float(f[0]) for f in frames]
width, height = map(int, frames[0][1:])
assert (width, height) == (1280, 720)
assert all(a < b for a, b in zip(times, times[1:]))
assert times[0] < .08 and abs(times[-1] - duration) < .15
assert duration * 20 <= len(frames) <= duration * 24 + 2
rate = max(sum(t0 <= t < t0 + 1 for t in times) for t0 in times)
assert rate <= 25
audio = subprocess.check_output([ff, '-v', 'error', '-i', str(movie), '-vn',
    '-ac', '2', '-ar', '48000', '-f', 'f32le', 'pipe:1'])
audio_seconds = len(audio) / (4 * 2 * 48000)
assert abs(audio_seconds - duration) < .15
samples = array('f')
samples.frombytes(audio)
assert all(math.isfinite(v) for v in samples)
peak = max(map(abs, samples))
rms = math.sqrt(sum(v * v for v in samples) / len(samples))
assert 0 < rms <= 1 and 0 < peak <= 1.01
result = dict(dimensions=[width, height], plannedDurationSeconds=duration,
    lastVideoTimestamp=times[-1], decodedVideoFrames=len(frames),
    maximumFramesInSecond=rate, decodedAudioSeconds=audio_seconds,
    audioPeak=peak, audioRms=rms,
    videoAndAudioDecode='passed')
output.write_text(json.dumps(result, indent=2) + '\n', encoding='utf-8')
print(json.dumps(result, indent=2))
