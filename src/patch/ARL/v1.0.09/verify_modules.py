#!/usr/bin/env python3
from pathlib import Path
import json, subprocess, sys
if len(sys.argv) not in (2, 3) or (len(sys.argv) == 3 and sys.argv[2] not in ('9296', '96712')):
    raise SystemExit('Usage: python3 verify_modules.py BUILD_SOURCE [9296|96712]')
root=Path(sys.argv[1]).resolve()
manifest = 'expected_modules_96712.json' if sys.argv[2:] == ['96712'] else 'expected_modules.json'
expected=json.loads((Path(__file__).resolve().parent/manifest).read_text())
results=[]
for item in expected:
    filename=item['filename'].removesuffix('.zst')
    matches=list(root.rglob(filename)) + list(root.rglob(item['filename']))
    if len(matches) != 1:
        results.append({'module':item['name'],'ok':False,'error':f'module count: {len(matches)}'})
        continue
    actual={key:subprocess.check_output(['modinfo','-F',key,str(matches[0])],text=True).strip() for key in ['version','srcversion','vermagic']}
    ok=all(actual[key]==item[key] for key in actual)
    results.append({'module':item['name'],'ok':ok,'actual':actual})
print(json.dumps(results,indent=2))
raise SystemExit(0 if all(item['ok'] for item in results) else 1)
