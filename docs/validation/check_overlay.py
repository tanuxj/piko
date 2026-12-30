"""Verify actual PiP fixture exports, bounds, timing, opacity and independent audio.

Usage: check_overlay.py export.mp4 saved-project.json metrics.json [source|24]
Uses only the existing local 880/2640/3300 Hz QA fixture material.
"""
import json, re, subprocess, sys
from pathlib import Path
import imageio_ffmpeg
import numpy as np

movie, plan, output = map(Path, sys.argv[1:4])
cap = sys.argv[4] if len(sys.argv)>4 else '24'
p = json.loads(plan.read_text(encoding='utf-8-sig'))
layer = p['overlay']; assert layer and p['originalAudioVolume']==0
animation = layer.get('animation', {})
assert all(animation.get(v, 'none') == 'none' or animation.get(v+'Ms', 0) == 0 for v in ['enter', 'exit']), 'Use check_overlay_animation.py for active animation.'
assets={a['id']:a for a in p['assets']}
joins={t['fromClipId']:t['durationMs']/1000 for t in p['transitions']}
duration=0
for i,c in enumerate(p['clips']):
    duration+=(c['sourceOutMs']-c['sourceInMs'])/1000/c['speed']
    if i: duration-=joins.get(p['clips'][i-1]['id'],0)
ff=imageio_ffmpeg.get_ffmpeg_exe()
inspection=subprocess.run([ff,'-hide_banner','-i',str(movie),'-map','0:v:0','-vf','showinfo',
    '-fps_mode','passthrough','-f','null','-'],capture_output=True,text=True,check=True).stderr
frames=re.findall(r'n:\s*\d+\s+pts:.*?pts_time:([\d.]+).*?s:(\d+)x(\d+)',inspection)
assert frames
w,h=map(int,frames[0][1:]); times=[float(t) for t,_,_ in frames]
assert (w,h)==((1920,1080) if cap=='source' else (1280,720))
assert all(a<b for a,b in zip(times,times[1:]))
assert abs(duration-times[-1])<.12 and times[0]<.08
assert duration*22<len(times)<=duration*(31 if cap=='source' else int(cap))+1
maximum_rate=int(max(sum(t0<=t<t0+1 for t in times) for t0 in np.arange(0,duration-1,.05)))
assert maximum_rate<=(31 if cap=='source' else int(cap)+1)
def image(t):
    raw=subprocess.check_output([ff,'-v','error','-ss',str(t),'-i',str(movie),'-frames:v','1',
      '-an','-pix_fmt','rgb24','-f','rawvideo','pipe:1'])
    return np.frombuffer(raw,dtype=np.uint8).reshape(h,w,3)
def pixel(rgb,x,y):
    x,y=round(x*w),round(y*h)
    return np.median(rgb[max(0,y-3):y+4,max(0,x-3):x+4],axis=(0,1)).tolist()
source=assets[layer['assetId']]
height=layer['width']*(w/h)/(source['width']/source['height'])
inside=(layer['x']+layer['width']*.15,layer['y']+height*.15)
reference=image(.5); active=image(1.3); after=image(4.3)
before_pixel=pixel(reference,*inside); active_pixel=pixel(active,*inside); after_pixel=pixel(after,*inside)
assert before_pixel[1]>before_pixel[2]+30,before_pixel
assert active_pixel[1]<before_pixel[1]-8 and active_pixel[2]>before_pixel[2]+4,active_pixel
assert after_pixel[1]>after_pixel[2]+30,after_pixel
# At 1.3 seconds base is green, overlay blue. Find the exact composited rectangle.
mask=(active[:,:,2].astype(float)>reference[:,:,2].astype(float)+4)&(active[:,:,1].astype(float)<reference[:,:,1].astype(float)-8)
ys,xs=np.where(mask)
assert len(xs)>w*h*.01
actual=[int(xs.min()),int(ys.min()),int(xs.max()+1),int(ys.max()+1)]
expected=[round(layer['x']*w),round(layer['y']*h),round((layer['x']+layer['width'])*w),round((layer['y']+height)*h)]
assert max(abs(a-b) for a,b in zip(actual,expected))<=4,(actual,expected)
outside=pixel(active,.85,.15);assert outside[1]>outside[2]+30,outside
marker=np.array(pixel(active,layer['x']+layer['width']/2,layer['y']+height/2))/255
base=np.array(before_pixel)/255
# Measure the SDK SDR blend using the fixture's white marker.
alpha_estimates=((marker-base)/(1-base)).tolist()
assert max(abs(v-layer['opacity']) for v in alpha_estimates)<.04,alpha_estimates
# Decode three tiny crops from every frame to verify the complete placement window.
ix,iy=round(inside[0]*w)-4,round(inside[1]*h)-4
ox,oy=round(.85*w)-4,round(.15*h)-4
mx,my=round((layer['x']+layer['width']/2)*w)-4,round((layer['y']+height/2)*h)-4
filters=f'[0:v]split=3[a][b][c];[a]crop=8:8:{ix}:{iy}[i];[b]crop=8:8:{ox}:{oy}[o];[c]crop=8:8:{mx}:{my}[m];[i][o][m]hstack=inputs=3'
raw=subprocess.check_output([ff,'-v','error','-i',str(movie),'-an','-filter_complex',filters,
    '-pix_fmt','rgb24','-fps_mode','passthrough','-f','rawvideo','pipe:1'])
