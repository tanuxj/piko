"""Compare native cached source peaks with independently decoded WAV/AAC fixtures.

Usage: check_waveform_cache.py fixture-directory metrics.json [--reuse previous.json]
--reuse also requires the cache entries' filesystem modification times to be unchanged.
"""
import argparse,json,struct,subprocess,wave
from pathlib import Path
import imageio_ffmpeg
import numpy as np

parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('directory',type=Path);parser.add_argument('metrics',type=Path)
parser.add_argument('--reuse',type=Path)
args=parser.parse_args()
adb=[r'C:\tools\android-sdk\platform-tools\adb.exe','-s','emulator-5554']
def run(*items):return subprocess.check_output(adb+list(items))
names=run('shell','run-as','app.piko.piko','ls','cache/piko-waveforms').decode().split()
previous=json.loads(args.reuse.read_text()) if args.reuse else None
result={}
for name in names:
    if not name.endswith('.peaks'):continue
    path='cache/piko-waveforms/'+name
    blob=run('shell','run-as','app.piko.piko','cat',path)
    assert struct.unpack_from('>I',blob)[0]==0x50494b31
    length=struct.unpack_from('>H',blob,4)[0];offset=6+length
    source=blob[6:offset].decode('utf-8')
    filename=source.rsplit('/',1)[-1]
    if filename not in ['piko-waveform-steps.wav','piko-waveform-voice.m4a']:continue
    size,modified,fallback,duration,bin_us,count=struct.unpack_from('>qqqqqi',blob,offset)
    peaks=np.frombuffer(blob,dtype='>f4',offset=offset+44).astype(float)
    assert len(peaks)==count and 0<count<=60000 and np.all(np.isfinite(peaks))
    assert np.all((peaks>=0)&(peaks<=1))
    host=args.directory/filename
    if filename.endswith('.wav'):
        with wave.open(str(host),'rb') as audio:
            rate=audio.getframerate();channels=audio.getnchannels()
            samples=np.frombuffer(audio.readframes(audio.getnframes()),dtype='<i2').reshape(-1,channels).astype(float)/32768
        expected=np.array([np.max(np.abs(samples[i*bin_us*rate//1000000:min(len(samples),(i+1)*bin_us*rate//1000000)]),initial=0) for i in range(count)])
        error=float(np.max(np.abs(peaks-expected)))
        assert error<.002,dict(source=source,error=error)
        comparison='all PCM bins, max across channels'
    else:
        decoded=subprocess.check_output([imageio_ffmpeg.get_ffmpeg_exe(),'-v','error','-i',str(host),
            '-ac','2','-ar','48000','-f','f32le','pipe:1'])
        samples=np.frombuffer(decoded,dtype='<f4').reshape(-1,2)
        expected=np.array([np.max(np.abs(samples[i*bin_us*48000//1000000:min(len(samples),(i+1)*bin_us*48000//1000000)]),initial=0) for i in range(count)])
        # AAC decoder priming can move a step by one packet. Compare the stable
        # interiors of each half-second section, independently of that edge.
        errors=[]
        for section in range(16):
            first=int((section*.5+.08)*1e6/bin_us);last=int((section*.5+.42)*1e6/bin_us)
            errors.append(abs(float(np.median(peaks[first:last]))-float(np.median(expected[first:last]))))
        error=max(errors);assert error<.02,dict(source=source,error=error)
        comparison='AAC stable-section medians; packet-edge tolerance'
    cache_modified=run('shell','run-as','app.piko.piko','stat','-c','%y',path).decode().strip()
    result[filename]=dict(cacheFile=name,cacheModified=cache_modified,sourceModifiedMs=modified,
        sourceSizeBytes=size,fallbackDurationUs=fallback,durationUs=duration,binUs=bin_us,bins=count,
        maximumPeak=float(peaks.max()),maximumReferenceError=error,comparison=comparison)
    if previous:
        assert previous[filename]['cacheModified']==cache_modified,(filename,'cache rewritten')
assert len(result)==2,result
args.metrics.write_text(json.dumps(result,indent=2)+'\n',encoding='utf-8')
print(json.dumps(result,indent=2))
