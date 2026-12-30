"""Decode actual freeze exports: stable look, resumption, silent hold, independent mix.

Usage: check_freeze.py movie.mp4 saved-plan.json metrics.json [source|24]
Streams RGB video to bound memory. Uses the existing local 880/2640/3300 Hz fixtures.
"""
import json, math, re, subprocess, sys
from pathlib import Path
import imageio_ffmpeg
import numpy as np

movie, plan, metrics = map(Path, sys.argv[1:4])
cap = sys.argv[4] if len(sys.argv) > 4 else '24'
p = json.loads(plan.read_text(encoding='utf-8-sig'))
assert 12 <= p['schemaVersion'] <= 14
assert p.get('overlay') is None, 'Use check_overlay.py for picture-in-picture fixtures.'
assets = {a['id']: a for a in p['assets']}
held_index = next(i for i, c in enumerate(p['clips']) if assets[c['assetId']]['kind'] == 'image')
assert held_index == 1
held = p['clips'][held_index]; left = p['clips'][held_index - 1]; right = p['clips'][held_index + 1]
assert left['sourceOutMs'] == right['sourceInMs'] == 1700
assert left['speed'] == right['speed'] == 1.5
assert held['speed'] == 1 and held['transform']['motion'] is None
assert held['color'] == left['color'] == right['color']
motion = left['transform']['motion']; fraction = (1700 - motion['sourceInMs']) / (motion['sourceOutMs'] - motion['sourceInMs'])
for key in ['zoom', 'x', 'y']:
    expected = motion['start'][key] + (motion['end'][key] - motion['start'][key]) * fraction
    assert abs(held['transform'][key] - expected) < .00001
for key in ['rotation', 'flipHorizontal', 'left', 'right', 'top', 'bottom']:
    assert held['transform'][key] == left['transform'][key]
assert held['title']['text'] == left['title']['text'] == 'HOLD'
assert held['title']['sourceInMs'] == 0 and held['title']['sourceOutMs'] == 10000

joins = {t['fromClipId']: t['durationMs'] / 1000 for t in p['transitions']}
starts, durations, overlaps = [], [], []
cursor = 0
for index, clip in enumerate(p['clips']):
    overlap = joins.get(p['clips'][index - 1]['id'], 0) if index else 0
    duration = (clip['sourceOutMs'] - clip['sourceInMs']) / 1000 / clip['speed']
    starts.append(cursor - overlap); durations.append(duration); overlaps.append(overlap)
    cursor = starts[-1] + duration
duration = cursor; hold_start = starts[held_index]; hold_end = hold_start + durations[held_index]
ff = imageio_ffmpeg.get_ffmpeg_exe()
inspection = subprocess.run([ff, '-hide_banner', '-i', str(movie), '-map', '0:v:0', '-vf', 'showinfo',
    '-fps_mode', 'passthrough', '-f', 'null', '-'], capture_output=True, text=True, check=True).stderr
frames = re.findall(r'n:\s*\d+\s+pts:.*?pts_time:([\d.]+).*?s:(\d+)x(\d+)', inspection)
assert frames
width, height = map(int, frames[0][1:]); assert (width, height) == ((1920, 1080) if cap == 'source' else (1280, 720))
times = [float(t) for t, _, _ in frames]
assert all(a < b for a, b in zip(times, times[1:]))
assert times[0] < .1 and abs(duration - times[-1]) < .15
maximum = 45 if cap == 'source' else int(cap)
rate = max(sum(float(start) <= t < float(start) + 1 for t in times) for start in np.arange(0, duration - 1, .1))
assert rate <= maximum + 1
assert duration * 22 < len(times) <= math.ceil(duration * maximum) + 1

def appearance(rgb):
    white = np.all(rgb > 220, axis=2); ys, xs = np.where(white)
    assert len(xs) > 2000, 'Missing white marker'
    yellow = (rgb[:, :, 0] > 160) & (rgb[:, :, 1] > 120) & (rgb[:, :, 2] < 150)
    sample = rgb[::8, ::8]
    mask = (sample.max(2) > 20) & (sample.max(2) < 150) & (sample.min(2) > 5)
    return dict(marker=[int(xs.min()), int(ys.min()), int(xs.max()+1), int(ys.max()+1)],
        titlePixels=int(np.count_nonzero(yellow)), background=np.median(sample[mask], axis=0).tolist())

