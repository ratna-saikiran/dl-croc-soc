#!/bin/bash
# Logic equivalence: RTL = synthesized netlist = routed netlist, register by register (RUN=<LibreLane run>, args: rtl-synth synth-final)
. "$(dirname "$0")/../lib/common.sh" lec; tool yosys kepler-formal python3
. "$VERIF/lib/block.sh"
SYN=${SYNTH_NL:-$(step yosys-synthesis)/$D.nl.v}; FIN=${FINAL_NL:-$RUN/final/nl/$D.nl.v}; need "$SYN"
rtl_synth() {
  # registers are matched, memories are not: a design with hard macros needs its blocks compared one by one
  [ -z "$MACROS" ] || { echo UNSUPPORTED > "$OUT/rtl-synth.st"; return; }
  # RTL is rebuilt from the exact sources, defines and include dirs the run used. Cells come from the foundry's
  # Verilog models, not from the liberty file synthesis used, so a wrong liberty function shows up too.
  python3 - "$RJ" > "$OUT/rtl.ys" <<'P'
import json,sys
c=json.load(open(sys.argv[1])); l=lambda k: c.get(k) or []
print('read_slang --top', c['DESIGN_NAME'], *l('SLANG_ARGUMENTS'), *['-D'+d for d in l('VERILOG_DEFINES')], *['-I'+d for d in l('VERILOG_INCLUDE_DIRS')], *l('VERILOG_FILES'))
P
  sed -E 's/^( *)pullup +\w* *\((\w+) *\);/\1assign \2 = 1;/; s/^( *)pulldown +\w* *\((\w+) *\);/\1assign \2 = 0;/' $SCL/verilog/sky130_fd_sc_hd.v > "$OUT/cells.v"
  local norm="hierarchy -check -top $D; proc; flatten; setattr -unset init; opt_expr; opt_dff -nodffe -nosdff; memory_map; opt_merge -share_all; opt_clean; simplemap; dfflegalize -cell \$_DFF_P_ x -cell \$_DFF_PP0_ x -cell \$_DFF_PP1_ x; simplemap; opt_merge -share_all; opt_clean; opt_merge -share_all; clean"
  cat > "$OUT/gold.ys" <<Y
script $OUT/rtl.ys
$(echo "$norm" | tr ';' '\n')
write_json $OUT/gold.json
Y
  cat > "$OUT/gate.ys" <<Y
read_verilog $SYN
read_verilog -sv -DFUNCTIONAL -DUNIT_DELAY= $VERIF/lib/udp_formal.v $OUT/cells.v
$(echo "$norm" | tr ';' '\n')
write_json $OUT/gate.json
Y
  cat > "$OUT/miter.ys" <<Y
read_json $OUT/gold_cut.json
read_json $OUT/gate_cut.json
miter -equiv -ignore_gold_x -make_outputs -flatten gold gate miter
hierarchy -top miter
opt -fast
# undef modelling is essential: without it "gold is x" degrades to "gold is 0" and every wrong 1 is excused
sat -enable_undef -set-def-inputs -timeout ${LEC_TIMEOUT:-300} -verify-no-timeout -prove trigger 0 -show-ports miter
Y
  for f in gold.json gate.json gold_cut.json gate_cut.json evert.env miter.log; do rm -f "${OUT:?}/$f"; done; : > "$OUT/rtl-synth.log"; echo ERROR > "$OUT/rtl-synth.st"
  yosys -m slang -q -l "$OUT/gold.log" "$OUT/gold.ys" >/dev/null 2>&1 & yosys -q -l "$OUT/gate.log" "$OUT/gate.ys" >/dev/null 2>&1; wait $!
  python3 "$VERIF/lib/evert.py" "$OUT/gold.json" "$OUT/gate.json" "$D" "$OUT" >> "$OUT/rtl-synth.log" 2>&1 || return
  yosys -l "$OUT/miter.log" "$OUT/miter.ys" > /dev/null 2>&1; cat "$OUT/miter.log" >> "$OUT/rtl-synth.log"
  . "$OUT/evert.env"
  if grep -q 'SAT proof finished - no model found: SUCCESS' "$OUT/miter.log"; then [ "$unmatched" = 0 ] && echo PASS || echo "UNMATCHED_$unmatched"
  elif grep -q 'model found: FAIL' "$OUT/miter.log"; then echo FAIL; fi > "$OUT/rtl-synth.st"; [ -s "$OUT/rtl-synth.st" ] || echo ERROR > "$OUT/rtl-synth.st"; }
synth_final() {
  [ -s "$FIN" ] || { echo NOINPUT > "$OUT/synth-final.st"; return; }
  # fill, tap and decap cells carry no logic and are not in liberty; antenna diodes only load a net
  python3 - "$FIN" "$OUT/final_logic.v" <<'P'
import re,sys
s=open(sys.argv[1]).read(); s,n=re.subn(r'\n\s*sky130_\w+__(fill|decap|tap|diode|lpflow_decap|ef_\w*decap)\w*\s+(\\\S+\s|\w+)\s*\([^;]*\);','',s)
s,m=re.subn(r'\n\s*sky130_ef_sc_hd__decap\w*\s+(\\\S+\s|\w+)\s*(\([^;]*\))?;','',s); open(sys.argv[2],'w').write(s); print('removed',n+m)
P
  ( cd "$OUT" && timeout "${LEC_TIMEOUT:-300}" kepler-formal -verilog "$SYN" "$OUT/final_logic.v" $LIB_TT $SRAM_LIBS > "$OUT/synth-final.log" 2>&1 )
  if grep -q 'No difference was found' "$OUT/synth-final.log"; then echo PASS; elif grep -qi 'difference' "$OUT/synth-final.log"; then echo FAIL; else echo ERROR; fi > "$OUT/synth-final.st"; }
SRAM_LIBS=${SRAM_LIBS:-$(macro_libs nom_tt_025C_1v80)}; P=${*:-rtl-synth synth-final}
for x in $P; do ${x/-/_} & done; wait
s=PASS; txt=""; for x in $P; do r=$(cat "$OUT/$x.st" 2>/dev/null || echo ERROR); txt="$txt $x=$r"; case $r in PASS) ;; UNSUPPORTED|NOINPUT) [ $s = PASS ] && s=BLOCKED;; *) s=FAIL;; esac; done
result $s "$D equivalence:$txt" $txt $(cat "$OUT/evert.env" 2>/dev/null) run=$RUN
