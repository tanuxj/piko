"""Decode an export and verify its canvas, duration and encoded frame timestamps.

Usage: check_export_profile.py movie.mp4 width height seconds max_fps metrics.json
Uses passthrough decoding so an FFmpeg output clock cannot invent duplicate frames.
For Keep source, supply the known QA fixture's source rate (30).
"""
import json
from pathlib import Path
import re
import subprocess
import sys

import imageio_ffmpeg

movie = Path(sys.argv[1])
width, height = map(int, sys.argv[2:4])
duration, maximum_rate = map(float, sys.argv[4:6])
metrics = Path(sys.argv[6])
result = subprocess.run([
    imageio_ffmpeg.get_ffmpeg_exe(), "-hide_banner", "-i", str(movie),
    "-map", "0:v:0", "-map", "0:a:0", "-vf", "showinfo",
    "-fps_mode", "passthrough", "-f", "null", "-",
], capture_output=True, text=True, check=True)
frames = re.findall(r"n:\s*\d+\s+pts:.*?pts_time:([\d.]+).*?s:(\d+)x(\d+)", result.stderr)
assert frames, result.stderr[-4000:]
assert all((int(w), int(h)) == (width, height) for _, w, h in frames)
times = [float(t) for t, _, _ in frames]
assert all(b > a for a, b in zip(times, times[1:])), times
assert times[0] < .1 and abs(duration-times[-1]) < .15, (times[0], times[-1])
assert len(times) <= round(duration*maximum_rate)+1, (len(times), maximum_rate)
assert len(times) >= round(duration*min(maximum_rate, 30)) - 3, len(times)
# Source timestamps need not land on a constant-rate grid. Check complete
# one-second windows with one boundary-frame tolerance, rather than inferring
# cadence from the container's nominal or guessed frame-rate metadata.
window_counts = [sum(start <= t < start+1 for t in times)
                 for start in [i/10 for i in range(round((duration-1)*10)+1)]]
assert max(window_counts) <= maximum_rate+1, max(window_counts)
assert "Audio: aac" in result.stderr and "Video: h264" in result.stderr
output = dict(width=width, height=height, frameCount=len(times),
              firstFrameSeconds=times[0], lastFrameSeconds=times[-1],
              averageFramesPerSecond=len(times)/duration,
              maximumFramesInOneSecond=max(window_counts),
              sizeBytes=movie.stat().st_size,
              presentationTimesSeconds=times)
metrics.write_text(json.dumps(output, indent=2)+"\n", encoding="utf-8")
print(json.dumps({k: v for k, v in output.items() if k != "presentationTimesSeconds"}))
