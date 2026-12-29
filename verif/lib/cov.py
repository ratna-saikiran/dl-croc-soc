#!/usr/bin/env python3
"""cov.py <outdir> <dat...>: per-file line/toggle coverage, plus the uncovered lines of our own files."""
import re, sys, collections
out, dats = sys.argv[1], sys.argv[2:]
own = re.compile(r'rtl/user_domain|rtl/user_pkg|sky130/'); gen = 'CoreMiniAxi'
pts = {}
for d in dats:
    for l in open(d, errors='replace'):
        m = re.match(r"C '(.*)' (\d+)$", l)
        if not m: continue
        kv = dict(x.split('\x02', 1) for x in m[1].split('\x01') if '\x02' in x)
        f, page = kv.get('f', ''), kv.get('page', '')
        if '/test/' in f or '/verif/' in f or not f: continue
        kind = 'toggle' if 'toggle' in page else 'line'
        k = (f, kind, kv.get('l'), kv.get('n'), kv.get('o') if kind == 'toggle' else '')
        pts[k] = max(pts.get(k, 0), int(m[2]))
t = collections.defaultdict(lambda: [0, 0])
for (f, kind, *_), c in pts.items():
    for name in (f, '*all', *(['*own'] if own.search(f) and gen not in f else [])):
        t[name, kind][0] += c > 0; t[name, kind][1] += 1
pc = lambda n, k: 100 * t[n, k][0] / t[n, k][1] if t[n, k][1] else 0.0
print(f"{'line%':>7} {'toggle%':>8}  file")
for f in sorted({f for f, _ in t if not f.startswith('*')}, key=lambda f: pc(f, 'line')):
    print(f"{pc(f,'line') if t[f,'line'][1] else float('nan'):7.1f} {pc(f,'toggle'):8.1f}  {f}")
with open(out + '/uncovered_own.txt', 'w') as o:
    for (f, kind, l, *_), c in sorted(pts.items(), key=lambda x: (x[0][0], int(x[0][2] or 0))):
        if kind == 'line' and not c and own.search(f) and gen not in f: print(f'{f}:{l}', file=o)
with open(out + '/cov.env', 'w') as o:
    print(f"own_line={pc('*own','line'):.1f}\nown_toggle={pc('*own','toggle'):.1f}\nall_line={pc('*all','line'):.1f}", file=o)
