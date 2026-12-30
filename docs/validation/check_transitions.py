"""Measure the three-clip, two-dissolve QA export (numpy + imageio-ffmpeg).

Usage: check_transitions.py export.mp4 metrics.json
"""
import json
from pathlib import Path
import subprocess
import sys

import imageio_ffmpeg
import numpy as np

video = Path(sys.argv[1])
frames = imageio_ffmpeg.read_frames(str(video), pix_fmt="rgb24")
metadata = next(frames)
assert tuple(metadata["size"]) == (1920,1080), metadata
fps = metadata["fps"]
assert abs(fps-30) < .1, metadata

def ramp(t, start, end, fade_in=0, fade_out=0):
    if t < start or t >= end:
        return 0.0
    return min(1.0, (t-start)/fade_in if fade_in else 1.0,
               (end-t)/fade_out if fade_out else 1.0)

def weights(t):
    return [ramp(t,0,3,0,1), ramp(t,2,5,1,1), ramp(t,4,7,1,0)]

colors = np.array([[253,0,0],[0,0,254],[0,254,0]], dtype=float)
selected = {}
count = 0
all_frame_errors = []
for index, data in enumerate(frames):
    count += 1
    image = np.frombuffer(data, dtype=np.uint8).reshape(1080,1920,3)
    time = index/fps
    median = np.median(image[510:570,930:990], axis=(0,1))
    expected = np.array(weights(time)) @ colors
    error = float(np.abs(median-expected).max())
    all_frame_errors.append(error)
    assert error < 12, dict(frame=index, seconds=time, rgb=median.tolist(), expected=expected.tolist())
    if index not in [15,67,75,82,105,127,135,142,165,195]:
        continue
    top = int(np.count_nonzero(np.all(image[40:300,500:1420] > 40, axis=2)))
    bottom = int(np.count_nonzero(np.all(image[780:1030,500:1420] > 40, axis=2)))
    selected[str(index)] = dict(seconds=time, centerRgb=median.tolist(), expectedRgb=expected.tolist(),
        maximumRgbError=error, topTitlePixels=top, bottomTitlePixels=bottom)
    assert error < 12, selected[str(index)]
    if index in [75,135]: assert top > 100 and bottom > 100, selected[str(index)]
    if index == 105: assert top > 100 and bottom == 0, selected[str(index)]
    if index == 165: assert bottom > 100 and top == 0, selected[str(index)]
assert abs(count-210) <= 2, count

raw = subprocess.run([imageio_ffmpeg.get_ffmpeg_exe(),"-v","error","-i",str(video),
    "-vn","-ac","2","-ar","48000","-f","f32le","pipe:1"], check=True, capture_output=True).stdout
samples = np.frombuffer(raw,dtype="<f4").reshape(-1,2)[:,0]
assert abs(len(samples)/48000-7) < .12
audio = []
maximum_gain_error = 0.0
for center in [.25,.75,1.5,2.25,2.5,2.75,3.5,4.25,4.5,4.75,5.5,6.5]:
    first = round((center-.025)*48000)
    signal = samples[first:first+2400]
    times = np.arange(len(signal))/48000
    frequencies = [440,880,1320,1760,2200]
    basis = np.column_stack([function(2*np.pi*f*times) for f in frequencies for function in [np.cos,np.sin]]+[np.ones(len(times))])
    coefficients = np.linalg.lstsq(basis,signal,rcond=None)[0]
    amplitudes = [float(np.hypot(*coefficients[2*i:2*i+2])) for i in range(5)]
    normalizers = [4000/32768*.6]*3+[1000/32768*.4,1000/32768*.5]
    gains = np.array(amplitudes)/normalizers
    expected = np.array(weights(center)+[ramp(center,.5,7,.5,1.5),ramp(center,1.25,3.25,.5,.5)])
    error = float(np.abs(gains-expected).max())
    maximum_gain_error = max(maximum_gain_error,error)
    audio.append(dict(seconds=center, measuredGains=gains.tolist(), expectedGains=expected.tolist(), maximumGainError=error))
    assert error < .06, audio[-1]

result = dict(width=1920,height=1080,fps=fps,decodedFrames=count,containerSeconds=metadata["duration"],
    maximumRgbErrorAllFrames=max(all_frame_errors),
    decodedAudioSeconds=len(samples)/48000,maximumAudioGainError=maximum_gain_error,
    frameMeasurements=selected,audioMeasurements=audio)
encoded = json.dumps(result,indent=2)+"\n"
Path(sys.argv[2]).write_text(encoded,encoding="utf-8")
print(encoded)