crops=np.frombuffer(raw,dtype=np.uint8).reshape(-1,8,24,3)
assert len(crops)==len(times)
green=np.array(pixel(active,.85,.15));alpha=layer['opacity']
blue=(np.array(active_pixel)-(1-alpha)*green)/alpha
frame_errors=[]
start=layer['startMs']/1000;end=min(duration,start+(layer['sourceOutMs']-layer['sourceInMs'])/1000)
source_change=start+2-layer['sourceInMs']/1000
for t,crop in zip(times,crops):
    if min(abs(t-start),abs(t-end),abs(t-source_change))<.05:continue
    current=np.median(crop[:,:8],axis=(0,1));background=np.median(crop[:,8:16],axis=(0,1))
    gain=alpha if start<=t<end else 0
    foreground=blue if t<source_change else green
    expected_pixel=gain*foreground+(1-gain)*background
    error=float(np.max(np.abs(current-expected_pixel)))
    assert error<7,dict(seconds=t,pixel=current.tolist(),expected=expected_pixel.tolist(),error=error)
    marker_current=np.median(crop[:,16:],axis=(0,1))
    marker_expected=gain*255+(1-gain)*background
    marker_error=float(np.max(np.abs(marker_current-marker_expected)))
    assert marker_error<7,dict(seconds=t,marker=marker_current.tolist(),expected=marker_expected.tolist())
    frame_errors.append(max(error,marker_error))
assert len(frame_errors)>len(times)*.9


audio=np.frombuffer(subprocess.check_output([ff,'-v','error','-i',str(movie),'-vn','-ac','2','-ar','48000','-f','f32le','pipe:1']),dtype='<f4').reshape(-1,2)[:,0]
assert abs(len(audio)/48000-duration)<.12
def duck(t):
    low=10**(-12/20)
    if t<3.3 or t>=5.1:return 1
    if t<3.5:return 1-(1-low)*(t-3.3)/.2
    if t<=4.5:return low
    return low+(1-low)*(t-4.5)/.6
windows=[]
for t in sorted(set([.5,1.3,2.7,3.7,4.3,4.8,5.2,round(duration-.3,2)])):
    if t>duration-.1:continue
    signal=audio[round((t-.025)*48000):round((t+.025)*48000)]
    clock=np.arange(len(signal))/48000
    gains=[]
    for hz,expected_gain in [(880,layer['volume'] if 1<=t<4 else 0),
      (2640,.2*duck(t)),(3300,.3 if 3.5<=t<4.5 else 0)]:
        amplitude=2*abs(np.sum(signal*np.exp(-2j*np.pi*hz*clock)))/len(signal)
        gain=float(amplitude/(2000/32768))
        assert abs(gain-expected_gain)<.035,dict(seconds=t,hz=hz,gain=gain,expected=expected_gain)
        gains.append(dict(hz=hz,gain=gain,expected=expected_gain))
    windows.append(dict(seconds=t,tones=gains))
result=dict(movie=str(movie),dimensions=[w,h],durationSeconds=duration,frames=len(times),lastVideoTimestamp=times[-1],maximumFramesInSecond=maximum_rate,
  rectangle=actual,expectedRectangle=expected,before=before_pixel,active=active_pixel,after=after_pixel,alphaEstimates=alpha_estimates,checkedVideoFrames=len(frame_errors),maximumPixelError=max(frame_errors),audio=windows)
output.write_text(json.dumps(result,indent=2)+'\n',encoding='utf-8')
print(json.dumps(result,indent=2))
