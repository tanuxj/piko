"""Copy existing owned QA material into new animation projects; generate no audio.

Usage: make_overlay_animation_fixture.py speed-fixture-directory output-directory [--seed]
Existing project IDs are never replaced.
"""
import argparse, datetime, json, shutil, subprocess
from pathlib import Path

p=argparse.ArgumentParser(description=__doc__)
p.add_argument('source',type=Path);p.add_argument('output',type=Path);p.add_argument('--seed',action='store_true')
a=p.parse_args();a.output.mkdir(parents=True,exist_ok=True)
root=Path(__file__).resolve().parent
adb=[r'C:\tools\android-sdk\platform-tools\adb.exe','-s','emulator-5554']
cases=[('overlay-slide-qa-20261224','overlay-dissolve-project.json','slide'),
       ('overlay-fade-qa-20261224','overlay-freeze-project.json','fade')]
if a.seed:
    for identity,_,_ in cases:
        if subprocess.run(adb+['shell','run-as','app.piko.piko','ls',f'app_flutter/piko/projects/{identity}'],capture_output=True).returncode==0:
            raise SystemExit('Refusing to replace existing project: '+identity)
def run(*args):return subprocess.check_output(adb+list(args),text=True)
for identity,template,effect in cases:
    data=json.loads((root/template).read_text(encoding='utf-8-sig'))
    relative=f'app_flutter/piko/projects/{identity}';private=f'/data/user/0/app.piko.piko/{relative}'
    sources=[]
    for asset in data['assets']:
        source=root/'overlay-hold-frame.png' if asset['kind']=='image' else a.source/asset['name']
        assert source.is_file(),source
        filename=asset['id']+('.png' if asset['kind']=='image' else '.mp4' if asset['kind']=='video' else '.wav')
        target=a.output/filename
        if not target.exists():shutil.copy2(source,target)
        asset['path']=f'{private}/media/{filename}'
        asset['thumbnailPath']=asset['path'] if asset['kind']=='image' else None
        sources.append((target,asset['path']))
    now=datetime.datetime.now(datetime.timezone.utc).isoformat()
    data.update(schemaVersion=14,id=identity,name=f'Piko Overlay {effect.title()} QA',createdAt=now,updatedAt=now)
    data['overlay'].update(opacity=.6,volume=.5,animation=dict(enter=effect,exit=effect,enterMs=1000,exitMs=1000,
        enterEdge='left',exitEdge='right'))
    target=a.output/(identity+'.json');target.write_text(json.dumps(data,indent=2)+'\n',encoding='utf-8')
    if not a.seed:continue
    run('shell','run-as','app.piko.piko','mkdir','-p',relative+'/media')
    for host,device in sources:
        run('push',str(host),'/data/local/tmp/piko-animation-'+host.name)
        run('shell','run-as','app.piko.piko','cp','/data/local/tmp/piko-animation-'+host.name,device)
    run('push',str(target),'/data/local/tmp/piko-animation-project.json')
    run('shell','run-as','app.piko.piko','cp','/data/local/tmp/piko-animation-project.json',relative+'/project.json')
    print('Created owned animation QA project:',identity,flush=True)
