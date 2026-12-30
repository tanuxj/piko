"""Independently check marker geometry, stationary titles and audio in the motion QA export.

Usage: check_motion.py export.mp4 saved-project.json metrics.json
For capped/VFR exports, append the metrics from check_export_profile.py.
The project snapshot supplies the intended settings; only the generated marker fixture is valid.
"""
import json
from pathlib import Path
import subprocess
import sys

import imageio_ffmpeg
import numpy as np

movie, project_path, metrics_path = map(Path,sys.argv[1:4])
profile = json.loads(Path(sys.argv[4]).read_text()) if len(sys.argv)>4 else None
raw = project_path.read_bytes()
project = json.loads(raw.decode("utf-16" if raw.startswith((b"\xff\xfe",b"\xfe\xff")) else "utf-8-sig"))
joins = {(j["fromClipId"],j["toClipId"]):j["durationMs"] for j in project["transitions"]}
schedule = []
end = 0
for index,clip in enumerate(project["clips"]):
    overlap = joins.get((project["clips"][index-1]["id"],clip["id"]),0) if index else 0
    start = end-overlap
    end = start+clip["sourceOutMs"]-clip["sourceInMs"]
    schedule.append(dict(start=start,end=end,clip=clip))
assert end in [5000,6000], end

def pose(clip, time):
    motion = clip["transform"]["motion"]
    assert motion is not None
    source = time+clip["sourceInMs"]
    t = np.clip((source-motion["sourceInMs"])/(motion["sourceOutMs"]-motion["sourceInMs"]),0,1)
    return {key:motion["start"][key]+(motion["end"][key]-motion["start"][key])*t for key in ["zoom","x","y"]}

frames = imageio_ffmpeg.read_frames(str(movie),pix_fmt="rgb24",
    output_params=['-vsync','0'] if profile else [])
metadata = next(frames)
width,height = (profile['width'],profile['height']) if profile else (1920,1080)
assert tuple(metadata["size"]) == (width,height), metadata
if not profile: assert abs(metadata["fps"]-30) < .1, metadata
scale = width/1920
count = 0
errors = []
sample_offsets = []
title_bounds = {}
selected = []
for index,data in enumerate(frames):
    count += 1
    time = profile['presentationTimesSeconds'][index]*1000 if profile else index/metadata["fps"]*1000
    active = [item for item in schedule if item["start"] <= time < item["end"]]
    assert active, (index,time)
    image = np.frombuffer(data,dtype=np.uint8).reshape(height,width,3)
    if len(active) != 1: # Geometry is ambiguous while two differently placed markers blend.
        continue
    item = active[0]
    ys,xs = np.where(np.all(image > 220,axis=2))
    assert len(xs) > 100, dict(frame=index,seconds=time/1000)
    measured = np.array([xs.min(),ys.min(),xs.max()+1,ys.max()+1],dtype=float)
    # Media3's multi-video aggregator chooses the secondary frame at or after
    # the primary timestamp. Allow that one-source-frame quantization only on
    # the secondary lane; keep a tight spatial tolerance for each candidate.
    offsets = [0,1000/30] if project["transitions"] and schedule.index(item)%2 else [0]
    candidates = []
    for offset in offsets:
        values = pose(item["clip"],time-item["start"]+offset)
        cx,cy = width/2+values["x"]*width/2,height/2+values["y"]*height/2
        expected = np.array([cx-150*scale*values["zoom"],cy-90*scale*values["zoom"],cx+150*scale*values["zoom"],cy+90*scale*values["zoom"]])
        candidates.append((float(abs(measured-expected).max()),offset,expected))
    error,offset,expected = min(candidates,key=lambda item:item[0])
    assert error < 7, dict(frame=index,time=time,measured=measured.tolist(),expected=expected.tolist(),error=error)
    errors.append(error)
    sample_offsets.append(offset)
    title = image[:round(300*scale)]
    ty,tx = np.where((title[:,:,0]>150)&(title[:,:,1]>120)&(title[:,:,2]<160))
    assert len(tx)>100, dict(frame=index,missingTitle=True)
    bounds = [int(tx.min()),int(ty.min()),int(tx.max()+1),int(ty.max()+1)]
    label = item["clip"]["title"]["text"]
    if label not in title_bounds: title_bounds[label] = bounds
    assert max(abs(a-b) for a,b in zip(bounds,title_bounds[label])) <= 1, dict(frame=index,title=bounds,baseline=title_bounds[label])
    if index % 15 == 0:
        selected.append(dict(frame=index,seconds=time/1000,markerBounds=measured.tolist(),expectedBounds=expected.tolist(),
            secondaryFrameOffsetMs=offset,error=error))
assert abs(count-(profile['frameCount'] if profile else end/1000*30)) <= 1, count

samples = subprocess.run([imageio_ffmpeg.get_ffmpeg_exe(),"-v","error","-i",str(movie),"-vn","-ac","2","-ar","48000","-f","f32le","pipe:1"],check=True,capture_output=True).stdout
samples = np.frombuffer(samples,dtype="<f4").reshape(-1,2)[:,0]
assert abs(len(samples)/48000-end/1000)<.12
audio = []
def ramp(t,start,duration,fade_in,fade_out):
    if t<start or t>=start+duration: return 0
    return min(1,(t-start)/fade_in if fade_in else 1,(start+duration-t)/fade_out if fade_out else 1)
for center in [.25,.75,1.5,2.5,3.5,end/1000-.5]:
    data = samples[round((center-.025)*48000):round((center-.025)*48000)+2400]
    times = np.arange(len(data))/48000
    measured = [2*abs(np.mean(data*np.exp(-2j*np.pi*hz*times)))/amplitude for hz,amplitude in [(440,4000/32768*.4),(1760,1000/32768*.4),(2200,1000/32768*.5)]]
    expected = [1,ramp(center,.5,end/1000-.5,.5,1.5),ramp(center,1.25,2,.5,.5)]
    # Both video items contain the same frequency. Its phase can reset at a
    # hard cut or interfere during a dissolve, so a single complex projection
    # cannot identify their separate gains there. Independent music/voice are
    # still checked, and original audio is checked away from those regions.
    active = [item for item in schedule if item['start']/1000 <= center < item['end']/1000]
    boundary = any(abs(center-item['start']/1000)<.025 for item in schedule[1:])
    ambiguous = len(active)>1 or boundary
    checked = list(zip(measured,expected))[1 if ambiguous else 0:]
    error = max(abs(a-b) for a,b in checked)
    assert error<.06, dict(seconds=center,gains=measured,expected=expected,error=error)
    audio.append(dict(seconds=center,gains=measured,expected=expected,error=error,originalToneAmbiguous=ambiguous))

result = dict(width=width,height=height,seconds=metadata["duration"],frames=count,geometryCheckedFrames=len(errors),
    maximumSecondaryFrameOffsetMs=max(sample_offsets),secondaryFrameAdjustments=sum(value>0 for value in sample_offsets),
    maximumGeometryErrorPixels=max(errors),titleBounds=title_bounds,maximumAudioGainError=max(i["error"] for i in audio),
    selectedFrames=selected,audioMeasurements=audio)
metrics_path.write_text(json.dumps(result,indent=2)+"\n",encoding="utf-8")
print(json.dumps(result,indent=2))
