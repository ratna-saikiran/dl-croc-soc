#!/bin/bash
# Tape-out audit: every required check has a fresh result, and nothing failing, blocked or missing is hidden (CHIP=1 for the full chip)
. "$(dirname "$0")/../lib/common.sh" signoff; . "$VERIF/lib/block.sh"
eval "$(python3 - "${VERIF_OUT:-$VERIF/out}" "$RUN" "$ROOT" "$OUT/audit.txt" "$D" <<'P'
import calendar,glob,json,os,sys,time
out,run,root,rep,d=sys.argv[1:]
stages=[('RTL',['lint','sim','bridge','xprop','coverage','cdc','formal','mutation']),('Synthesis',['synth','cellmodels','lec','sdc','dft','gls_soc']),('Layout timing and power',['route','sta','gls','power']),('Physical',['drc','lvs','antenna','erc','density','gds']),('Checks of the checks',['selftest'])]
newest=lambda pats: max([os.path.getmtime(f) for p in pats for f in glob.glob(root+'/'+p,recursive=True)] or [0])
rtl=newest(['rtl/**/*.sv','rtl/**/*.svh']); lay=max([os.path.getmtime(f) for f in glob.glob(run+'/final/gds/*.gds')] or [0]); n=dict(PASS=0,WARN=0,FAIL=0,BLOCKED=0,MISSING=0,STALE=0,OTHER=0)
with open(rep,'w') as o:
    for s,cs in stages:
        print('\n'+s,file=o)
        for c in cs:
            try: r=json.load(open(f'{out}/{c}/result.json'))
            except Exception: n['MISSING']+=1; print(f'  MISSING  {c}',file=o); continue
            t=calendar.timegm(time.strptime(r['time'],'%Y-%m-%dT%H:%M:%SZ')); m=r['metrics']; st=r['status']
            if s in ('RTL','Synthesis') and t<rtl and c not in ('cellmodels',): st='STALE'
            if s in ('Layout timing and power','Physical'):
                if t<lay: st='STALE'
                elif d not in r['summary']: st='OTHER'
            n[st]+=1; print(f"  {st:8} {c:11} {r['summary']}",file=o)
print('; '.join(f'{k}={v}' for k,v in n.items()))
P
)"; cat "$OUT/audit.txt"
s=PASS; [ $WARN -gt 0 ] && s=WARN; [ $BLOCKED -gt 0 ] && s=BLOCKED; [ $((FAIL+MISSING+STALE+OTHER)) -gt 0 ] && s=FAIL
result $s "$D: $PASS pass, $WARN with warnings a person must accept, $FAIL fail, $BLOCKED blocked, $MISSING not run, $STALE older than the design, $OTHER for another design" audit=$OUT/audit.txt run=$RUN
