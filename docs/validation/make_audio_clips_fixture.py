"""Generate synthetic multi-clip audio QA. --seed only creates a new owned project."""
import argparse
import datetime
import json
from pathlib import Path
import subprocess
import wave

import imageio_ffmpeg
import numpy as np

parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('directory',type=Path)
parser.add_argument('--seed',action='store_true')
args=parser.parse_args()
args.directory.mkdir(parents=True,exist_ok=True)
def tone(name,hz,seconds):
    samples=np.round(2000*np.sin(2*np.pi*hz*np.arange(seconds*48000)/48000)).astype('<i2')
    with wave.open(str(args.directory/name),'wb') as output:
        output.setnchannels(2);output.setsampwidth(2);output.setframerate(48000)
        output.writeframes(np.repeat(samples[:,None],2,axis=1).tobytes())
tone('piko-clips-source.wav',440,4)
for name,hz in [('music-880',880),('music-1760',1760),('voice-2200',2200),('voice-2640',2640),('voice-3300',3300)]:
    tone(f'piko-clips-{name}.wav',hz,8)
tone('piko-clips-extra-3960.wav',3960,1)
movie=args.directory/'piko-clips-video.mp4'
subprocess.run([imageio_ffmpeg.get_ffmpeg_exe(),'-v','error','-f','lavfi','-i',
    'color=c=0x203040:s=640x360:r=30:d=4,drawbox=x=270:y=150:w=100:h=60:color=white:t=fill',
    '-i',str(args.directory/'piko-clips-source.wav'),'-t','4','-c:v','libx264','-pix_fmt','yuv420p',
    '-color_primaries','bt709','-color_trc','bt709','-colorspace','bt709','-c:a','aac','-b:a','128k',
    '-movflags','+faststart','-y',str(movie)],check=True)
print('Generated video, five independent tones and a short import fixture.',flush=True)
if not args.seed: raise SystemExit(0)
adb=[r'C:\tools\android-sdk\platform-tools\adb.exe','-s','emulator-5554']
def run(*items):
    return subprocess.run(adb+list(items),check=True,capture_output=True,text=True).stdout
identity='audio-clips-qa-20261223'
relative=f'app_flutter/piko/projects/{identity}'
private=f'/data/user/0/app.piko.piko/{relative}'
if subprocess.run(adb+['shell','run-as','app.piko.piko','ls',relative],capture_output=True).returncode==0:
    raise SystemExit('Owned QA target already exists; refusing to overwrite.')
assets=[]
for name in ['video','music-880','music-1760','voice-2200','voice-2640','voice-3300']:
    video=name=='video'
    filename=f'piko-clips-{name}.{"mp4" if video else "wav"}'
    assets.append(dict(id=name,name=filename,path=f'{private}/media/{filename}',durationMs=4000 if video else 8000,
        width=640 if video else 0,height=360 if video else 0,kind='video' if video else 'audio',thumbnailPath=None))
def sound(identity,asset,start,source_in,source_out,volume,fade_in,fade_out):
    return dict(id=identity,assetId=asset,startMs=start,sourceInMs=source_in,sourceOutMs=source_out,
        volume=volume,fadeInMs=fade_in,fadeOutMs=fade_out,envelope=None)
now=datetime.datetime.now(datetime.timezone.utc).isoformat()
project=dict(schemaVersion=9,id=identity,name='Piko Audio Clips QA',frame='landscape',createdAt=now,updatedAt=now,
    assets=assets,clips=[dict(id=f'video-{i}',assetId='video',sourceInMs=500,sourceOutMs=3500) for i in [1,2]],
    transitions=[],originalAudioVolume=.3,
    audioClips=[sound('music-a','music-880',0,500,4500,.4,2000,1000),
        sound('music-b','music-1760',2500,1000,4500,.3,500,1000)],
    voiceClips=[sound('voice-a','voice-2200',500,250,2250,.5,500,500),
        sound('voice-b','voice-2640',4000,500,2500,.4,500,500),
        sound('voice-c','voice-3300',1500,1000,2500,.25,250,250)])
run('shell','run-as','app.piko.piko','mkdir','-p',f'{relative}/media')
for asset in assets:
    name=asset['name']
    run('push',str(args.directory/name),f'/data/local/tmp/{name}')
    run('shell','run-as','app.piko.piko','cp',f'/data/local/tmp/{name}',f'{relative}/media/{name}')
extra='piko-clips-extra-3960.wav'
run('push',str(args.directory/extra),f'/sdcard/Download/{extra}')
host=args.directory/'piko-audio-clips-project.json'
host.write_text(json.dumps(project,indent=2)+'\n',encoding='utf-8')
run('push',str(host),'/data/local/tmp/piko-audio-clips-project.json')
run('shell','run-as','app.piko.piko','cp','/data/local/tmp/piko-audio-clips-project.json',f'{relative}/project.json')
print('Created new owned QA project',identity,flush=True)
