"""Check raw 720x1600 emulator captures of the owned PiP fixture.

Usage: check_overlay_preview.py validation-directory saved-project.json
Requires overlay-before/preview/after/backward.png with positioning guides hidden.
"""
import json, sys
from pathlib import Path
import numpy as np
from PIL import Image

root, plan = map(Path, sys.argv[1:3])
p = json.loads(plan.read_text(encoding='utf-8-sig'))
layer = p['overlay']; asset = next(a for a in p['assets'] if a['id']==layer['assetId'])
images = {name: np.asarray(Image.open(root/f'overlay-{name}.png').convert('RGB'))[201:606]
          for name in ['before','preview','after','backward']}
before, active = images['before'], images['preview']
mask = np.max(np.abs(active.astype(int)-before.astype(int)),axis=2)>5
ys,xs = np.where(mask); assert len(xs)>1000
actual = [int(xs.min()),int(ys.min()),int(xs.max()+1),int(ys.max()+1)]
height = layer['width']*(16/9)/(asset['width']/asset['height'])
expected = [round(layer['x']*720),round(layer['y']*405),round((layer['x']+layer['width'])*720),round((layer['y']+height)*405)]
assert max(abs(a-b) for a,b in zip(actual,expected))<=3,(actual,expected)
repeat = int(np.max(np.abs(active.astype(int)-images['backward'].astype(int))))
after = int(np.max(np.abs(before.astype(int)-images['after'].astype(int))))
assert repeat<=3 and after<=3,(repeat,after)
# The fixture has a white marker at its center. Estimate the SDK SDR alpha blend.
x = round((layer['x']+layer['width']/2)*720)
y = round((layer['y']+height/2)*405)
base = np.median(before[y-2:y+3,x-2:x+3],axis=(0,1))/255
marker = np.median(active[y-2:y+3,x-2:x+3],axis=(0,1))/255
estimates = ((marker-base)/(1-base)).tolist()
assert max(abs(v-layer['opacity']) for v in estimates)<.04,estimates
result = dict(bounds=actual,expectedBounds=expected,forwardBackwardMaxDifference=repeat,
              outsidePlacementMaxDifference=after,alphaEstimates=estimates,requestedAlpha=layer['opacity'])
(root/'overlay-preview-metrics.json').write_text(json.dumps(result,indent=2)+'\n',encoding='utf-8')
print(json.dumps(result,indent=2))
