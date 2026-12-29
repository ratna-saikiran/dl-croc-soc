#!/bin/bash
# Layout versus schematic: netlist extracted from the final GDS must equal the routed netlist, down to pins (RUN=)
. "$(dirname "$0")/../lib/common.sh" lvs; tool magic netgen; . "$VERIF/lib/block.sh"
GDS=${GDS:-$RUN/final/gds/$D.gds}; PNL=${PNL:-$RUN/final/pnl/$D.pnl.v}; [ -s "$GDS" ] || blocked "no GDS yet in $RUN/final (layout run not finished)"; need "$PNL"
W=$OUT/work; mkdir -p "$W"; rm -f "${W:?}/$D.spice" "${OUT:?}/lvs.rpt" "${OUT:?}/lvs.json"; find "${W:?}" -name '*.ext' -delete
# transistor level by default; macros listed in the run are compared as black boxes because the flow treats them so
MAC=$MACROS
cat > "$W/ext.tcl" <<T
crashbackups disable
locking disable
drc off
gds noduplicates true
gds read $GDS
foreach c {$MAC} { load \$c; property LEFview true }
load $D -dereference
cd $W
extract do local
extract no capacitance
extract no coupling
extract no resistance
extract no adjust
extract unique notopports
extract
ext2spice lvs
ext2spice -o $W/$D.spice $D.ext
quit -noprompt
T
magic -dnull -noconsole -rcfile $PDK/libs.tech/magic/sky130A.magicrc "$W/ext.tcl" > "$OUT/extract.log" 2>&1 < /dev/null
[ -s "$W/$D.spice" ] || { result FAIL "extraction produced no netlist, see extract.log"; exit 1; }
{ echo "set a [readnet spice $W/$D.spice]"; echo "set b [readnet verilog /dev/null]"
  for f in $SCL/spice/*.spice; do echo "readnet spice $f \$b"; done
  echo "readnet verilog $PNL \$b"; echo "lvs \"\$a $D\" \"\$b $D\" $PDK/libs.tech/netgen/sky130A_setup.tcl $OUT/lvs.rpt -blackbox -json"; echo quit; } > "$W/lvs.tcl"
( cd "$W" && netgen -batch source "$W/lvs.tcl" > "$OUT/netgen.log" 2>&1 < /dev/null )
dev=$(grep -cE '^X.* sky130_fd_pr__' "$W/$D.spice"); ill=$(grep -ci 'illegal overlap' "$OUT/extract.log"); prop=$(grep -c 'property errors were found' "$OUT/lvs.rpt" 2>/dev/null)
if grep -q '^Final result: *Circuits match uniquely' "$OUT/lvs.rpt" || { grep -q 'Circuits match uniquely' "$OUT/lvs.rpt" && ! grep -qE 'do not match|mismatch|Mismatch' "$OUT/lvs.rpt" ; }; then s=PASS; txt="layout and netlist match"; else s=FAIL; txt="layout and netlist differ: $(grep -m1 -E 'Final result|do not match|failed pin' "$OUT/lvs.rpt" 2>/dev/null)"; fi
grep -qE 'failed pin matching|Top level cell failed' "$OUT/lvs.rpt" && { s=FAIL; txt="layout and netlist differ (a wrong connection usually shows as failed pin matching)"; }
[ "$ill" -gt 0 ] && s=FAIL; [ "$prop" -gt 0 ] && [ $s = PASS ] && s=WARN
result $s "$D: $txt" transistors_extracted=$dev illegal_overlaps=$ill property_errors=$prop black_boxes="${MAC:-none}" report=$OUT/lvs.rpt run=$RUN
