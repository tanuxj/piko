"""Seed new owned PiP QA projects from existing local speed-test media.

Usage: make_overlay_fixture.py existing-speed-fixture-directory output-directory --seed
Refuses to replace an existing project. Generates no music or audio.
"""
import argparse, datetime, json, shutil, subprocess
from pathlib import Path

p = argparse.ArgumentParser(description=__doc__)
p.add_argument('source', type=Path)
p.add_argument('output', type=Path)
p.add_argument('--seed', action='store_true')
a = p.parse_args()
adb = [r'C:\tools\android-sdk\platform-tools\adb.exe', '-s', 'emulator-5554']
ids = ['pip-dissolve-qa-20261224', 'pip-qa-20261224']
names = ['piko-speed-video.mp4', 'piko-speed-2640.wav', 'piko-speed-3300.wav']
assert all((a.source / name).is_file() for name in names)
if a.seed:
    for identity in ids:
        if subprocess.run(adb + ['shell', 'run-as', 'app.piko.piko', 'ls', f'app_flutter/piko/projects/{identity}'],capture_output=True).returncode == 0:
            raise SystemExit('Refusing to replace existing QA project: '+identity)
a.output.mkdir(parents=True,exist_ok=True)
for name in names:
    if not (a.output/name).exists(): shutil.copy2(a.source/name,a.output/name)
def run(*args): return subprocess.check_output(adb+list(args),text=True)
for identity in ids:
    dissolve='dissolve' in identity
    relative=f'app_flutter/piko/projects/{identity}'
    private=f'/data/user/0/app.piko.piko/{relative}'
    assets=[dict(id=key,name=name,path=f'{private}/media/{name}',durationMs=4000 if key=='video' else 16000,
      width=640 if key=='video' else 0,height=360 if key=='video' else 0,kind='video' if key=='video' else 'audio',thumbnailPath=None)
      for key,name in zip(['video','music','voice'],names)]
    clips=[dict(id=f'clip-{i}',assetId='video',sourceInMs=2000,sourceOutMs=4000,speed=1,
      transform=dict(rotation=0,zoom=1,x=0,y=0,left=0,right=0,top=0,bottom=0,flipHorizontal=False),
      color=dict(exposure=0,contrast=0,saturation=0,warmth=0),title=None) for i in range(3)]
    # The second base clip is blue during the dissolve variant, making joins measurable.
    if dissolve: clips[1].update(sourceInMs=0,sourceOutMs=2000)
    now=datetime.datetime.now(datetime.timezone.utc).isoformat()
    def sound(key,start,length,volume):return dict(id=key,assetId=key,sourceInMs=0,sourceOutMs=length,startMs=start,volume=volume,fadeInMs=0,fadeOutMs=0,envelope=None)
    data=dict(schemaVersion=13,id=identity,name='Piko PiP Dissolve QA' if dissolve else 'Piko PiP QA',frame='landscape',
      createdAt=now,updatedAt=now,assets=assets,clips=clips,originalAudioVolume=0,
      ducking=dict(enabled=True,strength='medium'),audioClips=[sound('music',0,16000,.2)],
      voiceClips=[sound('voice',3500,1000,.3)],
      transitions=[dict(fromClipId=f'clip-{i}',toClipId=f'clip-{i+1}',durationMs=250) for i in range(2)] if dissolve else [],
      overlay=dict(assetId='video',sourceInMs=500,sourceOutMs=3500,startMs=1000,x=.1,y=.1,width=.35,opacity=.5,volume=.5))
    host=a.output/(identity+'.json');host.write_text(json.dumps(data,indent=2)+'\n',encoding='utf-8')
    if not a.seed:continue
    run('shell','run-as','app.piko.piko','mkdir','-p',relative+'/media')
    for asset in assets:
        run('push',str(a.output/asset['name']),'/data/local/tmp/'+asset['name'])
        run('shell','run-as','app.piko.piko','cp','/data/local/tmp/'+asset['name'],asset['path'])
    run('push',str(host),'/data/local/tmp/piko-overlay-project.json')
    run('shell','run-as','app.piko.piko','cp','/data/local/tmp/piko-overlay-project.json',relative+'/project.json')
    print('Created new owned project:',identity,flush=True)
