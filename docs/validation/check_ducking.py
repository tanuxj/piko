"""Independently measure known-tone ducking QA exports against the saved settings.

Usage: check_ducking.py export.mp4 saved-plan.json metrics.json
"""
import json
from pathlib import Path
import subprocess
import sys

import imageio_ffmpeg
import numpy as np

movie, plan, metrics = map(Path, sys.argv[1:4])
raw = plan.read_bytes()
p = json.loads(raw.decode('utf-16' if raw.startswith((b'\xff\xfe', b'\xfe\xff')) else 'utf-8-sig'))
assert 10 <= p['schemaVersion'] <= 14
assert p.get('overlay') is None, 'Use check_overlay.py for picture-in-picture fixtures.'
assert sum(c['sourceOutMs'] - c['sourceInMs'] for c in p['clips']) == 8000
assert not p['transitions']
assert len(p['audioClips']) == 3 and len(p['voiceClips']) == 7
assert [(v['startMs'], v['sourceOutMs'] - v['sourceInMs']) for v in p['voiceClips'][:4]] == [(1500, 1000), (2250, 1000), (3750, 500), (6000, 1000)]
assert p['voiceClips'][4]['volume'] == 0
assert p['voiceClips'][5]['startMs'] == 9000
assert p['voiceClips'][6]['envelope']['sourceInMs'] == 2000
assert p['originalAudioVolume'] == .2

# Predicted speech groups from this known fixture, independent of the native planner.
# Overlap + the 500 ms short pause form the first group. Muted, out-of-video,
# and source time outside a split envelope must not trigger a reduction.
groups = [(1.5, 4.25), (6.0, 7.0)]
settings = p['ducking']
reduction = 10 ** (-{'light': 6, 'medium': 12, 'strong': 18}[settings['strength']] / 20)

def duck(time):
    if not settings['enabled']:
        return 1
    factors = []
    for start, end in groups:
        if time < start - .2 or time >= end + .6:
            factors.append(1)
        elif time < start:
            factors.append(1 - (1 - reduction) * (time - start + .2) / .2)
        elif time <= end:
            factors.append(reduction)
        else:
            factors.append(reduction + (1 - reduction) * (time - end) / .6)
    return min(factors)

def clip_gain(clip, time):
    local = time * 1000 - clip['startMs']
    audible = min(clip['sourceOutMs'] - clip['sourceInMs'], 8000 - clip['startMs'])
    if not 0 <= local < audible:
        return 0
    envelope = clip.get('envelope')
    if envelope:
        source = clip['sourceInMs'] + local
        a, b, fi, fo = [envelope[k] for k in ['sourceInMs', 'sourceOutMs', 'fadeInMs', 'fadeOutMs']]
        factor = min((source - a) / fi if fi else float(source >= a), (b - source) / fo if fo else float(source < b))
    else:
        fi, fo = clip['fadeInMs'], clip['fadeOutMs']
        if fi + fo > audible:
            fi = int(audible * fi / (fi + fo))
            fo = audible - fi
        factor = min(1, local / fi if fi else 1, (audible - local) / fo if fo else 1)
    return clip['volume'] * max(0, min(1, factor))

data = subprocess.check_output([imageio_ffmpeg.get_ffmpeg_exe(), '-v', 'error', '-i', str(movie),
    '-vn', '-ac', '2', '-ar', '48000', '-f', 'f32le', 'pipe:1'])
audio = np.frombuffer(data, dtype='<f4').reshape(-1, 2)[:, 0]
assert abs(len(audio) / 48000 - 8) < .12
windows = []
for center in [.05, .25, .75, 1.1, 1.35, 1.45, 1.55, 1.9, 2.3, 2.7, 3.5, 3.9,
               4.3, 4.65, 4.8, 5.05, 5.3, 5.7, 5.85, 5.95, 6.2, 6.6, 7.05, 7.3, 7.55, 7.8]:
    signal = audio[round((center - .025) * 48000):round((center + .025) * 48000)]
    clock = np.arange(len(signal)) / 48000
    tones = []
    for hz in [440, 880, 1760, 2200, 3300]:
        expected = p['originalAudioVolume'] if hz == 440 else sum(
            clip_gain(c, center) * (duck(center) if c in p['audioClips'] else 1)
            for c in p['audioClips'] + p['voiceClips'] if c['assetId'] == str(hz))
        measured = float(2 * abs(np.mean(signal * np.exp(-2j * np.pi * hz * clock))) / (2000 / 32768))
        error = abs(measured - expected)
        assert error < .065, dict(seconds=center, hz=hz, expected=expected, measured=measured, error=error)
        tones.append(dict(hz=hz, expected=expected, measured=measured, error=error))
    windows.append(dict(seconds=center, duckGain=duck(center), tones=tones))
result = dict(ducking=settings, durationSeconds=len(audio) / 48000,
    maximumGainError=max(t['error'] for w in windows for t in w['tones']), windows=windows)
metrics.write_text(json.dumps(result, indent=2) + '\n', encoding='utf-8')
print('Voice balance export passed:', {k: v for k, v in result.items() if k != 'windows'})
