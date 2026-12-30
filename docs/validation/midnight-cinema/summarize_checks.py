"""Summarize the full regression run and its focused reruns without hiding failures.

Usage: python summarize_checks.py path-to-run-logs
The full run is retained as evidence; the last recorded result wins for a case.
"""
import hashlib
import json
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

logs = Path(sys.argv[1])
def read_log(name):
    data = (logs / name).read_bytes()
    return data.decode('utf-16' if data.startswith((b'\xff\xfe', b'\xfe\xff')) else 'utf-8-sig')
root = Path(__file__).resolve().parents[3]
cases = {}
sources = [
    'piko-redesign-tests-final.log',
    'piko-redesign-verified.log',
    'piko-redesign-template-tests.log',
    'piko-redesign-state-tests.log',
    'piko-redesign-review-tests.log',
]
pattern = re.compile(r'^\d\d:\d\d \+\d+(?: -\d+)?: .*?/test/([^:]+\.dart): (.*)$')
for name in sources:
    text = read_log(name)
    assert 'All tests passed!' in text or 'Some tests failed.' in text, name
    for line in text.splitlines():
        match = pattern.match(line)
        if not match:
            continue
        file, title = match.groups()
        failed = title.endswith(' [E]')
        title = title.removesuffix(' [E]')
        cases[f'{file}: {title}'] = dict(status='failed' if failed else 'passed', log=name)

failures = [name for name, result in cases.items() if result['status'] != 'passed']
assert len(cases) >= 342, 'The regression log was not parsed completely.'
assert not failures, failures
native = dict(tests=0, failures=0, errors=0, skipped=0)
for path in (root / 'build/app/test-results/testDebugUnitTest').glob('*.xml'):
    suite = ET.parse(path).getroot()
    for key in native:
        native[key] += int(suite.get(key, 0))
assert native['tests'] > 0 and native['failures'] == native['errors'] == 0, native
analysis = read_log('piko-redesign-analysis-review.log')
assert 'No issues found!' in analysis
build = read_log('piko-redesign-build-review.log')
assert 'BUILD SUCCESSFUL' in build
apk = root / 'build/app/outputs/apk/debug/app-debug.apk'
with apk.open('rb') as stream:
    digest = hashlib.sha256()
    for chunk in iter(lambda: stream.read(1024 * 1024), b''):
        digest.update(chunk)
    apk_hash = digest.hexdigest()
result = dict(
    method='Latest result per named case across the full regression run and focused reruns; not a separate single full-suite run.',
    latestFullRun=dict(log=sources[-1], passed='All tests passed!' in read_log(sources[-1])),
    flutterUniqueCases=len(cases), unresolvedFlutterFailures=failures,
    androidJvm=native, staticAnalysis='No issues found', debugBuild='successful',
    apkSha256=apk_hash, cases=dict(sorted(cases.items())),
)
target = Path(__file__).with_name('checks.json')
target.write_text(json.dumps(result, indent=2) + '\n', encoding='utf-8')
print(json.dumps({key: value for key, value in result.items() if key != 'cases'}, indent=2))
