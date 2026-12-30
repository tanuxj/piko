"""Generate known tones and seed a new owned ducking QA project, never replace one."""
import argparse
import datetime
import json
from pathlib import Path
import subprocess
import wave

import imageio_ffmpeg
import numpy as np

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('directory', type=Path)
parser.add_argument('--seed', action='store_true')
args = parser.parse_args()
adb = [r'C:\tools\android-sdk\platform-tools\adb.exe', '-s', 'emulator-5554']
identity = 'ducking-qa-20261223'
relative = f'app_flutter/piko/projects/{identity}'
private = f'/data/user/0/app.piko.piko/{relative}'
if args.seed and subprocess.run(adb + ['shell', 'run-as', 'app.piko.piko', 'ls', relative], capture_output=True).returncode == 0:
    raise SystemExit('Owned QA project already exists; refusing to overwrite.')
args.directory.mkdir(parents=True, exist_ok=True)
for hz in [440, 880, 1760, 2200, 3300]:
    samples = np.round(2000 * np.sin(2 * np.pi * hz * np.arange(8 * 48000) / 48000)).astype('<i2')
    with wave.open(str(args.directory / f'piko-ducking-{hz}.wav'), 'wb') as output:
        output.setnchannels(2)
        output.setsampwidth(2)
        output.setframerate(48000)
        output.writeframes(np.repeat(samples[:, None], 2, axis=1).tobytes())
subprocess.run([imageio_ffmpeg.get_ffmpeg_exe(), '-v', 'error', '-f', 'lavfi', '-i',
    'color=c=0x203040:s=640x360:r=30:d=4,drawbox=x=270:y=150:w=100:h=60:color=white:t=fill',
    '-i', str(args.directory / 'piko-ducking-440.wav'), '-t', '4', '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
    '-color_primaries', 'bt709', '-color_trc', 'bt709', '-colorspace', 'bt709', '-c:a', 'aac', '-b:a', '128k',
    '-y', str(args.directory / 'piko-ducking-video.mp4')], check=True)
print('Generated synthetic ducking fixture.', flush=True)
if not args.seed:
    raise SystemExit(0)

def run(*items):
    return subprocess.check_output(adb + list(items), text=True)

assets = []
for key in ['video', '880', '1760', '2200', '3300']:
    video = key == 'video'
    assets.append(dict(id=key, name=f'piko-ducking-{key}.{"mp4" if video else "wav"}',
        path=f'{private}/media/piko-ducking-{key}.{"mp4" if video else "wav"}',
        durationMs=4000 if video else 8000, width=640 if video else 0, height=360 if video else 0,
        kind='video' if video else 'audio', thumbnailPath=None))

def sound(identity, asset, start, source_in, source_out, volume, fi=0, fo=0, envelope=None):
    return dict(id=identity, assetId=asset, startMs=start, sourceInMs=source_in, sourceOutMs=source_out,
        volume=volume, fadeInMs=fi, fadeOutMs=fo, envelope=envelope)

now = datetime.datetime.now(datetime.timezone.utc).isoformat()
project = dict(schemaVersion=9, id=identity, name='Piko Voice Balance QA', frame='landscape',
    createdAt=now, updatedAt=now, assets=assets, originalAudioVolume=.2, transitions=[],
    clips=[dict(id=f'video-{i}', assetId='video', sourceInMs=0, sourceOutMs=4000) for i in [1, 2]],
    audioClips=[
        sound('music-a', '880', 0, 500, 4500, .5, 2000, 1000,
            dict(sourceInMs=0, sourceOutMs=8000, fadeInMs=2000, fadeOutMs=1000)),
        sound('music-b', '880', 4500, 1500, 5000, .35, 200, 500),
        sound('music-overlap', '1760', 1000, 500, 7500, .3, 500, 750)],
    voiceClips=[
        sound('take-1', '2200', 1500, 500, 1500, .5, 200, 200),
        sound('take-overlap', '2200', 2250, 2000, 3000, .4, 100, 100),
        sound('take-nearby', '2200', 3750, 3500, 4000, .5),
        sound('take-later', '2200', 6000, 4500, 5500, .6, 150, 150),
        sound('muted', '3300', 5000, 0, 500, 0),
        sound('outside', '3300', 9000, 1000, 2000, .3),
        sound('silent-split', '3300', 0, 0, 1000, .6, envelope=
            dict(sourceInMs=2000, sourceOutMs=3000, fadeInMs=200, fadeOutMs=200))])
run('shell', 'run-as', 'app.piko.piko', 'mkdir', '-p', f'{relative}/media')
for asset in assets:
    run('push', str(args.directory / asset['name']), '/data/local/tmp/' + asset['name'])
    run('shell', 'run-as', 'app.piko.piko', 'cp', '/data/local/tmp/' + asset['name'], asset['path'])
host = args.directory / 'piko-ducking-project.json'
host.write_text(json.dumps(project, indent=2) + '\n', encoding='utf-8')
run('push', str(host), '/data/local/tmp/piko-ducking-project.json')
run('shell', 'run-as', 'app.piko.piko', 'cp', '/data/local/tmp/piko-ducking-project.json', relative + '/project.json')
print('Created separate owned Voice Balance QA project.', flush=True)
