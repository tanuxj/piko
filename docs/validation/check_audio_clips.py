"""Decode generated multi-clip QA and compare every independent tone to its saved envelopes.

Usage: check_audio_clips.py export.mp4 project-snapshot.json metrics.json
No nominal frame-rate assumptions; use check_export_profile.py for video timestamps.
"""
import json
from pathlib import Path
import re
import subprocess
import sys

import imageio_ffmpeg
import numpy as np

movie,plan,metrics=map(Path,sys.argv[1:4])
raw=plan.read_bytes()
p=json.loads(raw.decode('utf-16' if raw.startswith((b'\xff\xfe',b'\xfe\xff')) else 'utf-8-sig'))
assets={a['id']:a for a in p['assets']}
assert not p['transitions'],'This generated audio test uses cuts.'
duration=sum(c['sourceOutMs']-c['sourceInMs'] for c in p['clips'])/1000
assert duration==6
sounds=p['audioClips']+p['voiceClips']
def frequency(clip):
    return int(re.search(r'-(\d+)\.wav$',assets[clip['assetId']]['name'])[1])
frequencies=sorted({440}|{frequency(c) for c in sounds})
def gain(clip,time):
    local=time*1000-clip['startMs']
    audible=min(clip['sourceOutMs']-clip['sourceInMs'],duration*1000-clip['startMs'])
    if not 0<=local<audible: return 0
    env=clip.get('envelope')
    if env:
        source=clip['sourceInMs']+local
        a,b,fi,fo=[env[k] for k in ['sourceInMs','sourceOutMs','fadeInMs','fadeOutMs']]
        factor=min((source-a)/fi if fi else float(source>=a),(b-source)/fo if fo else float(source<b))
    else:
        fi,fo=clip['fadeInMs'],clip['fadeOutMs']
        if fi+fo>audible:
            fi=int(audible*fi/(fi+fo));fo=audible-fi
        factor=min(1,local/fi if fi else 1,(audible-local)/fo if fo else 1)
    return clip['volume']*max(0,min(1,factor))
data=subprocess.run([imageio_ffmpeg.get_ffmpeg_exe(),'-v','error','-i',str(movie),'-vn','-ac','2',
    '-ar','48000','-f','f32le','pipe:1'],capture_output=True,check=True).stdout
# Inspect one original channel. FFmpeg's default stereo-to-mono mix boosts
# identical channels by sqrt(2), which would distort a gain measurement.
audio=np.frombuffer(data,dtype='<f4').reshape(-1,2)[:,0]
assert abs(len(audio)/48000-duration)<.12,(len(audio),duration)
windows=[]
for center in [.15,.45,.75,.975,1.025,1.25,1.8,2.2,2.45,2.55,2.9,3.25,3.75,4.1,4.5,4.9,5.15,5.65,5.95]:
    signal=audio[round((center-.025)*48000):round((center+.025)*48000)]
    time=np.arange(len(signal))/48000
    expected=[p['originalAudioVolume'] if hz==440 else sum(gain(c,center) for c in sounds if frequency(c)==hz) for hz in frequencies]
    measured=[2*abs(np.mean(signal*np.exp(-2j*np.pi*hz*time)))/(2000/32768) for hz in frequencies]
    error=max(abs(a-b) for a,b in zip(measured,expected))
    assert error<.065,dict(seconds=center,frequencies=frequencies,expected=expected,measured=measured,error=error)
    windows.append(dict(seconds=center,expected=expected,measured=measured,maximumGainError=error))
output=dict(durationSeconds=len(audio)/48000,musicClips=len(p['audioClips']),voiceClips=len(p['voiceClips']),
    frequencies=frequencies,maximumGainError=max(w['maximumGainError'] for w in windows),
    peakPcm=float(np.max(np.abs(audio))),windows=windows)
metrics.write_text(json.dumps(output,indent=2)+'\n',encoding='utf-8')
print(json.dumps({k:v for k,v in output.items() if k!='windows'}))
