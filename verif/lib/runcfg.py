#!/usr/bin/env python3
"""runcfg.py <run>/resolved.json <repo root> <out.json>: copy a run's configuration with its file paths made valid here.
A LibreLane run stores absolute paths as its own container saw them; the repository may now be mounted elsewhere."""
import json, os, sys
src, root, dst = sys.argv[1:]; t = open(src).read(); c = json.loads(t); old = None
for p in c.get('VERILOG_FILES') or []:
    if os.path.exists(p): continue
    q = p.strip('/').split('/')
    for i in range(1, len(q)):
        if os.path.exists(os.path.join(root, *q[i:])): old = '/' + '/'.join(q[:i]); break
    if old: break
if old: t = t.replace('"' + old + '/', '"' + root.rstrip('/') + '/')
open(dst, 'w').write(t)
if old: print(f'note: paths moved from {old} to {root}')
