"""Generate a measurable white marker and tones. --seed creates a NEW emulator QA project.

No microphone or user media is used. Existing QA targets are never overwritten.
"""
import argparse
import datetime
import json
import math
from pathlib import Path
import struct
import subprocess
import wave

import imageio_ffmpeg

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("directory", type=Path)
parser.add_argument("--seed", action="store_true")
args = parser.parse_args()
args.directory.mkdir(parents=True, exist_ok=True)

def tone(name, seconds, hz, amplitude):
    target = args.directory/name
    with wave.open(str(target), "wb") as output:
        output.setnchannels(2); output.setsampwidth(2); output.setframerate(48000)
        output.writeframes(b"".join(struct.pack("<hh",value,value) for index in range(seconds*48000)
            for value in [round(amplitude*math.sin(2*math.pi*hz*index/48000))]))
    return target

audio = tone("piko-motion-source.wav",4,440,4000)
movie = args.directory/"piko-motion-marker.mp4"
subprocess.run([imageio_ffmpeg.get_ffmpeg_exe(),"-hide_banner","-loglevel","error",
    "-f","lavfi","-i","color=c=0x203040:s=640x360:r=30:d=4,drawbox=x=270:y=150:w=100:h=60:color=white:t=fill",
    "-i",str(audio),"-t","4","-c:v","libx264","-pix_fmt","yuv420p","-color_primaries","bt709",
    "-color_trc","bt709","-colorspace","bt709","-c:a","aac","-b:a","128k","-movflags","+faststart","-y",str(movie)],check=True)
tone("piko-motion-music.wav",8,1760,1000)
tone("piko-motion-voice.wav",3,2200,1000)
print("Generated",movie,flush=True)
if not args.seed:
    raise SystemExit(0)

adb = [r"C:\tools\android-sdk\platform-tools\adb.exe","-s","emulator-5554"]
def run(*items):
    return subprocess.run(adb+list(items),check=True,capture_output=True,text=True).stdout

identity = "motion-qa-20261223"
relative = f"app_flutter/piko/projects/{identity}"
private = f"/data/user/0/app.piko.piko/{relative}"
if subprocess.run(adb+["shell","run-as","app.piko.piko","ls",relative],capture_output=True).returncode == 0:
    raise SystemExit("QA target exists; refusing to overwrite.")
run("shell","am","force-stop","app.piko.piko")
now = datetime.datetime.now(datetime.timezone.utc).isoformat()
assets = []
for name,duration,kind in [("marker",4000,"video"),("music",8000,"audio"),("voice",3000,"audio")]:
    filename = f"piko-motion-{name}.{'mp4' if kind=='video' else 'wav'}"
    assets.append(dict(id=name,name=filename,path=f"{private}/media/{filename}",durationMs=duration,
        width=640 if kind=="video" else 0,height=360 if kind=="video" else 0,kind=kind,thumbnailPath=None))
motion = dict(sourceInMs=1000,sourceOutMs=3000,
    start=dict(zoom=1.2,x=-.2,y=0.0),end=dict(zoom=1.75,x=.2,y=0.0))
clips = [dict(id=name,assetId="marker",sourceInMs=500,sourceOutMs=3500,
    transform=dict(rotation=0,zoom=1.0 if index==0 else 1.2,x=0.0 if index==0 else -.2,y=0.0,
        left=0.0,right=0.0,top=0.0,bottom=0.0,flipHorizontal=False,motion=None if index==0 else motion),
    color=dict(exposure=0.0,contrast=0.0,saturation=0.0,warmth=0.0),
    title=dict(text="MOVE" if index==0 else "AGAIN",sourceInMs=500,sourceOutMs=3500,
        size=54.0,x=0.0,y=-.7,color="yellow",bold=True,background=True)) for index,name in enumerate(["first","second"])]
project = dict(schemaVersion=8,id=identity,name="Piko Motion QA",frame="landscape",createdAt=now,updatedAt=now,
    assets=assets,clips=clips,transitions=[],originalAudioVolume=.4,
    audio=dict(assetId="music",sourceInMs=500,sourceOutMs=8000,startMs=500,volume=.4,fadeInMs=500,fadeOutMs=1500),
    voice=dict(assetId="voice",sourceInMs=250,sourceOutMs=2250,startMs=1250,volume=.5,fadeInMs=500,fadeOutMs=500))
host = args.directory/"piko-motion-project.json"
host.write_text(json.dumps(project),encoding="utf-8")
run("shell","run-as","app.piko.piko","mkdir","-p",f"{relative}/media")
for asset in assets:
    name = asset["name"]
    run("push",str(args.directory/name),f"/data/local/tmp/{name}")
    run("shell","run-as","app.piko.piko","cp",f"/data/local/tmp/{name}",f"{relative}/media/{name}")
run("push",str(host),"/data/local/tmp/piko-motion-project.json")
run("shell","run-as","app.piko.piko","cp","/data/local/tmp/piko-motion-project.json",f"{relative}/project.json")
print("Created new QA project",identity,flush=True)
