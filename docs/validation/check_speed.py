"""Check source-clock colors, retimed motion/titles, pitch and mixing in actual speed exports.

Usage: check_speed.py movie.mp4 saved-plan.json metrics.json
Streams RGB frames to keep memory bounded; output cadence may be variable.
"""
import json, math, re, subprocess, sys
from pathlib import Path
import imageio_ffmpeg
import numpy as np

movie, plan, metrics = map(Path, sys.argv[1:4])
raw = plan.read_bytes()
p = json.loads(raw.decode('utf-16' if raw.startswith((b'\xff\xfe', b'\xfe\xff')) else 'utf-8-sig'))
assert 11 <= p['schemaVersion'] <= 14
assert p.get('overlay') is None, 'Use check_overlay.py for picture-in-picture fixtures.'
assert [c['speed'] for c in p['clips']] == [.5, 1, 1.5, 2]
assert all((c['sourceInMs'], c['sourceOutMs']) == (500, 3500) for c in p['clips'])
assert p['audioClips'][0]['startMs'] == 0 and p['voiceClips'][0]['startMs'] == 4000
assert p['ducking'] == dict(enabled=True, strength='medium')
joins = {t['fromClipId']: t['durationMs'] / 1000 for t in p['transitions']}
starts, durations, incoming = [], [], []
cursor = 0
for i, clip in enumerate(p['clips']):
    overlap = joins.get(p['clips'][i - 1]['id'], 0) if i else 0
    duration = (clip['sourceOutMs'] - clip['sourceInMs']) / 1000 / clip['speed']
    starts.append(cursor - overlap); durations.append(duration); incoming.append(overlap)
    cursor = starts[-1] + duration
duration = cursor
ff = imageio_ffmpeg.get_ffmpeg_exe()
inspection = subprocess.run([ff, '-hide_banner', '-i', str(movie), '-map', '0:v:0', '-vf', 'showinfo',
    '-fps_mode', 'passthrough', '-f', 'null', '-'], capture_output=True, text=True, check=True).stderr
frames = re.findall(r'n:\s*\d+\s+pts:.*?pts_time:([\d.]+).*?s:(\d+)x(\d+)', inspection)
assert frames and all((int(w), int(h)) == (1280, 720) for _, w, h in frames)
times = [float(t) for t, _, _ in frames]
assert all(a < b for a, b in zip(times, times[1:]))
assert times[0] < .08 and 0 < duration - times[-1] < .15
assert 170 < len(times) <= math.ceil(duration * 24) + 1
maximum_rate = max(sum(t <= x < t + 1 for x in times) for t in np.arange(0, duration - 1, .1))
assert maximum_rate <= 25, maximum_rate

