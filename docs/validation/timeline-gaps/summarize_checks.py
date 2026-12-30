"""Record the complete automated run and the exact installed-build candidate."""
import hashlib
import json
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

logs=Path(sys.argv[1])
root=Path(__file__).resolve().parents[3]
def read(name):
    data=(logs/name).read_bytes()
    return data.decode('utf-16' if data.startswith((b'\xff\xfe',b'\xfe\xff')) else 'utf-8-sig')
tests=read('piko-gaps-tests-verified.log')
match=re.search(r'\+(\d+): All tests passed!',tests)
assert match,tests[-1500:]
assert 'No issues found!' in read('piko-gaps-analysis-verified.log')
assert 'BUILD SUCCESSFUL' in read('piko-gaps-build-preview-fix.log')
native={k:0 for k in ['tests','failures','errors','skipped']}
for path in (root/'build/app/test-results/testDebugUnitTest').glob('*.xml'):
    suite=ET.parse(path).getroot()
    for key in native:native[key]+=int(suite.get(key,0))
assert native['tests']>=230 and native['failures']==native['errors']==0
apk=root/'build/app/outputs/apk/debug/app-debug.apk'
digest=hashlib.sha256()
with apk.open('rb') as stream:
    for data in iter(lambda:stream.read(1024*1024),b''):digest.update(data)
result=dict(flutterFullSuitePassed=int(match[1]),androidJvm=native,
    analysis='No issues found',debugBuild='successful',apkSha256=digest.hexdigest(),
    apkBytes=apk.stat().st_size,projectSchema=17,
    logs=['piko-gaps-tests-verified.log','piko-gaps-analysis-verified.log',
          'piko-gaps-build.log','piko-gaps-build-verified.log','piko-gaps-build-preview-fix.log'])
Path(__file__).with_name('checks.json').write_text(json.dumps(result,indent=2)+'\n')
print(json.dumps(result,indent=2))
