"""Decode real Fade/Slide/Zoom fixture exports, geometry, alpha and independent sound.

Usage: check_overlay_animation.py movie.mp4 saved-project.json metrics.json
Uses the existing blue/green/white-marker video and 880/2640/3300 Hz fixtures.
"""
import json, re, subprocess, sys
from pathlib import Path
import imageio_ffmpeg
import numpy as np

movie,plan,output=map(Path,sys.argv[1:4])
p=json.loads(plan.read_text(encoding='utf-8-sig'));layer=p['overlay'];a=layer['animation']
assets={v['id']:v for v in p['assets']};asset=assets[layer['assetId']]
assert p['originalAudioVolume']==0 and p['frame']=='landscape'
assert layer['x']+layer['width']<.7 and layer['y']+layer['width']*(16/9)/(asset['width']/asset['height'])<.7
joins={v['fromClipId']:v['durationMs']/1000 for v in p['transitions']}
duration=0
for i,c in enumerate(p['clips']):
    duration+=(c['sourceOutMs']-c['sourceInMs'])/1000/c['speed']
    if i:duration-=joins.get(p['clips'][i-1]['id'],0)
start=layer['startMs']/1000;length=min((layer['sourceOutMs']-layer['sourceInMs'])/1000,max(0,duration-start));end=start+length
enter=0 if a['enter']=='none' else a['enterMs']/1000
exit=0 if a['exit']=='none' else a['exitMs']/1000
if enter+exit>length:enter,exit=length*enter/(enter+exit),length*exit/(enter+exit)
def pose(t):
    x,y,w=layer['x'],layer['y'],layer['width'];h=w*(16/9)/(asset['width']/asset['height'])
    if not start<=t<end:return x,y,w,h,0
    effect='none';edge=a['enterEdge'];q=0
    if enter>0 and t<start+enter:effect=a['enter'];q=1-(t-start)/enter
    elif exit>0 and t>=end-exit:effect=a['exit'];edge=a['exitEdge'];q=(t-(end-exit))/exit
    eased=q*q*(3-2*q);alpha=layer['opacity']
    if effect in ['fade','zoom']:alpha*=1-q
    if effect=='zoom':
        scale=1-.8*eased;x+=w*(1-scale)/2;y+=h*(1-scale)/2;w*=scale;h*=scale
    if effect=='slide':
        if edge=='left':x+=(-w-x)*eased
        elif edge=='right':x+=(1-x)*eased
        elif edge=='top':y+=(-h-y)*eased
        else:y+=(1-y)*eased
    return x,y,w,h,alpha

ff=imageio_ffmpeg.get_ffmpeg_exe()
inspection=subprocess.run([ff,'-hide_banner','-i',str(movie),'-map','0:v:0','-vf','showinfo','-fps_mode','passthrough','-f','null','-'],capture_output=True,text=True,check=True).stderr
frames=re.findall(r'n:\s*\d+\s+pts:.*?pts_time:([\d.]+).*?s:(\d+)x(\d+)',inspection)
assert frames
w,h=map(int,frames[0][1:]);assert (w,h)==(1280,720)
times=[float(v[0]) for v in frames];assert all(x<y for x,y in zip(times,times[1:]))
assert times[0]<.08 and abs(duration-times[-1])<.12
assert duration*22<len(times)<=duration*24+1
max_rate=int(max(sum(t0<=t<t0+1 for t in times) for t0 in np.arange(0,duration-1,.05)));assert max_rate<=25
def image(t):
    return np.frombuffer(subprocess.check_output([ff,'-v','error','-ss',str(t),'-i',str(movie),'-frames:v','1','-an','-pix_fmt','rgb24','-f','rawvideo','pipe:1']),dtype=np.uint8).reshape(h,w,3)
def pixel(rgb,x,y):
    x,y=round(x*w),round(y*h);return np.median(rgb[y-2:y+3,x-2:x+3],axis=(0,1))
# Both colors occur in the fixture's fully settled hold (2-3 seconds).
assert start+enter<2.2<2.8<end-exit
colors={}
for name,t in [('blue',2.2),('green',2.8)]:
    rgb=image(t);x,y,pw,ph,alpha=pose(t)
    colors[name]=(pixel(rgb,x+pw*.15,y+ph*.15)-(1-alpha)*pixel(rgb,.9,.9))/alpha

