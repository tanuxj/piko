"""Seed new owned freeze QA projects using the existing local speed-test media only.

Usage: make_freeze_fixture.py existing-speed-fixture-directory output-directory --seed
No new music/audio is generated. Existing user projects are never replaced.
"""
import argparse, datetime, json, shutil, subprocess
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('source', type=Path)
parser.add_argument('output', type=Path)
parser.add_argument('--seed', action='store_true')
args = parser.parse_args()
adb = [r'C:\tools\android-sdk\platform-tools\adb.exe', '-s', 'emulator-5554']
names = ['piko-speed-video.mp4', 'piko-speed-2640.wav', 'piko-speed-3300.wav']
assert all((args.source / name).is_file() for name in names), 'Use the existing local speed fixture.'
identities = ['freeze-dissolve-qa-20261224', 'freeze-qa-20261224']
if args.seed:
    for identity in identities:
        if subprocess.run(adb + ['shell', 'run-as', 'app.piko.piko', 'ls', f'app_flutter/piko/projects/{identity}'], capture_output=True).returncode == 0:
            raise SystemExit('Owned QA target exists; refusing to replace: ' + identity)
args.output.mkdir(parents=True, exist_ok=True)
for name in names:
    target = args.output / name
    if not target.exists(): shutil.copy2(args.source / name, target)

def run(*items): return subprocess.check_output(adb + list(items), text=True)
for identity in identities:
    dissolve = 'dissolve' in identity
    relative = f'app_flutter/piko/projects/{identity}'
    private = f'/data/user/0/app.piko.piko/{relative}'
    assets = [dict(id=key, name=name, path=f'{private}/media/{name}', durationMs=4000 if key=='video' else 16000,
        width=640 if key=='video' else 0, height=360 if key=='video' else 0, kind='video' if key=='video' else 'audio', thumbnailPath=None)
        for key, name in zip(['video', 'music', 'voice'], names)]
    clips = []
    for index in range(3 if dissolve else 1):
        clips.append(dict(id=f'clip-{index}', assetId='video', sourceInMs=500, sourceOutMs=3500, speed=1.5 if index==0 else 1,
            transform=dict(rotation=90, zoom=1.2, x=-.2, y=0, left=.05, right=.1, top=.05, bottom=.05, flipHorizontal=True,
                motion=dict(sourceInMs=500, sourceOutMs=3500, start=dict(zoom=1.2,x=-.2,y=0), end=dict(zoom=1.4,x=.2,y=.1))),
            color=dict(exposure=.25,contrast=.1,saturation=.2,warmth=.1),
            title=dict(text='HOLD', sourceInMs=1000, sourceOutMs=3000, size=48, x=0, y=-.7, color='yellow', bold=True, background=False)))
    def sound(identity, asset, start, length, volume, fade):
        return dict(id=identity,assetId=asset,startMs=start,sourceInMs=0,sourceOutMs=length,volume=volume,
            fadeInMs=fade,fadeOutMs=fade,envelope=None)
    now = datetime.datetime.now(datetime.timezone.utc).isoformat()
    project = dict(schemaVersion=11,id=identity,name='Piko Freeze Dissolve QA' if dissolve else 'Piko Freeze QA',frame='landscape',
        createdAt=now,updatedAt=now,assets=assets,clips=clips,originalAudioVolume=.4,ducking=dict(enabled=True,strength='medium'),
        audioClips=[sound('music','music',0,16000,.2,500)],voiceClips=[sound('voice','voice',1500,1500,.3,200)],
        transitions=[dict(fromClipId=f'clip-{i}',toClipId=f'clip-{i+1}',durationMs=250) for i in range(2)] if dissolve else [])
    host = args.output / (identity+'.json');host.write_text(json.dumps(project,indent=2)+'\n',encoding='utf-8')
    if not args.seed: continue
    run('shell','run-as','app.piko.piko','mkdir','-p',relative+'/media')
    for asset in assets:
        run('push',str(args.output/asset['name']),'/data/local/tmp/'+asset['name'])
        run('shell','run-as','app.piko.piko','cp','/data/local/tmp/'+asset['name'],asset['path'])
    run('push',str(host),'/data/local/tmp/piko-freeze-project.json')
    run('shell','run-as','app.piko.piko','cp','/data/local/tmp/piko-freeze-project.json',relative+'/project.json')
    print('Created new owned project:',identity,flush=True)
