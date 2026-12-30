"""Synthetic stepped envelopes for native waveform and direct-trim QA; never overwrite a project."""
import argparse,datetime,json,subprocess,wave
from pathlib import Path
import imageio_ffmpeg
import numpy as np

parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('directory',type=Path)
parser.add_argument('--seed',action='store_true')
args=parser.parse_args();args.directory.mkdir(parents=True,exist_ok=True)
def amplitudes(times):
    return np.array([0,10000,1000,4000,0,8000,1500,5000,0,9000,2000,7000,0,4000,1000,6000])[np.minimum((times*2).astype(int),15)]
times=np.arange(8*48000)/48000
for name,hz in [('steps',880),('voice',1760)]:
    samples=np.round(amplitudes(times)*np.sin(2*np.pi*hz*times)).astype('<i2')
    # Opposite stereo phases ensure a mono sum cannot be mistaken for source peaks.
    with wave.open(str(args.directory/f'piko-waveform-{name}.wav'),'wb') as out:
        out.setnchannels(2);out.setsampwidth(2);out.setframerate(48000)
        out.writeframes(np.stack([samples,-samples],axis=1).tobytes())
subprocess.run([imageio_ffmpeg.get_ffmpeg_exe(),'-v','error','-i',str(args.directory/'piko-waveform-voice.wav'),
    '-c:a','aac','-b:a','128k','-y',str(args.directory/'piko-waveform-voice.m4a')],check=True)
original=np.round(2000*np.sin(2*np.pi*440*times[:4*48000])).astype('<i2')
with wave.open(str(args.directory/'piko-waveform-source.wav'),'wb') as out:
    out.setnchannels(2);out.setsampwidth(2);out.setframerate(48000)
    out.writeframes(np.repeat(original[:,None],2,axis=1).tobytes())
subprocess.run([imageio_ffmpeg.get_ffmpeg_exe(),'-v','error','-f','lavfi','-i',
    'color=c=0x203040:s=640x360:r=30:d=4,drawbox=x=270:y=150:w=100:h=60:color=white:t=fill',
    '-i',str(args.directory/'piko-waveform-source.wav'),'-t','4','-c:v','libx264','-pix_fmt','yuv420p',
    '-color_primaries','bt709','-color_trc','bt709','-colorspace','bt709','-c:a','aac','-b:a','128k',
    '-movflags','+faststart','-y',str(args.directory/'piko-waveform-video.mp4')],check=True)
print('Generated stepped PCM, AAC and video fixtures.',flush=True)
if not args.seed:raise SystemExit(0)
adb=[r'C:\tools\android-sdk\platform-tools\adb.exe','-s','emulator-5554']
def run(*items):return subprocess.run(adb+list(items),check=True,capture_output=True,text=True).stdout
identity='waveform-qa-20261223';relative=f'app_flutter/piko/projects/{identity}'
private=f'/data/user/0/app.piko.piko/{relative}'
if subprocess.run(adb+['shell','run-as','app.piko.piko','ls',relative],capture_output=True).returncode==0:
    raise SystemExit('QA project exists; refusing to overwrite.')
assets=[]
for name,kind,extension,duration in [('video','video','mp4',4000),('steps','audio','wav',8000),('voice','audio','m4a',8000)]:
    filename=f'piko-waveform-{name}.{extension}'
    assets.append(dict(id=name,name=filename,path=f'{private}/media/{filename}',kind=kind,durationMs=duration,
        width=640 if kind=='video' else 0,height=360 if kind=='video' else 0,thumbnailPath=None))
def sound(identity,asset,start,source_in,source_out,volume):
    return dict(id=identity,assetId=asset,startMs=start,sourceInMs=source_in,sourceOutMs=source_out,
        volume=volume,fadeInMs=500,fadeOutMs=500,envelope=None)
now=datetime.datetime.now(datetime.timezone.utc).isoformat()
project=dict(schemaVersion=9,id=identity,name='Piko Waveform QA',frame='landscape',createdAt=now,updatedAt=now,
    assets=assets,clips=[dict(id=f'video-{i}',assetId='video',sourceInMs=500,sourceOutMs=3500) for i in [1,2]],
    transitions=[],originalAudioVolume=.2,
    audioClips=[sound('trim-target','steps',1000,1000,4000,.5),sound('neighbor','steps',5000,0,1000,.3)],
    voiceClips=[sound('aac-voice','voice',4500,0,1500,.4)])
run('shell','run-as','app.piko.piko','mkdir','-p',f'{relative}/media')
for asset in assets:
    run('push',str(args.directory/asset['name']),'/data/local/tmp/'+asset['name'])
    run('shell','run-as','app.piko.piko','cp','/data/local/tmp/'+asset['name'],asset['path'])
host=args.directory/'piko-waveform-project.json';host.write_text(json.dumps(project,indent=2)+'\n',encoding='utf-8')
run('push',str(host),'/data/local/tmp/piko-waveform-project.json')
run('shell','run-as','app.piko.piko','cp','/data/local/tmp/piko-waveform-project.json',relative+'/project.json')
print('Created new owned waveform QA project.',flush=True)
