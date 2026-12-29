#!/bin/bash
# Power-up safety: rerun programs with every register and X randomised, several seeds (SEEDS="1 2 3")
. "$(dirname "$0")/../lib/common.sh" xprop; . "$VERIF/lib/vsim.sh"; tool verilator
cd "$ROOT/verilator"; need ../sw/bin/test/test_uart.hex; vsim_build obj_dir_xprop --x-assign unique --x-initial unique -DSTOP_COND=0 --assert
SETTLE_NS=${SETTLE_NS:-1000}
tests=${*:-test_uart test_interrupts test_coral_npu}; n=0; p=0; f=""; clean simlog
for t in $tests; do for s in ${SEEDS:-1 2 3 4}; do echo "$t $s"; done; done |
  xargs -P "$JOBS" -L1 sh -c "timeout ${SIM_TIMEOUT:-300} obj_dir_xprop/Vtb_croc_soc +verilator+rand+reset+2 +verilator+error+limit+100000 +verilator+seed+\$1 +binary=../sw/bin/test/\$0.hex > $OUT/\$0.\$1.simlog 2>&1"
# Assertions that fire in the first $SETTLE_NS ns sample flops that have not been reset yet; later ones are real.
grep -v '^#' "$VERIF/xprop_known.txt" | sed 's/ *|.*//' | grep . > "$OUT/known.txt"
late() { grep -vFf "$OUT/known.txt" "$1" | sed -n 's/^\[\([0-9]*\)ns\] %Error.*/\1/p' | awk -v s="$SETTLE_NS" '$1 > s' | wc -l; }
early=$(cat "$OUT"/*.simlog | sed -n 's/^\[\([0-9]*\)ns\] %Error.*/\1/p' | awk -v s="$SETTLE_NS" '$1 <= s' | wc -l)
for l in "$OUT"/*.simlog; do n=$((n+1)); if grep -q 'finished: SUCCESS' "$l" && [ "$(late "$l")" = 0 ]; then p=$((p+1)); else f="$f $(basename "$l" .simlog)"; fi; done
k=$(grep -lFf "$OUT/known.txt" "$OUT"/*.simlog | wc -l)
s=PASS; [ "$k" -gt 0 ] && s=WARN; [ $p = $n ] || s=FAIL
result $s "$p of $n random power-up runs pass${f:+; failing:$f}; $k runs hit an assertion listed in xprop_known.txt" passed=$p total=$n runs_with_known_assertion=$k assertions_during_reset=$early
