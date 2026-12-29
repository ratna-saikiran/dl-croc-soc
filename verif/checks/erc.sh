#!/bin/bash
# Electrical rules on the transistors extracted from the layout: floating gates, shorts, leaks, wrong wells (needs lvs; RUN=)
. "$(dirname "$0")/../lib/common.sh" erc; tool cvc_rv; . "$VERIF/lib/block.sh"
SP=${SPICE:-$VERIF/out/lvs/work/$D.spice}; PNL=${PNL:-$RUN/final/pnl/$D.pnl.v}; [ -s "$SP" ] || blocked "run lvs first: it extracts the transistors this check reads"
need "$PNL"; W=$OUT/work; mkdir -p "$W"; rm -f "${OUT:?}/cvc.rpt" "${OUT:?}/cvc.log"
C=$PDK/libs.tech/librelane/cvc
python3 - "$SP" "$W/$D.cdl" "$PNL" "$W/$D.power" "$D" "$VDD" "$GND" "$C/models" "$W/models" <<'P'
import re,sys
sp,cdl,pnl,pw,d,vdd,gnd,mi,mo=sys.argv[1:]
t=re.sub(r'\n\+ ?',' ',open(sp).read()); out=[]; n=0
for l in t.splitlines():
    f=l.split()
    if not f or l[0] in '*C' or f[0].lower().startswith('.option'): continue
    if f[0].startswith('X') and any('sky130_fd_pr__' in x for x in f):
        i=next(k for k,x in enumerate(f) if x.startswith('sky130_fd_pr__')); m=f[i]; p=dict(x.split('=') for x in f[i+1:] if '=' in x); n+=1; g='WL'
        k='M' if 'fet' in m else 'R' if '__res_' in m else 'D' if 'diode' in m else 'C' if '__cap_' in m else 'Q'
        q=' '.join(f'{a.upper()}={p[a]}u' for a in 'wl' if a in p) if k in 'MR' else ''
        out.append(f'{k}{f[0]} {" ".join(f[1:i])} {m} {q}')
    elif l.lower().startswith('.ends'): out.append('.ENDS')
    elif l.lower().startswith('.subckt'): out.append('.SUBCKT '+' '.join(f[1:]))
    elif f[0]!='.end': out.append(l)
open(cdl,'w').write('\n'.join(out)+'\n')
v=open(pnl).read(); v=v[re.search(r'module '+d+r'\b',v).start():]
with open(pw,'w') as o:
    print(f'{vdd} power 1.8\n{gnd} power 0.0\n#define std_input min@{gnd} max@{vdd}',file=o)
    for m in re.finditer(r'^\s*input\s+(\[\d+:\d+\])?\s*(\S+?)\s*;',v,re.M):
        if m[2] not in (vdd,gnd): print(f'{m[2]}{m[1] or ""} input std_input',file=o)
have=open(mi).read(); extra=sorted({x for l in out if l[0] in 'MRDCQ' for x in l.split() if x.startswith('sky130_fd_pr__')}-set(re.findall(r'^\w+ +(sky130_fd_pr__\w+)',have,re.M)))
open(mo,'w').write(have+''.join(('R %s R=l/w*48\n' if '__res_' in x else 'D %s\n' if 'diode' in x else 'MN %s Vth=0.2 Vgs=1.8 Vds=1.8\n' if 'nfet' in x else 'MP %s Vth=-0.2 Vgs=1.8 Vds=1.8\n' if 'pfet' in x else 'C %s\n')%x for x in extra))
print('devices',n,'models added',extra)
P
sed -e "s#^CVC_MODEL_FILE.*#CVC_MODEL_FILE = $W/models#; s#^CVC_TOP .*#CVC_TOP = $D#; s#^CVC_NETLIST.*#CVC_NETLIST = $W/$D.cdl#; s#^CVC_POWER_FILE.*#CVC_POWER_FILE = $W/$D.power#; s#^CVC_REPORT_FILE.*#CVC_REPORT_FILE = $OUT/cvc.rpt#" "$C/cvcrc" > "$W/cvcrc"
( cd "$W" && timeout ${ERC_TIMEOUT:-900} cvc_rv "$W/cvcrc" > "$OUT/cvc.log" 2>&1 < /dev/null )
tot=$(sed -nE 's/^CVC: Total: *([0-9]+).*/\1/p' "$OUT/cvc.log" "$OUT/cvc.rpt" 2>/dev/null | tail -1)
[ -n "$tot" ] || { result FAIL "electrical check stopped, see cvc.log: $(grep -m1 -iE 'error|fatal' "$OUT/cvc.log")"; exit 1; }
k=$(sed -n '/^CVC: Error Counts/,/^CVC: Total/p' "$OUT/cvc.log" | sed -nE 's/^CVC: ([A-Za-z\/ ]+):? +([1-9][0-9]*)$/\1=\2/p' | grep -v Total | tr ' ' '_' | paste -sd, )
s=PASS; [ "$tot" -gt 0 ] && s=FAIL
result $s "$D: $tot electrical errors on the extracted transistors${k:+ ($k)}" errors=$tot report=$OUT/cvc.rpt run=$RUN
