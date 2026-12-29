#!/usr/bin/env python3
import json, glob, sys
rs = [json.load(open(f)) for f in glob.glob(sys.argv[1] + '/*/result.json')]
order = {'FAIL': 0, 'BLOCKED': 1, 'WARN': 2, 'PASS': 3}
for r in sorted(rs, key=lambda r: (order[r['status']], r['check'])):
    print(f"{r['status']:8} {r['check']:14} {r['time']}  {r['summary']}")
print({s: sum(r['status'] == s for r in rs) for s in order})