xs=np.arange(2,w,4);ys=np.arange(2,h,4);xx,yy=np.meshgrid(xs+.5,ys+.5)
base_marker=(xx>270/640*w-10)&(xx<370/640*w+10)&(yy>150/360*h-10)&(yy<210/360*h+10)
decoder=subprocess.Popen([ff,'-v','error','-i',str(movie),'-an','-pix_fmt','rgb24','-fps_mode','passthrough','-f','rawvideo','pipe:1'],stdout=subprocess.PIPE,stderr=subprocess.DEVNULL)
errors=[];bounds_errors=[];alpha_checks=[];checks=0
try:
    for t in times:
        raw=bytearray()
        while len(raw)<w*h*3:
            chunk=decoder.stdout.read(w*h*3-len(raw));assert chunk,'Truncated video';raw.extend(chunk)
        rgb=np.frombuffer(raw,dtype=np.uint8).reshape(h,w,3);sample=rgb[2::4,2::4].astype(float)
        background=pixel(rgb,.9,.9);x,y,pw,ph,alpha=pose(t)
        left,top=x*w,y*h;right,bottom=(x+pw)*w,(y+ph)*h
        u=(xx-left)/(pw*w);v=(yy-top)/(ph*h)
        inside=(u>=0)&(u<=1)&(v>=0)&(v<=1)
        marker=(u>=270/640)&(u<=370/640)&(v>=150/360)&(v<=210/360)
        source_ms=layer['sourceInMs']+(t-start)*1000
        color=colors['blue' if source_ms<2000 else 'green']
        expected=np.broadcast_to(background,sample.shape).copy()
        expected[inside]=(1-alpha)*background+alpha*color
        expected[inside&marker]=(1-alpha)*background+alpha*255
        near_edge=(np.abs(xx-left)<6)|(np.abs(xx-right)<6)|(np.abs(yy-top)<6)|(np.abs(yy-bottom)<6)
        marker_edge=(inside&((np.abs(xx-(left+pw*w*270/640))<5)|(np.abs(xx-(left+pw*w*370/640))<5)|
            (np.abs(yy-(top+ph*h*150/360))<5)|(np.abs(yy-(top+ph*h*210/360))<5)))
        valid=~base_marker&~near_edge&~marker_edge
        if abs(t-(start+(2000-layer['sourceInMs'])/1000))<.05:continue
        delta=np.max(np.abs(sample-expected),axis=2)[valid]
        maximum=float(np.max(delta));q99=float(np.percentile(delta,99))
        assert maximum<20 and q99<8,dict(seconds=t,error=maximum,q99=q99,pose=[x,y,pw,ph,alpha])
        errors.append(maximum);checks+=1
        # Track the marker independently, including moving and shrinking frames.
        ml,mr=left+pw*w*270/640,left+pw*w*370/640
        mt,mb=top+ph*h*150/360,top+ph*h*210/360
        if alpha>=.15 and ml>6 and mr<w-6 and mt>6 and mb<h-6:
            mask=np.all(sample-background>alpha*np.array([150,100,120]),axis=2)&~base_marker
            my,mx=np.where(mask);assert len(mx)>0,dict(seconds=t,missingMarker=True)
            actual=[int(xs[mx.min()]),int(ys[my.min()]),int(xs[mx.max()])+1,int(ys[my.max()])+1]
            target=[ml,mt,mr,mb];error=max(abs(v-e) for v,e in zip(actual,target))
            assert error<=8,dict(seconds=t,marker=actual,expected=target,error=error)
            bounds_errors.append(float(error))
            cx,cy=(ml+mr)/2/w,(mt+mb)/2/h
            measured=(pixel(rgb,cx,cy)-background)/(255-background)
            assert max(abs(v-alpha) for v in measured)<.065,dict(seconds=t,alpha=alpha,measured=measured.tolist())
            alpha_checks.append(float(max(abs(v-alpha) for v in measured)))
    assert not decoder.stdout.read(1);assert decoder.wait()==0
finally:
    decoder.stdout.close()
    if decoder.poll() is None:decoder.kill();decoder.wait()
assert checks>len(times)*.9 and len(bounds_errors)>15
audio=np.frombuffer(subprocess.check_output([ff,'-v','error','-i',str(movie),'-vn','-ac','2','-ar','48000','-f','f32le','pipe:1']),dtype='<f4').reshape(-1,2)[:,0]
assert abs(len(audio)/48000-duration)<.12
def duck(t):
    low=10**(-12/20)
    if t<3.3 or t>=5.1:return 1
    if t<3.5:return 1-(1-low)*(t-3.3)/.2
    if t<=4.5:return low
    return low+(1-low)*(t-4.5)/.6
levels=[]
for t in sorted(set([.5,1.2,1.5,1.9,2.3,2.8,3.2,3.7,3.8,4.2,4.8,5.2,round(duration-.3,2)])):
    if t>duration-.1:continue
    signal=audio[round((t-.025)*48000):round((t+.025)*48000)];clock=np.arange(len(signal))/48000
    for hz,gain in [(880,layer['volume'] if start<=t<end else 0),(2640,.2*duck(t)),(3300,.3 if 3.5<=t<4.5 else 0)]:
        observed=float(2*abs(np.sum(signal*np.exp(-2j*np.pi*hz*clock)))/len(signal)/(2000/32768))
        assert abs(observed-gain)<.035,dict(seconds=t,hz=hz,observed=observed,expected=gain)
        levels.append(dict(seconds=t,hz=hz,observed=observed,expected=gain))
result=dict(movie=str(movie),animation=a,dimensions=[w,h],durationSeconds=duration,frames=len(times),
    maximumFramesInSecond=max_rate,checkedFrames=checks,maximumPixelError=max(errors),
    markerChecks=len(bounds_errors),maximumMarkerError=max(bounds_errors),maximumAlphaError=max(alpha_checks),audio=levels)
output.write_text(json.dumps(result,indent=2)+'\n',encoding='utf-8')
print(json.dumps({k:v for k,v in result.items() if k!='audio'},indent=2))