decoder = subprocess.Popen([ff, '-v', 'error', '-i', str(movie), '-an', '-pix_fmt', 'rgb24',
    '-fps_mode', 'passthrough', '-f', 'rawvideo', 'pipe:1'], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
geometry_errors, color_checks, title_checks = [], 0, 0
try:
    for t in times:
        data = bytearray()
        while len(data) < 1280 * 720 * 3:
            chunk = decoder.stdout.read(1280 * 720 * 3 - len(data))
            assert chunk, 'Truncated raw decode'
            data.extend(chunk)
        rgb = np.frombuffer(data, dtype=np.uint8).reshape(720, 1280, 3)
        active = [i for i in range(4) if starts[i] <= t < starts[i] + durations[i]]
        if len(active) != 1: continue
        i = active[0]; clip = p['clips'][i]
        # Allow one source frame for secondary-input sample selection near joins.
        source = .5 + (t - starts[i]) * clip['speed']
        pose_x = -.25 + .5 * np.clip((source - .5) / 3, 0, 1)
        region = rgb[270:450]
        ys, xs = np.where(np.all(region > 220, axis=2))
        assert len(xs) > 10000, dict(seconds=t, missingMarker=True)
        observed = [xs.min(), xs.max() + 1, ys.min() + 270, ys.max() + 271]
        expected = [540 + 640 * pose_x, 740 + 640 * pose_x, 300, 420]
        error = float(max(abs(a - b) for a, b in zip(observed, expected)))
        assert error < 6, dict(seconds=t, clip=i, observed=observed, expected=expected, error=error)
        geometry_errors.append(error)
        if abs(source - 2) > .08:
            r, g, b = map(int, rgb[80, 640])
            assert (g - b > 15) if source > 2 else (b - g > 5), dict(seconds=t, source=source, rgb=[r, g, b])
            color_checks += 1
        if min(abs(source - 1), abs(source - 3)) > .1:
            yellow = (rgb[:, :, 0] > 160) & (rgb[:, :, 1] > 120) & (rgb[:, :, 2] < 150)
            visible = int(np.count_nonzero(yellow)) > 60
            assert visible == (1 < source < 3), dict(seconds=t, source=source, titleVisible=visible)
            title_checks += 1
    assert not decoder.stdout.read(1), 'Extra unaccounted decoded frames'
    assert decoder.wait() == 0
finally:
    decoder.stdout.close()
    if decoder.poll() is None: decoder.kill(); decoder.wait()

audio = np.frombuffer(subprocess.check_output([ff, '-v', 'error', '-i', str(movie), '-vn', '-ac', '2',
    '-ar', '48000', '-f', 'f32le', 'pipe:1']), dtype='<f4').reshape(-1, 2)[:, 0]
assert abs(len(audio) / 48000 - duration) < .12

def gain(clip, center):
    local = center - clip['startMs'] / 1000
    audible = min((clip['sourceOutMs'] - clip['sourceInMs']) / 1000, duration - clip['startMs'] / 1000)
    if not 0 <= local < audible: return 0
    fi, fo = clip['fadeInMs'] / 1000, clip['fadeOutMs'] / 1000
    if fi + fo > audible: fi, fo = audible * fi / (fi + fo), audible * fo / (fi + fo)
    return clip['volume'] * min(1, local / fi if fi else 1, (audible - local) / fo if fo else 1)

def duck(t):
    reduction = 10 ** (-12 / 20)
    if t < 3.8 or t >= 6.6: return 1
    if t < 4: return 1 - (1 - reduction) * (t - 3.8) / .2
    if t <= 6: return reduction
    return reduction + (1 - reduction) * (t - 6) / .6

centers = sorted(set([s + d * fraction for s, d in zip(starts, durations) for fraction in [.25, .75]] +
    [t for t in [.25, 1, 2.5, 3.5, 4.3, 5, 6.3, 7, 8.5, 9.5, 10.5, 11, 12.15] if t < duration - .2]))
windows = []
for center in centers:
    if any(abs(center - boundary) < .2 for boundary in starts[1:]) or any(
        s - .2 < center < s + overlap + .2 for s, overlap in zip(starts, incoming) if overlap): continue
    signal = audio[round((center - .1) * 48000):round((center + .1) * 48000)]
    clock = np.arange(len(signal)) / 48000
    tones = []
    for hz, expected in [(880, .4), (2640, gain(p['audioClips'][0], center) * duck(center)), (3300, gain(p['voiceClips'][0], center))]:
        measured = float(2 * abs(np.mean(signal * np.exp(-2j * np.pi * hz * clock))) / (2000 / 32768))
        assert abs(measured - expected) < .08, dict(seconds=center, hz=hz, expected=expected, measured=measured)
        tones.append(dict(hz=hz, expected=expected, measured=measured, error=abs(measured - expected)))
    spectrum = np.abs(np.fft.rfft(signal * np.hanning(len(signal))))
    hz = np.fft.rfftfreq(len(signal), 1 / 48000)
    selected = (hz >= 300) & (hz <= 2000)
    peak = float(hz[selected][np.argmax(spectrum[selected])])
    assert abs(peak - 880) <= 5, dict(seconds=center, pitchHz=peak)
    windows.append(dict(seconds=center, originalPitchHz=peak, tones=tones))
result = dict(durationSeconds=duration, audioDurationSeconds=len(audio) / 48000,
    frameCount=len(times), lastFrameSeconds=times[-1], maximumFramesInOneSecond=int(maximum_rate),
    geometryFrames=len(geometry_errors), maximumGeometryError=max(geometry_errors), sourceColorChecks=color_checks,
    titleChecks=title_checks, maximumGainError=max(t['error'] for w in windows for t in w['tones']),
    sizeBytes=movie.stat().st_size, pitchChecks=len(windows), windows=windows)
metrics.write_text(json.dumps(result, indent=2) + '\n', encoding='utf-8')
print(json.dumps({k: v for k, v in result.items() if k != 'windows'}, indent=2))
