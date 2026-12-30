"""Check the direct-trim QA export against its actual sources and saved audio edits.

Usage: check_waveform_trim.py export.mp4 saved-plan.json fixture-directory metrics.json
"""
import json,subprocess,sys
from pathlib import Path
import imageio_ffmpeg
import numpy as np

movie,plan,root,metrics=map(Path,sys.argv[1:5])
raw=plan.read_bytes();p=json.loads(raw.decode('utf-16' if raw.startswith((b'\xff\xfe',b'\xfe\xff')) else 'utf-8-sig'))
assert not p['transitions']
main,neighbor=p['audioClips'];voice=p['voiceClips'][0]
assert (main['startMs'],main['sourceInMs'],main['sourceOutMs'])==(1500,1500,5000),main
assert (neighbor['startMs'],neighbor['sourceInMs'],neighbor['sourceOutMs'])==(5000,0,1000)
assert (voice['startMs'],voice['sourceInMs'],voice['sourceOutMs'])==(4500,0,1500)
assert main.get('envelope') is None
def decode(path):
    data=subprocess.check_output([imageio_ffmpeg.get_ffmpeg_exe(),'-v','error','-i',str(path),'-vn',
        '-ac','2','-ar','48000','-f','f32le','pipe:1'])
    return np.frombuffer(data,dtype='<f4').reshape(-1,2)[:,0]
output=decode(movie)
assert abs(len(output)/48000-6)<.12
assets={a['id']:a for a in p['assets']}
sources={identity:decode(root/a['name']) for identity,a in assets.items()}
def amplitude(data,center,hz):
    first=round((center-.025)*48000);last=first+2400
    signal=data[max(0,first):max(0,last)]
    if len(signal)==0:return 0
    t=np.arange(len(signal))/48000
    return float(2*abs(np.mean(signal*np.exp(-2j*np.pi*hz*t))))
def gain(clip,center):
    local=center*1000-clip['startMs'];duration=min(clip['sourceOutMs']-clip['sourceInMs'],6000-clip['startMs'])
    if not 0<=local<duration:return 0
    fi,fo=clip['fadeInMs'],clip['fadeOutMs']
    if fi+fo>duration:fi=int(duration*fi/(fi+fo));fo=duration-fi
    return clip['volume']*min(1,local/fi if fi else 1,(duration-local)/fo if fo else 1)
windows=[]
for center in np.arange(.125,6,.25):
    measurements=[]
    for hz,clips in [(440,[]),(880,p['audioClips']),(1760,p['voiceClips'])]:
        if hz==440:
            source=amplitude(sources['video'],.75,hz);expected=p['originalAudioVolume']
        else:
            active=[c for c in clips if c['startMs']/1000<=center<(c['startMs']+c['sourceOutMs']-c['sourceInMs'])/1000]
            source=amplitude(sources[active[0]['assetId']],center-active[0]['startMs']/1000+active[0]['sourceInMs']/1000,hz) if active else 0
            expected=sum(gain(c,center) for c in active)
        measured=amplitude(output,center,hz)
        if source<.0001:scale=10000/32768;expected=0
        else:scale=source
        measured/=scale
        error=abs(measured-expected)
        assert error<.06,dict(seconds=center,hz=hz,expected=expected,measured=measured,error=error)
        measurements.append(dict(hz=hz,expected=expected,measured=measured,error=error))
    windows.append(dict(seconds=float(center),tones=measurements))
result=dict(seconds=len(output)/48000,maximumGainError=max(t['error'] for w in windows for t in w['tones']),windows=windows)
metrics.write_text(json.dumps(result,indent=2)+'\n',encoding='utf-8')
print('Direct trims and mixed audio passed. Maximum normalized gain error:',result['maximumGainError'])
