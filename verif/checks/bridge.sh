#!/bin/bash
# Bridge under random traffic: bursts, all sizes, wait states and errors that no program on the NPU can produce; adds to coverage
. "$(dirname "$0")/../lib/common.sh" bridge; tool verilator python3
B=$VERIF/blocks/bridge; R=$ROOT/rtl; W=$OUT/work; mkdir -p "$W"; clean dat simlog
python3 "$VERIF/formal/bridge/gen_stub.py" "$R/user_domain/coral/CoreMiniAxi_small.sv" npu_model.svh > "$W/npu_model.sv"
cd "$ROOT/verilator"   # same relative file names as the chip-level coverage, so the two merge
r=../rtl; verilator -Wno-fatal -Wno-lint -Wno-style --binary -j "$JOBS" --timing --assert --coverage-line --coverage-toggle --top tb_bridge --Mdir "$W/obj" \
  -I$r/obi/include -I$r/common_cells/include -I"$B" $r/common_cells/cf_math_pkg.sv $r/obi/obi_pkg.sv $r/croc_pkg.sv \
  "$W/npu_model.sv" ${BRIDGE_RTL:-$r/user_domain/coral/coral_npu_obi.sv} "$B/tb_bridge.sv" > "$OUT/build.log" 2>&1 || { result FAIL "testbench did not build, see build.log"; exit 1; }
seq 1 "${SEEDS:-4}" | xargs -P "$JOBS" -I{} sh -c "timeout ${SIM_TIMEOUT:-300} $W/obj/Vtb_bridge +verilator+seed+{} +verilator+coverage+file+$OUT/s{}.dat +n=${N:-1500} > $OUT/s{}.simlog 2>&1"
n=$(cat "$OUT"/s*.simlog | grep -c '^DONE'); ok=$(cat "$OUT"/s*.simlog | grep -c '^DONE.* errors=0$')
t=$(cat "$OUT"/s*.simlog | sed -n 's/^DONE writes=\([0-9]*\) reads=\([0-9]*\).*cpu=\([0-9]*\).*/\1 \2 \3/p' | awk '{a+=$1+$2;b+=$3}END{print a+0" NPU and "b+0" CPU transactions"}')
s=PASS; [ "$ok" = "${SEEDS:-4}" ] || s=FAIL
result $s "$ok of ${SEEDS:-4} random runs clean, $t" passed=$ok total=${SEEDS:-4}
