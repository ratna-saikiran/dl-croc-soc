#!/bin/bash
# Manufacturing test: are there scan flops, and what share of stuck-at faults could a scan test catch? (RUN= or NL= TOP=)
. "$(dirname "$0")/../lib/common.sh" dft; tool yosys g++
if [ -n "${NL:-}" ]; then D=${TOP:?give TOP=<module>}; else . "$VERIF/lib/block.sh"; NL=${SYNTH_NL:-$(step yosys-synthesis)/$D.nl.v}; fi; need "$NL"
yosys -q -p "read_liberty -lib $LIB_TT; read_verilog $NL; hierarchy -check -top $D; flatten; clean; write_json $OUT/nl.json" > "$OUT/yosys.log" 2>&1 || { result FAIL "netlist did not load, see yosys.log"; exit 1; }
v=$(python3 "$VERIF/lib/faultsim.py" "$OUT/nl.json" "$D" "$LIB_TT" "$OUT" "${PATTERNS:-65536}" 2> "$OUT/faultsim.err") || { result FAIL "fault simulation stopped: $(tail -1 "$OUT/faultsim.err")"; exit 1; }
eval "$v"; s=PASS; txt="$scan of $flops flops are scan flops"
[ "$scan" -lt "$flops" ] && { s=WARN; txt="$txt, so a chip made from this netlist cannot be scan tested"; }
awk "BEGIN{exit !($test<${DFT_MIN:-95})}" && s=FAIL
result $s "$D: $txt; with full scan $test% of testable stuck-at faults are reachable" flops=$flops scan_flops=$scan faults=$faults random_pattern_coverage=$random coverage_with_atpg=$atpg test_coverage=$test redundant=$redundant undecided=$openf not_counted_clock_reset_pins=$clkrst leftovers=$OUT/leftover_faults.txt
