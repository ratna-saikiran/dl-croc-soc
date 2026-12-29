#!/usr/bin/env python3
"""band_check.py <after_grt.guide> <config.json>: met5 global-route guides that overlap a met5 ROUTING_OBSTRUCTIONS band"""
import json,sys,collections
g,cfg=sys.argv[1:3]; c=json.load(open(cfg))
B=[tuple(float(v)*1000 for v in o.split()[1:]) for o in c['ROUTING_OBSTRUCTIONS'] if o.split()[0]=='met5']
hits=[]; n5=0; net=None; nets=collections.Counter()
for l in open(g):
    f=l.split()
    if len(f)==1 and f[0] not in '()': net=f[0]; continue
    if len(f)==5 and f[4]=='met5':
        n5+=1; x0,y0,x1,y1=map(float,f[:4])
        for b in B:
            # strict overlap (touching edges is not a crossing)
            if x0<b[2] and x1>b[0] and y0<b[3] and y1>b[1]: hits.append((net,x0/1000,y0/1000,x1/1000,y1/1000)); nets[net]+=1; break
print(f'bands {len(B)}, met5 guide boxes {n5}, boxes overlapping a band {len(hits)}, nets {len(nets)}')
for h in hits[:20]: print('  ',h)
