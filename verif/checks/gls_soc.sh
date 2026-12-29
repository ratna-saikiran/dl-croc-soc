#!/bin/bash
# Gate-level simulation of the whole SoC: real programs on the synthesized netlist, zero delay (needs synth; args: test names)
. "$(dirname "$0")/../lib/common.sh" gls_soc; . "$VERIF/lib/vsim.sh"; tool verilator
NL=${SOC_NL:-$VERIF/out/synth/croc_soc.nl.v}; need "$NL"
tests=${*:-helloworld test_coral_npu}; O=$OUT/obj
if [ ! -x "$O/Vtb_croc_soc" ] || [ "$NL" -nt "$O/Vtb_croc_soc" ]; then
  # the netlist has no parameters, and the vendor cell models use pullup/pulldown and tables Verilator cannot take
  sed -E 's/^( *)pullup +\w* *\((\w+) *\);/\1assign \2 = 1;/; s/^( *)pulldown +\w* *\((\w+) *\);/\1assign \2 = 0;/' $SCL/verilog/sky130_fd_sc_hd.v > "$OUT/cells.v"
  python3 - "$ROOT/rtl/test/tb_croc_soc.sv" "$OUT/tb_gls.sv" <<'P'
import re,sys
s=open(sys.argv[1]).read(); s,n=re.subn(r'croc_soc #\(\s*\.GpioCount\s*\(\s*GpioCount\s*\)\s*\)\s*i_croc_soc','croc_soc i_croc_soc',s)
assert n==1,'testbench instance not found'; open(sys.argv[2],'w').write(s)
P
  sed -E 's/parameter VERBOSE = 1/parameter VERBOSE = 0/' $SRAM/verilog/sky130_sram_1kbyte_1rw1r_32x256_8.v $SRAM/verilog/sky130_sram_2kbyte_1rw1r_32x512_8.v > "$OUT/sram.v"
  cd "$ROOT/verilator"; need croc_rtl.f
  # packages and testbench helpers only: any design file left out must come from the netlist
  grep -E '^\+incdir|^\+define|_pkg\.sv|rtl/riscv-dbg/tb|clk_rst_gen|croc_vip' croc_rtl.f | grep -v tb_croc_soc > "$OUT/tb.f"
  verilator -Wno-fatal -Wno-lint -Wno-style -Wno-BLKANDNBLK --binary -j "$JOBS" --timing --timescale 1ns/1ps --output-split 20000 -CFLAGS -O1 \
    -DFUNCTIONAL -DUNIT_DELAY= --top tb_croc_soc --Mdir "$O" -f "$OUT/tb.f" "$OUT/tb_gls.sv" "$VERIF/lib/udp_formal.v" "$OUT/cells.v" "$OUT/sram.v" "$NL" > "$OUT/build.log" 2>&1
  [ -x "$O/Vtb_croc_soc" ] || { result FAIL "gate-level model did not build, see build.log"; exit 1; }
fi
cd "$ROOT/verilator"; clean simlog
bin() { ls "../sw/bin/$1.hex" "../sw/bin/test/$1.hex" 2>/dev/null | head -1; }
for t in $tests; do echo "$t $(bin "$t")"; done | xargs -P "$JOBS" -L1 sh -c 'timeout ${GLS_TIMEOUT:-1500} "$1/Vtb_croc_soc" +binary=$3 > "$0/$2.simlog" 2>&1' "$OUT" "$O"
p=0; f=""; n=0
for t in $tests; do n=$((n+1)); if grep -q 'finished: SUCCESS' "$OUT/$t.simlog"; then p=$((p+1)); else f="$f $t"; fi; done
s=PASS; [ $p = $n ] || s=FAIL
result $s "$p of $n programs pass on the gate netlist${f:+; failing:$f}" passed=$p total=$n netlist=$NL
