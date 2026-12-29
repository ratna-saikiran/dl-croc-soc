#!/bin/bash
# Code coverage: line and toggle coverage of our own RTL over the regression, with the unhit lines listed
. "$(dirname "$0")/../lib/common.sh" coverage; . "$VERIF/lib/vsim.sh"; tool verilator verilator_coverage
cd "$ROOT/verilator"; need ../sw/bin/test/test_uart.hex; vsim_build obj_dir_cov --coverage-line --coverage-toggle
tests=$(tests_or_all "$@"); clean dat simlog
printf '%s\n' $tests | xargs -P "$JOBS" -I{} sh -c "timeout ${SIM_TIMEOUT:-300} obj_dir_cov/Vtb_croc_soc +verilator+coverage+file+$OUT/{}.dat +binary=../sw/bin/test/{}.hex > $OUT/{}.simlog 2>&1"
ls "$OUT"/*.dat >/dev/null 2>&1 || { result FAIL "no coverage data written"; exit 1; }
# the random bridge test covers bursts and stalls no program can cause; use its data when it is as new as the design
B=$(find "$VERIF/out/bridge" -maxdepth 1 -name 's*.dat' -newer "$ROOT/rtl/user_domain/coral/coral_npu_obi.sv" 2>/dev/null)
python3 "$VERIF/lib/cov.py" "$OUT" "$OUT"/*.dat $B > "$OUT/table.txt"; cat "$OUT/table.txt"
. "$OUT/cov.env"
s=PASS; python3 -c "import sys;sys.exit(not($own_line>=${COV_MIN:-90}))" || s=WARN
result $s "our own RTL: $own_line% lines, $own_toggle% toggles hit (goal ${COV_MIN:-90}% lines)$([ -n "$B" ] && echo ", with the bridge test" || echo ", bridge test not run")" own_line_pct=$own_line own_toggle_pct=$own_toggle soc_line_pct=$all_line
