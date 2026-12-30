"""Generate source-clock/pitch fixtures and seed two new owned speed QA projects."""
import argparse, datetime, json, subprocess, wave
from pathlib import Path
import imageio_ffmpeg
import numpy as np

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('directory', type=Path)
parser.add_argument('--seed', action='store_true')
args = parser.parse_args()
adb = [r'C:\tools\android-sdk\platform-tools\adb.exe', '-s', 'emulator-5554']
identities = ['speed-dissolve-qa-20261223', 'speed-qa-20261223']
if args.seed:
    for identity in identities:
        if subprocess.run(adb + ['shell', 'run-as', 'app.piko.piko', 'ls', f'app_flutter/piko/projects/{identity}'], capture_output=True).returncode == 0:
            raise SystemExit('Owned QA target exists; refusing to overwrite: ' + identity)
args.directory.mkdir(parents=True, exist_ok=True)
for hz in [880, 2640, 3300]:
    samples = np.round(2000 * np.sin(2 * np.pi * hz * np.arange(16 * 48000) / 48000)).astype('<i2')
    with wave.open(str(args.directory / f'piko-speed-{hz}.wav'), 'wb') as output:
        output.setnchannels(2); output.setsampwidth(2); output.setframerate(48000)
        output.writeframes(np.repeat(samples[:, None], 2, axis=1).tobytes())
subprocess.run([imageio_ffmpeg.get_ffmpeg_exe(), '-v', 'error', '-f', 'lavfi', '-i',
    'color=c=0x203040:s=640x360:r=30:d=2[a];color=c=0x206030:s=640x360:r=30:d=2[b];[a][b]concat=n=2:v=1:a=0,drawbox=x=270:y=150:w=100:h=60:color=white:t=fill',
    '-i', str(args.directory / 'piko-speed-880.wav'), '-t', '4', '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
    '-color_primaries', 'bt709', '-color_trc', 'bt709', '-colorspace', 'bt709', '-c:a', 'aac', '-b:a', '128k',
    '-y', str(args.directory / 'piko-speed-video.mp4')], check=True)
print('Generated two-color source clock, white marker and three independent tones.', flush=True)
if not args.seed: raise SystemExit(0)

def run(*args): return subprocess.check_output(adb + list(args), text=True)
for identity in identities:
    dissolve = 'dissolve' in identity
    relative = f'app_flutter/piko/projects/{identity}'
    private = f'/data/user/0/app.piko.piko/{relative}'
    assets = []
    for name in ['video', '2640', '3300']:
        video = name == 'video'; filename = f'piko-speed-{name}.{"mp4" if video else "wav"}'
        assets.append(dict(id=name, name=filename, path=f'{private}/media/{filename}', durationMs=4000 if video else 16000,
            width=640 if video else 0, height=360 if video else 0, kind='video' if video else 'audio', thumbnailPath=None))
    clips = []
    for i, speed in enumerate([.5 if dissolve else 1, 1, 1.5, 2]):
        clips.append(dict(id=f'clip-{i}', assetId='video', sourceInMs=500, sourceOutMs=3500, speed=speed,
            color=dict(exposure=0, contrast=0, saturation=0, warmth=0),
            transform=dict(rotation=0, zoom=1, x=-.25, y=0, left=0, right=0, top=0, bottom=0, flipHorizontal=False,
                motion=dict(sourceInMs=500, sourceOutMs=3500, start=dict(zoom=1, x=-.25, y=0), end=dict(zoom=1, x=.25, y=0))),
            title=dict(text=['SLOW', 'NORMAL', 'FAST', 'FASTER'][i], size=48, x=0, y=-.7, color='yellow', bold=True, background=False,
                sourceInMs=1000, sourceOutMs=3000)))
    def sound(identity, asset, start, end, volume, fade):
        return dict(id=identity, assetId=asset, sourceInMs=0, sourceOutMs=end, startMs=start, volume=volume,
            fadeInMs=fade, fadeOutMs=fade, envelope=None)
    now = datetime.datetime.now(datetime.timezone.utc).isoformat()
    project = dict(schemaVersion=11, id=identity, name='Piko Speed Dissolve QA' if dissolve else 'Piko Speed QA', frame='landscape',
        createdAt=now, updatedAt=now, assets=assets, clips=clips, originalAudioVolume=.4,
        transitions=[dict(fromClipId=f'clip-{i}', toClipId=f'clip-{i+1}', durationMs=250) for i in range(3)] if dissolve else [],
        ducking=dict(enabled=True, strength='medium'), audioClips=[sound('music', '2640', 0, 16000, .2, 500)],
        voiceClips=[sound('voice', '3300', 4000, 2000, .3, 200)])
    run('shell', 'run-as', 'app.piko.piko', 'mkdir', '-p', relative + '/media')
    for asset in assets:
        run('push', str(args.directory / asset['name']), '/data/local/tmp/' + asset['name'])
        run('shell', 'run-as', 'app.piko.piko', 'cp', '/data/local/tmp/' + asset['name'], asset['path'])
    host = args.directory / f'{identity}.json'; host.write_text(json.dumps(project, indent=2) + '\n', encoding='utf-8')
    run('push', str(host), '/data/local/tmp/piko-speed-project.json')
    run('shell', 'run-as', 'app.piko.piko', 'cp', '/data/local/tmp/piko-speed-project.json', relative + '/project.json')
    print('Created', identity, flush=True)
