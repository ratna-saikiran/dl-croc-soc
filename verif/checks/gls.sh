#!/bin/bash
# Gate-level simulation of a hardened block: RTL, zero-delay netlist, then routed netlist with SDF delays at 3 corners (RUN=)
. "$(dirname "$0")/../lib/common.sh" gls; tool verilator iverilog vvp python3
. "$VERIF/lib/block.sh"
TB=${TB:-$(ls "$BLK"/tb_*.sv | head -1)}; TBTOP=$(basename "$TB" .sv); need "$TB"
SYN=${SYNTH_NL:-$(step yosys-synthesis)/$D.nl.v}; FIN=${FINAL_NL:-$RUN/final/nl/$D.nl.v}; need "$SYN" "$FIN"
V=$SCL/verilog; clean st; clean simlog; clean warn
# the vendor file carries one `resetall/`timescale per cell; unit delays are off for the zero-delay run
verdict() { if grep -q 'DONE .*errors=0 x_samples=0' "$OUT/$1.simlog"; then echo PASS; elif grep -q 'DONE' "$OUT/$1.simlog"; then echo FAIL; else echo ERROR; fi > "$OUT/$1.st"; }
rtl() {
  python3 - "$RJ" > "$OUT/rtl.f" <<'P'
import json,sys
c=json.load(open(sys.argv[1])); l=lambda k: c.get(k) or []
print(*l('VERILOG_FILES'),*['+incdir+'+d for d in l('VERILOG_INCLUDE_DIRS')],*['+define+'+d for d in l('VERILOG_DEFINES')],sep='\n')
P
  verilator -Wno-fatal -Wno-lint -Wno-style --binary -j 2 --timing --top "$TBTOP" --Mdir "$OUT/obj" -f "$OUT/rtl.f" "$TB" > "$OUT/rtl.build" 2>&1 &&
    timeout 300 "$OUT/obj/V$TBTOP" > "$OUT/rtl.simlog" 2>&1; verdict rtl; }
zero() {   # zero <name> <netlist>
  iverilog -g2012 -DFUNCTIONAL -DUNIT_DELAY= ${VCD:+-DVCD=\"$OUT/$1.vcd\"} -s "$TBTOP" -o "$OUT/$1.vvp" "$TB" "$2" $V/primitives.v $V/sky130_fd_sc_hd.v > "$OUT/$1.build" 2>&1 &&
    timeout 600 vvp "$OUT/$1.vvp" > "$OUT/$1.simlog" 2>&1; verdict "$1"; }
sdf() {    # sdf <corner>
  local f=$(ls "$RUN/final/sdf/$1"/*.sdf 2>/dev/null | head -1); [ -n "$f" ] || { echo NOINPUT > "$OUT/sdf_$1.st"; return; }
  iverilog -g2012 -gspecify -ginterconnect -DSDF=\"$f\" -s "$TBTOP" -o "$OUT/sdf_$1.vvp" "$TB" "$FIN" $V/primitives.v $V/sky130_fd_sc_hd.v > "$OUT/sdf_$1.build" 2>&1 &&
    timeout 900 vvp "$OUT/sdf_$1.vvp" -sdf-warn > "$OUT/sdf_$1.simlog" 2>&1; verdict "sdf_$1"
  # expected: iverilog skips TIMINGCHECK, unused header corners, and nets driven by tie cells (no delay to annotate)
  local a=$(grep -E 'SDF (WARNING|ERROR)' "$OUT/sdf_$1.simlog" | grep -vcE 'TIMINGCHECK not supported|Chosen value not defined'); local k=$(grep -cE 'port1 = (LO|HI),' "$OUT/sdf_$1.simlog")
  echo $(( a > k ? a - k : 0 )) > "$OUT/sdf_$1.warn"; }
C=${CORNERS:-min_ff_n40C_1v95 nom_tt_025C_1v80 max_ss_100C_1v60}
rtl & zero synth "$SYN" & zero final "$FIN" & for c in $C; do sdf "$c" & done; wait
s=PASS; txt=""
for x in rtl synth final $(printf 'sdf_%s ' $C); do r=$(cat "$OUT/$x.st" 2>/dev/null || echo ERROR); txt="$txt $x=$r"; [ "$r" = PASS ] || s=FAIL; done
w=$(cat "$OUT"/sdf_*.warn 2>/dev/null | paste -sd+ | bc); [ "$s" = PASS ] && [ "${w:-0}" -gt 0 ] && s=WARN
result $s "$D gate-level simulation:$txt" $txt sdf_not_annotated=${w:-0} setup_hold="not checked here, see sta" run=$RUN
