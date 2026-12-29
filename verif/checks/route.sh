#!/bin/bash
# Place-and-route health of a finished OR unfinished run: congestion, routing errors by layer and place, antennas, open pins (RUN=)
. "$(dirname "$0")/../lib/common.sh" route; tool python3; . "$VERIF/lib/block.sh"
python3 - "$RUN" "$OUT" "$D" > "$OUT/vals.env" <<'P'
import collections,glob,json,os,re,sys
run,out,d=sys.argv[1:4]; last=lambda n:(sorted(glob.glob(f'{run}/*-{n}*'),key=lambda p:int(os.path.basename(p).split('-')[0])) or [None])[-1]
read=lambda p: open(p,errors='replace').read() if p and os.path.exists(p) else ''
v={}; steps=sorted((int(os.path.basename(p).split('-')[0]),os.path.basename(p)) for p in glob.glob(run+'/[0-9]*-*')); v['last_step']=steps[-1][1] if steps else 'none'
g=last('openroad-globalrouting'); t=read(g and glob.glob(g+'/*.log')[0]); m=re.search(r'^Total +\S+ +\S+ +(\S+)% +(\d+) */ *(\d+) */ *(\d+)',t,re.M); v['route_usage_pct']=m[1] if m else 'n/a'; v['global_route_overflow']=m[4] if m else 'n/a'
r=last('openroad-detailedrouting'); t=read(r and (glob.glob(r+'/*.log') or [None])[0])
it=[int(x) for x in re.findall(r'Completing 100% with (\d+) violations',t)]; v['route_iterations']=len(it); v['routing_errors']=it[-1] if it else 'n/a'; trend=it
if r:
    f=(glob.glob(r+'/*.drc') or sorted(glob.glob(r+'/drt-run-*/*.drc'),key=os.path.getmtime) or [None])[-1]; L=collections.Counter(); K=collections.Counter(); H=collections.Counter()
    for a in re.split(r'(?=violation type:)',read(f))[1:]:
        k=re.search(r'violation type: *(.+)',a)[1].strip(); l=(re.search(r'on Layer (\S+)',a) or [0,'?'])[1]; b=re.search(r'bbox = \(([-\d.]+), *([-\d.]+)\)',a); L[l]+=1; K[k]+=1
        if b: H[(int(float(b[1])//100)*100,int(float(b[2])//100)*100)]+=1
    with open(out+'/hotspots.txt','w') as o:
        print('errors after each iteration:',*trend,file=o); print('by layer:',dict(L.most_common()),file=o); print('by type:',dict(K.most_common()),file=o); print('worst 100x100 um tiles (x,y -> errors):',file=o)
        for k,n in H.most_common(15): print(' ',k,n,file=o)
a=last('openroad-checkantennas'); t=read(a and a+'/reports/antenna_summary.rpt'); v['antenna_violations']=len(re.findall(r'^\W*\d+\.\d+ ',t,re.M)) if a and 'reports' in os.listdir(a) else 'n/a'
met=json.loads(read(run+'/final/metrics.json') or '{}')
if not met:
    for _,s in reversed(steps):
        j=read(f'{run}/{s}/state_out.json')
        if j: met=json.loads(j).get('metrics',{}); break
for k,m in dict(antenna_nets='antenna__violating__nets',disconnected_pins='design__critical_disconnected_pin__count',power_grid_violations='design__power_grid_violation__count',utilization='design__instance__utilization',lvs_errors='design__lvs_error__count').items(): v[k]=met.get(m,'n/a')
v['finished']='yes' if os.path.exists(run+'/final/metrics.json') else 'no'
for k,x in v.items(): print(f"{k}='{x}'")
P
. "$OUT/vals.env"; cat "$OUT/hotspots.txt" 2>/dev/null
[ "$antenna_nets" = n/a ] && antenna_nets=$antenna_violations
s=PASS; for x in "$routing_errors" "$antenna_nets" "$disconnected_pins" "$power_grid_violations"; do case "$x" in 0) ;; n/a) [ $s = PASS ] && s=WARN;; *) s=FAIL;; esac; done
[ $s != FAIL ] && [ "$finished" = no ] && { result BLOCKED "$D: the run has not finished (last step $last_step), nothing wrong so far" $(sed "s/'//g;s/ /_/g" "$OUT/vals.env") run=$RUN; exit 3; }
result $s "$D routing: $routing_errors errors after $route_iterations iterations, $antenna_nets antenna nets, $disconnected_pins open pins (last step $last_step)" $(sed "s/'//g;s/ /_/g" "$OUT/vals.env") hotspots=$OUT/hotspots.txt run=$RUN
