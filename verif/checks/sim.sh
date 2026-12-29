#!/bin/bash
# RTL regression: every sw/test program on the whole SoC in Verilator, in parallel; args: test names
. "$(dirname "$0")/../lib/common.sh" sim; . "$VERIF/lib/vsim.sh"; tool verilator bender riscv64-unknown-elf-gcc
cd "$ROOT/sw"; : > "$OUT/sw.log"
# rebuild the NPU programs when their sources are here; without them the headers in lib/inc are used as they are
[ ! -f npu/build.sh ] || bash npu/build.sh >> "$OUT/sw.log" 2>&1 || { result FAIL "the NPU programs did not build, see sw.log"; exit 1; }
make -k all >> "$OUT/sw.log" 2>&1 || { result FAIL "the test programs did not build, see sw.log"; exit 1; }
cd "$ROOT/verilator"; vsim_build obj_dir_rtl --trace --trace-structs
tests=$(tests_or_all "$@"); clean simlog
printf '%s\n' $tests | xargs -P "$JOBS" -I{} sh -c "timeout ${SIM_TIMEOUT:-300} obj_dir_rtl/Vtb_croc_soc +binary=../sw/bin/test/{}.hex > $OUT/{}.simlog 2>&1"
p=0; f=""; n=0
for t in $tests; do n=$((n+1)); if grep -q 'finished: SUCCESS' "$OUT/$t.simlog"; then p=$((p+1)); else f="$f $t"; fi; done
s=PASS; miss=""
[ $# -gt 0 ] || [ ! -f "$ROOT/rtl/user_domain/coral/coral_npu_obi.sv" ] || [ -f "$ROOT/sw/test/test_coral_npu.c" ] || { s=WARN; miss="; NPU NOT TESTED, sw/test/test_coral_npu.c is missing"; }
[ $p = $n ] && [ $n -gt 0 ] || s=FAIL
result $s "$p of $n programs pass$miss${f:+; failing:$f}; skipped: $(skips)" passed=$p total=$n