decoder = subprocess.Popen([ff, '-v', 'error', '-i', str(movie), '-an', '-pix_fmt', 'rgb24',
    '-fps_mode', 'passthrough', '-f', 'rawvideo', 'pipe:1'], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
reference = before = None
hold_checks = 0; differences = []; marker_errors = []; title_checks = 0; resume_colors = []
try:
    for t in times:
        raw = bytearray()
        while len(raw) < width * height * 3:
            chunk = decoder.stdout.read(width * height * 3 - len(raw)); assert chunk, 'Truncated decode'
            raw.extend(chunk)
        rgb = np.frombuffer(raw, dtype=np.uint8).reshape(height, width, 3)
        if t < hold_start: before = appearance(rgb)
        if hold_start + .1 < t < hold_end - .1:
            current = appearance(rgb)
            assert current['titlePixels'] > 60
            if reference is None:
                reference = rgb.copy(); ref = current
            difference = float(np.mean(np.abs(rgb.astype(np.int16) - reference.astype(np.int16))))
            error = max(abs(a-b) for a, b in zip(current['marker'], ref['marker']))
            assert difference < 2 and error <= 2, dict(seconds=t, meanPixelDifference=difference, markerError=error)
            differences.append(difference); marker_errors.append(error); hold_checks += 1; title_checks += 1
        if hold_end + .05 < t < min(hold_end + .9, starts[2] + durations[2] - overlaps[3] if len(overlaps) > 3 else duration):
            current = appearance(rgb)
            source = right['sourceInMs'] / 1000 + (t - starts[2]) * right['speed']
            if abs(source - 2) > .08:
                color = current['background']
                assert (color[1] > color[2]) == (source > 2), dict(seconds=t, sourceSeconds=source, background=color)
                resume_colors.append(dict(seconds=t, sourceSeconds=source, background=color))
    assert not decoder.stdout.read(1)
    assert decoder.wait() == 0
finally:
    decoder.stdout.close()
    if decoder.poll() is None: decoder.kill(); decoder.wait()
assert hold_checks > durations[held_index] * 20 - 6
assert before is not None and reference is not None
before_marker_error = max(abs(a-b) for a,b in zip(before['marker'], ref['marker']))
before_color_error = max(abs(a-b) for a,b in zip(before['background'], ref['background']))
assert before_marker_error < 12 * width / 1920, (before, ref)
assert before_color_error <= 6, (before, ref)

audio = np.frombuffer(subprocess.check_output([ff, '-v', 'error', '-i', str(movie), '-vn', '-ac', '2',
    '-ar', '48000', '-f', 'f32le', 'pipe:1']), dtype='<f4').reshape(-1, 2)[:, 0]
assert abs(len(audio) / 48000 - duration) < .12

def sound_gain(clip, t):
    local = t - clip['startMs'] / 1000
    audible = min((clip['sourceOutMs'] - clip['sourceInMs']) / 1000, duration - clip['startMs'] / 1000)
    if not 0 <= local < audible: return 0
    fi, fo = clip['fadeInMs'] / 1000, clip['fadeOutMs'] / 1000
    if fi + fo > audible: fi, fo = audible * fi / (fi + fo), audible * fo / (fi + fo)
    return clip['volume'] * min(1, local / fi if fi else 1, (audible - local) / fo if fo else 1)

def duck(t):
    low = 10 ** (-12 / 20)
    if t < 1.3 or t >= 3.6: return 1
    if t < 1.5: return 1 - (1 - low) * (t - 1.3) / .2
    if t <= 3: return low
    return low + (1 - low) * (t - 3) / .6

centers = sorted(set([.25, .5, hold_start + .2, hold_start + .7, hold_end - .2, hold_end + .3,
    hold_end + .7] + [float(t) for t in np.arange(1.25, duration - .1, .5)]))
windows = []
for center in centers:
    if center >= duration - .1 or min(abs(center - hold_start), abs(center - hold_end)) < .08: continue
    active = [i for i in range(len(starts)) if starts[i] <= center < starts[i] + durations[i]]
    ambiguous = len(active) != 1 or any(abs(center - s) < .06 for s in starts[1:])
    expected_original = 0 if active == [held_index] else p['originalAudioVolume']
    signal = audio[round((center - .025) * 48000):round((center + .025) * 48000)]
    clock = np.arange(len(signal)) / 48000
    tones = []
    for hz, expected in [(880, expected_original), (2640, sound_gain(p['audioClips'][0], center) * duck(center)),
                         (3300, sound_gain(p['voiceClips'][0], center))]:
        if hz == 880 and ambiguous: continue
        # Original-video dissolve ramps are tested outside their half-second joins.
        if hz == 880 and any(s - .06 < center < s + overlap + .06 for s, overlap in zip(starts, overlaps) if overlap): continue
        measured = float(2 * abs(np.mean(signal * np.exp(-2j * np.pi * hz * clock))) / (2000 / 32768))
        error = abs(measured - expected)
        assert error < .07, dict(seconds=center, hz=hz, expected=expected, measured=measured, error=error)
        tones.append(dict(hz=hz, expected=expected, measured=measured, error=error))
    windows.append(dict(seconds=center, tones=tones))
result = dict(width=width,height=height,durationSeconds=duration,audioDurationSeconds=len(audio)/48000,
    frames=len(times),lastFrameSeconds=times[-1],maximumFramesInOneSecond=int(rate),holdStartSeconds=hold_start,
    holdEndSeconds=hold_end,holdFramesChecked=hold_checks,maximumHeldMeanPixelDifference=max(differences),
    maximumHeldMarkerError=max(marker_errors),beforeFreezeMarkerError=before_marker_error,
    beforeFreezeBackgroundError=before_color_error,heldAppearance=ref,resumeColorChecks=resume_colors,
    maximumAudioGainError=max(t['error'] for w in windows for t in w['tones']),audioWindows=windows)
metrics.write_text(json.dumps(result,indent=2)+'\n',encoding='utf-8')
print(json.dumps({k:v for k,v in result.items() if k not in ['audioWindows','resumeColorChecks']},indent=2))
