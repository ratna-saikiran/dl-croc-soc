#!/usr/bin/env python3
"""Write one result.json. The exit code follows the status so a script or agent cannot misread it."""
import json, sys, time, os
out, check, status, summary, *kv = sys.argv[1:]
assert status in ('PASS', 'FAIL', 'WARN', 'BLOCKED'), status
def num(v):
    for t in (int, float):
        try: return t(v)
        except ValueError: pass
    return v
r = dict(check=check, status=status, summary=summary, metrics={k: num(v) for k, v in (x.split('=', 1) for x in kv)},
         time=time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()), evidence=out)
json.dump(r, open(os.path.join(out, 'result.json'), 'w'), indent=1)
print(f'[{status}] {check}: {summary}'); [print(f'    {k} = {v}') for k, v in r['metrics'].items()]
sys.exit({'PASS': 0, 'WARN': 0, 'FAIL': 1, 'BLOCKED': 3}[status])
