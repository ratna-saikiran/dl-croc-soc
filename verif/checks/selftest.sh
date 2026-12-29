#!/bin/bash
# Tests the checks themselves: plants one fault in front of each and demands that the check reports FAIL (args: case names)
. "$(dirname "$0")/../lib/common.sh" selftest; . "$VERIF/lib/block.sh"; tool klayout magic yosys python3
T=$OUT/t; mkdir -p "$T"; SYN=$(step yosys-synthesis)/$D.nl.v; V=$VERIF/checks; clean txt; clean res
swap() { python3 - "$1" "$2" "$3" <<'P'
import re,sys
s=open(sys.argv[1]).read(); k=sys.argv[3]; r={'and2':'or2','nand2':'nor2','nor2':'nand2'}
if k.isdigit():                                  # turn one gate into a different one
    m=list(re.finditer(r'sky130_fd_sc_hd__(and2|nand2|nor2)_\d',s)); m=m[int(k)*len(m)//100]; s=s[:m.start()]+'sky130_fd_sc_hd__'+r[m[1]]+'_1'+s[m.end():]
else:                                            # swap the nets on two pins of one a21oi cell
    m=list(re.finditer(r'sky130_fd_sc_hd__a21oi_\d [^;]*;',s))[40]; b=re.sub(r'\.A1\((.*?)\)(.*?)\.B1\((.*?)\)',r'.A1(\3)\2.B1(\1)',m[0],flags=re.S); assert b!=m[0]; s=s[:m.start()]+b+s[m.end():]
open(sys.argv[2],'w').write(s)
P
}
gdsedit() { cat > "$T/$1.py" <<P
import pya
l=pya.Layout(); l.read("$RUN/final/gds/$D.gds"); c=l.cell("$D")
$2
l.write("$T/$1.gds")
P
klayout -b -r "$T/$1.py" > "$T/$1.log" 2>&1; }
run() { VERIF_OUT=$T/$1; export VERIF_OUT; shift; env "$@" > /dev/null 2>&1; }   # run <case> [VAR=x...] bash check.sh args
expect() { python3 -c "
import json,sys
try: r=json.load(open('$T/$1/$2/result.json'))
except Exception: r={'status':'NO RESULT','summary':''}
ok=r['status']=='FAIL' and '${3:-}' in json.dumps(r); print(('caught ' if ok else 'MISSED '), '$1:', r['summary'][:150])" > "$OUT/$1.res"; }
c_lec_gate_low()  { swap "$SYN" "$T/l1.v" 10; run lec_gate_low  SYNTH_NL=$T/l1.v bash $V/lec.sh rtl-synth; expect lec_gate_low lec rtl-synth=FAIL; }
c_lec_gate_mid()  { swap "$SYN" "$T/l2.v" 50; run lec_gate_mid  SYNTH_NL=$T/l2.v bash $V/lec.sh rtl-synth; expect lec_gate_mid lec rtl-synth=FAIL; }
c_lec_final()     { swap "$RUN/final/nl/$D.nl.v" "$T/l3.v" 80; run lec_final FINAL_NL=$T/l3.v bash $V/lec.sh synth-final; expect lec_final lec synth-final=FAIL; }
c_gls_gate()      { swap "$SYN" "$T/g.v" 50; run gls_gate SYNTH_NL=$T/g.v CORNERS=nom_tt_025C_1v80 bash $V/gls.sh; expect gls_gate gls synth=FAIL; }
c_sdc_no_clock()  { grep -v create_clock "$BLK/$D.sdc" > "$T/noclk.sdc"; run sdc_no_clock SDC=$T/noclk.sdc bash $V/sdc.sh block; expect sdc_no_clock sdc; }
c_sta_fast()      { sed 's/-period 50.0000/-period 4.0/' "$RUN/final/sdc/$D.sdc" > "$T/fast.sdc"; run sta_fast SDC=$T/fast.sdc CORNERS=max_ss_100C_1v60 bash $V/sta.sh; expect sta_fast sta; }
c_power_drop()    { run power_drop IR_LIMIT_PCT=0.001 bash $V/power.sh; expect power_drop power; }
c_drc_sliver()    { gdsedit sliver 'c.shapes(l.layer(68,20)).insert(pya.Box(100000,-3000,103000,-2940))'; run drc_sliver GDS=$T/sliver.gds TOP=$D bash $V/drc.sh
                    expect drc_sliver drc; grep -q 'KLayout 0\|Magic 0' "$OUT/drc_sliver.res" && sed -i 's/caught/MISSED by one tool/' "$OUT/drc_sliver.res"; }
c_lvs_pins()      { swap "$RUN/final/pnl/$D.pnl.v" "$T/lvs.v" pins; run lvs_pins PNL=$T/lvs.v bash $V/lvs.sh; expect lvs_pins lvs; }
c_erc_gate()      { python3 - "$VERIF/out/lvs/work/$D.spice" "$T/erc.spice" "$D" <<'P'
import re,sys
s=open(sys.argv[1]).read(); i=s.index('.subckt '+sys.argv[3]+' '); m=list(re.finditer(r'^X\S+ .*sky130_fd_sc_hd__inv_\d\b.*$',s[i:],re.M))[5]; f=m[0].split(); c=f[-1]
p=re.search(r'\.subckt '+c+r' (.*)',s)[1].split(); f[1+p.index('A')]='floating_net'; s=s[:i+m.start()]+' '.join(f)+s[i+m.end():]; open(sys.argv[2],'w').write(s)
P
                    run erc_gate SPICE=$T/erc.spice bash $V/erc.sh; expect erc_gate erc; }
c_gds_two_tops()  { gdsedit twotop 'l.create_cell("stray").shapes(l.layer(68,20)).insert(pya.Box(0,0,1000,1000))'; run gds_two_tops GDS=$T/twotop.gds bash $V/gds.sh; expect gds_two_tops gds; }
c_gds_moved()     { gdsedit moved 'c.shapes(l.layer(69,20)).insert(pya.Box(50000,50000,51000,51000))'; run gds_moved GDS=$T/moved.gds bash $V/gds.sh; expect gds_moved gds differ; }
c_route_errors()  { local r=$T/fakerun; rm -rf "${T:?}/fakerun"; mkdir -p "$r/1-openroad-detailedrouting"; cp "$RUN/resolved.json" "$r/"; echo 'Completing 100% with 37 violations.' > "$r/1-openroad-detailedrouting/x.log"
                    printf 'violation type: Short\n\tsrcs: net:a net:b\n\tbbox = (10.1, 20.2) - (10.3, 20.4) on Layer met3\n' > "$r/1-openroad-detailedrouting/x.drc"; run route_errors RUN=$r bash $V/route.sh; expect route_errors route 37; }
c_antenna_wire()  { python3 - "$RUN/final/gds/$D.gds" "$T" <<'P'
import sys
open(sys.argv[2]+'/ant.py','w').write(f'''
import pya
l=pya.Layout(); l.read("{sys.argv[1]}"); g=l.cell("sky130_fd_sc_hd__inv_1"); keep=l.create_cell("anttest"); keep.insert(pya.CellInstArray(g.cell_index(),pya.Trans(0,0)))
t=[s.text for s in g.shapes(l.layer(67,5)).each() if s.is_text() and s.text.string=="A"][0]
x,y=t.x,t.y
keep.shapes(l.layer(67,44)).insert(pya.Box(x-85,y-85,x+85,y+85)); keep.shapes(l.layer(68,20)).insert(pya.Box(x-200,y-160,x+200,y+160)); keep.shapes(l.layer(68,20)).insert(pya.Box(x-900000,y-160,x+160,y+160))
for c in [c for c in l.top_cells() if c.name!="anttest"]: l.prune_cell(c.cell_index(),-1)
l.write("{sys.argv[2]}/ant.gds")
''')
P
                    klayout -b -r "$T/ant.py" > "$T/ant.log" 2>&1; run antenna_wire D_TOP=anttest GDS=$T/ant.gds bash $V/antenna.sh; expect antenna_wire antenna; }
plant() { sed "$3" "$ROOT/rtl/user_domain/coral/coral_npu_obi.sv" > "$T/$1.sv"; cmp -s "$T/$1.sv" "$ROOT/rtl/user_domain/coral/coral_npu_obi.sv" && return; run "$1" BRIDGE_RTL=$T/$1.sv SEEDS=2 JOBS=2 SIM_TIMEOUT=60 bash $V/bridge.sh; expect "$1" bridge "$2"; }
c_bridge_swallow() { plant bridge_swallow "random runs clean" 's/(b_q == B_IDLE) \&\& !m_aw_valid/(b_q == B_IDLE)/'; }
c_bridge_lane()    { plant bridge_lane "random runs clean" "s/b_lane_end = {b_addr_q\[3\], 1'b1}/b_lane_end = b_addr_q[3:2]/"; }
c_bridge_error()   { plant bridge_error "random runs clean" "s/if (mgr_rsp_i.r.err) b_err_q <= 1'b1;//"; }
ALL=$(declare -F | sed -n 's/^declare -f c_//p'); export -f $(declare -F | awk '{print $3}'); export ROOT T OUT SYN RUN D V BLK VERIF SCL PDK
printf '%s\n' ${*:-$ALL} | xargs -P "$JOBS" -I{} bash -c 'c_{}'
cat "$OUT"/*.res; n=$(cat "$OUT"/*.res | wc -l); c=$(grep -c '^caught' <(cat "$OUT"/*.res)); s=PASS; [ "$c" = "$n" ] || s=FAIL
result $s "$c of $n planted faults were caught by the check that should catch them" caught=$c planted=$n
