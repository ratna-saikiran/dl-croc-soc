#!/bin/bash
# Power with real switching activity from gate-level simulation, then IR drop and electromigration on the power grid (RUN=)
. "$(dirname "$0")/../lib/common.sh" power; tool sta openroad iverilog; . "$VERIF/lib/block.sh"; clean rpt
ODB=$RUN/final/odb/$D.odb; NL=$RUN/final/nl/$D.nl.v; [ -s "$ODB" ] || blocked "no routed layout yet in $RUN/final"
TB=${TB:-$(ls "$BLK"/tb_*.sv 2>/dev/null | head -1)}; C=${CORNER:-nom_tt_025C_1v80}; pvt=${C#*_}; V=${pvt##*_}; V=${V/v/.}
need "$RUN/final/spef/nom/$D.nom.spef"; act="set_power_activity -global -activity 0.1"; how="assumed 10% switching"
if [ -n "$TB" ]; then
  iverilog -g2012 -DFUNCTIONAL -DUNIT_DELAY= -DVCD=\"$OUT/act.vcd\" -s "$(basename "$TB" .sv)" -o "$OUT/act.vvp" "$TB" "$NL" $SCL/verilog/primitives.v $SCL/verilog/sky130_fd_sc_hd.v > "$OUT/act.build" 2>&1
  timeout 600 vvp "$OUT/act.vvp" > "$OUT/act.log" 2>&1; grep -q 'errors=0' "$OUT/act.log" && { act="read_vcd -scope $(basename "$TB" .sv)/dut $OUT/act.vcd"; how="simulated workload"; }
fi
cat > "$OUT/p.tcl" <<T
read_liberty $SCL/lib/sky130_fd_sc_hd__$pvt.lib
$(for l in $(macro_libs "$C"); do echo "read_liberty $l"; done)
read_db $ODB
read_sdc $RUN/final/sdc/$D.sdc
read_spef $RUN/final/spef/nom/$D.nom.spef
$act
puts "@ACTIVITY"
report_activity_annotation
puts "@POWER"
report_power -digits 6
foreach {n v} {$VDD $V $GND 0} {
  puts "@GRID \$n"
  set_pdnsim_net_voltage -net \$n -voltage \$v
  check_power_grid -net \$n
  analyze_power_grid -net \$n -voltage_file $OUT/\$n.volt.rpt -enable_em -em_outfile $OUT/\$n.em.rpt
}
puts "@END"
T
openroad -exit -no_splash "$OUT/p.tcl" > "$OUT/p.log" 2>&1; rm -f "${OUT:?}/act.vcd"
grep -q '^@END' "$OUT/p.log" || { result FAIL "power analysis stopped: $(grep -m1 -E 'ERROR|Error' "$OUT/p.log")"; exit 1; }
python3 - "$OUT" "$VDD" "$GND" "$V" "$SCL/techlef/sky130_fd_sc_hd__nom.tlef" "$(cfg PDN_RAIL_WIDTH)" "$(cfg PDN_VWIDTH)" "$(cfg PDN_HWIDTH)" > "$OUT/vals.env" <<'P'
import re,sys
out,vdd,gnd,v,tlef,rail,vw,hw=sys.argv[1:]; wid={'met1':float(rail or .48),'met4':float(vw or 1.6),'met5':float(hw or 1.6)}; t=open(out+'/p.log').read(); tot=re.search(r'^Total +(\S+) +(\S+) +(\S+) +(\S+)',t.split('@POWER')[1],re.M)
print(f'dyn_mw={(float(tot[1])+float(tot[2]))*1e3:.3f}; leak_uw={float(tot[3])*1e6:.3f}; total_mw={float(tot[4])*1e3:.3f}')
drop=0; conn=1
for n in (vdd,gnd):
    s=t.split('@GRID '+n)[1].split('\n@')[0]; drop+=float(re.search(r'Worstcase IR drop: *(\S+)',s)[1]); conn&='All shapes on net '+n+' are connected' in s
an=re.search(r'^vcd +(\d+)',t,re.M); un=re.search(r'^unannotated +(\d+)',t,re.M)
# electromigration: worst segment current over the average-current limit in the foundry tech LEF. Wires use the strap
# width of this run, vias are counted as a single cut, so the ratio is on the safe side
lef=open(tlef).read(); lim={m[1]:float(m[2]) for m in re.finditer(r'^LAYER (\w+)\n(?:(?!^END).*\n)*? *DCCURRENTDENSITY AVERAGE ([\d.]+)',lef,re.M)}
order=['met1','via','met2','via2','met3','via3','met4','via4','met5']; em=0; where='none'
for n in (vdd,gnd):
    for l in open(f'{out}/{n}.em.rpt').read().splitlines()[1:]:
        f=l.split(','); a,b,i=f[0],f[3],abs(float(f[6]))*1e3
        if a==b: cap=lim[a]*wid.get(a,0.14 if a in('met1','met2') else 0.3)
        else:
            x,y=sorted((order.index(a),order.index(b))); cap=min(lim[v] for v in order[x+1:y:2] if v.startswith('via')) if y>x+1 else min(lim.get(v,9) for v in (a,b) if v.startswith('via'))
        if i/cap>em: em=i/cap; where=f'{n}:{a}@{f[1]}/{f[2]}'
print(f'drop_mv={drop*1e3:.3f}; drop_pct={100*drop/float(v):.3f}; conn={conn}; em_pct={em*100:.3f}; em_at={where}; ann={an[1] if an else 0}; unann={un[1] if un else 0}')
P
. "$OUT/vals.env"; lim=${IR_LIMIT_PCT:-5}
s=PASS; [ "$how" = "simulated workload" ] || s=WARN; awk "BEGIN{exit !($drop_pct>$lim)}" && s=FAIL; awk "BEGIN{exit !($em_pct>100)}" && s=FAIL; [ "$conn" = 1 ] || s=FAIL
result $s "$D: $total_mw mW with $how, worst supply loss $drop_mv mV ($drop_pct% of $V V, limit $lim%)" total_mw=$total_mw dynamic_mw=$dyn_mw leakage_uw=$leak_uw ir_drop_mv=$drop_mv ir_drop_pct=$drop_pct grid_connected=$conn electromigration_pct_of_limit=$em_pct electromigration_worst=$em_at pins_with_activity=$ann pins_without_activity=$unann run=$RUN
