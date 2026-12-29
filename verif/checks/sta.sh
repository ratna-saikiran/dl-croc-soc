#!/bin/bash
# Sign-off timing: routed netlist + extracted parasitics at 9 corners, run apart from the flow (RUN=, DERATE=0.05 for margin)
. "$(dirname "$0")/../lib/common.sh" sta; tool sta; . "$VERIF/lib/block.sh"
NL=$RUN/final/nl/$D.nl.v; SDC=${SDC:-$RUN/final/sdc/$D.sdc}
[ -s "$NL" ] || blocked "no routed netlist yet in $RUN/final (the layout run has not finished)"; need "$SDC"
clean rpt; clean cor
corner() {  # corner <rc>_<process>_<temp>_<volt>
  local c=$1 rc=${1%%_*} pvt=${1#*_} spef m; spef=$(ls "$RUN/final/spef/$rc"/*.spef 2>/dev/null | head -1); m=$(macro_libs "$c")
  [ -s "$SCL/lib/sky130_fd_sc_hd__$pvt.lib" ] && [ -n "$spef" ] || { echo "MISSING" > "$OUT/$c.cor"; return; }
  { echo "read_liberty $SCL/lib/sky130_fd_sc_hd__$pvt.lib"; for l in $m; do echo "read_liberty $l"; done
  cat <<T
read_verilog $NL
link_design $D
read_sdc $SDC
set_propagated_clock [all_clocks]
read_spef $spef
if {${DERATE:-0} > 0} { set_timing_derate -early [expr 1-${DERATE:-0}]; set_timing_derate -late [expr 1+${DERATE:-0}] }
puts "@setup_ws [worst_slack -max]"
puts "@setup_tns [total_negative_slack -max]"
puts "@hold_ws [worst_slack -min]"
puts "@hold_tns [total_negative_slack -min]"
foreach k {slew capacitance fanout} { puts "@LIST \$k"; report_check_types -max_\$k -violators }
puts "@LIST recovery"; report_check_types -recovery -removal -min_pulse_width -violators
puts "@LIST annotation"; report_parasitic_annotation -report_unannotated
puts "@LIST paths"
report_checks -path_delay max -group_count 3 -format full_clock_expanded -fields {slew cap fanout}
report_checks -path_delay min -group_count 3 -format full_clock_expanded -fields {slew cap fanout}
puts "@END"
T
  } > "$OUT/$c.tcl"; sta -no_splash -exit "$OUT/$c.tcl" > "$OUT/$c.rpt" 2>&1; grep -q '^@END' "$OUT/$c.rpt" && echo OK > "$OUT/$c.cor" || echo ERROR > "$OUT/$c.cor"; }
C=${CORNERS:-$(for r in min nom max; do for p in ss_100C_1v60 tt_025C_1v80 ff_n40C_1v95; do echo ${r}_$p; done; done)}
export -f corner macro_libs; export OUT RUN D SCL NL SDC VERIF DERATE
echo $C | tr ' ' '\n' | xargs -P "$JOBS" -I{} bash -c 'corner {}'
python3 - "$NL" "$OUT" "$RUN" $C > "$OUT/vals.env" <<'P'
import collections,json,os,re,sys
nl=open(sys.argv.pop(1)).read(); use=collections.Counter(); pin={}
norm=lambda n: n.strip().replace(' ','').lstrip('\\')
for m in re.finditer(r'^ *sky130_\w+ +(\\\S+|\w+) *\((.*?)\);',nl,re.M|re.S):
    for p,n in re.findall(r'\.(\w+)\s*\(([^()]*)\)',m[2]): use[norm(n)]+=1; pin[norm(m[1])+'/'+p]=norm(n)
def loads(d):
    d=norm(d); return use[pin[d]]-1 if d in pin else use[d]
out,run,cs=sys.argv[1],sys.argv[2],sys.argv[3:]; W={'setup':(1e9,''),'hold':(1e9,'')}; tab=[]; bad=[]; mx=dict(slew=0,capacitance=0,fanout=0,recovery=0); un=0
for c in cs:
    if open(f'{out}/{c}.cor').read().strip()!='OK': bad.append(c); continue
    t=open(f'{out}/{c}.rpt').read(); v=dict(re.findall(r'^@(\w+_\w+) (\S+)',t,re.M))
    for k in W:
        x=float(v[k+'_ws']); W[k]=min(W[k],(x,c))
    n={}
    for k in mx:
        b=re.split(r'^@',t.split('@LIST '+k+'\n')[1],flags=re.M)[0]; n[k]=len(re.findall(r'\(VIOLATED\)|VIOL',b)); mx[k]=max(mx[k],n[k])
    # drivers without parasitics matter only when they drive something
    u=sum(loads(x.strip())>0 for x in re.split(r'^@',t.split('@LIST annotation\n')[1],flags=re.M)[0].splitlines() if x.startswith(' ')); un=max(un,u)
    tab.append((c,v['setup_ws'],v['setup_tns'],v['hold_ws'],v['hold_tns'],n['slew'],n['capacitance'],n['fanout'],n['recovery'],u))
with open(out+'/table.txt','w') as f:
    f.write('%-20s %9s %9s %9s %9s %6s %6s %7s %9s %11s\n'%('corner','setup_ws','setup_tns','hold_ws','hold_tns','slew','cap','fanout','recovery','unannotated'))
    for r in tab: f.write('%-20s %9.3f %9.3f %9.3f %9.3f %6d %6d %7d %9d %11d\n'%(r[0],*map(float,r[1:5]),*r[5:]))
macros=json.load(open(os.environ['RJ'])).get('MACROS') or {}; one=[n for n,m in macros.items() if len({f for v in (m.get('lib') or {}).values() for f in (v if isinstance(v,list) else [v])})<3]
print(f"sw={W['setup'][0]:.3f}; sc={W['setup'][1]}; hw={W['hold'][0]:.3f}; hc={W['hold'][1]}; slew={mx['slew']}; cap={mx['capacitance']}; fan={mx['fanout']}; rec={mx['recovery']}; un={un}; bad=\"{' '.join(bad)}\"; one=\"{','.join(one)}\"")
P
. "$OUT/vals.env"; cat "$OUT/table.txt"
s=PASS; [ $((slew+cap+un)) -gt 0 ] && s=WARN; [ -n "$one" ] && s=WARN
awk "BEGIN{exit !($sw<0||$hw<0)}" && s=FAIL; [ "$rec" -gt 0 ] && s=FAIL; [ -n "$bad" ] && s=FAIL
result $s "$D: worst setup slack $sw ns ($sc), worst hold $hw ns ($hc); $slew slew and $cap load limits broken in the worst corner${bad:+; corners not run: $bad}" setup_ws=$sw hold_ws=$hw max_slew_violations=$slew max_cap_violations=$cap max_fanout_violations=$fan recovery_or_pulse_violations=$rec unannotated_nets=$un derate=${DERATE:-0} macros_without_3_corners="${one:-none}" table=$OUT/table.txt run=$RUN
