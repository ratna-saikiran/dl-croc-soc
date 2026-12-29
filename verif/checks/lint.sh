#!/bin/bash
# RTL lint: Verilator + slang on the whole SoC; only findings in our own files can fail it
. "$(dirname "$0")/../lib/common.sh" lint; tool verilator slang
. "$VERIF/lib/flist.sh"
OWN='rtl/user_domain|rtl/user_pkg|sky130/|verif/'; GEN='CoreMiniAxi_small'
BB="$SRAM/verilog/sky130_sram_1kbyte_1rw1r_32x256_8.v $SRAM/verilog/sky130_sram_2kbyte_1rw1r_32x512_8.v $SCL/verilog/sky130_fd_sc_hd__blackbox.v"
( verilator --lint-only --timing -Wall -Wno-fatal -Wno-DECLFILENAME --top $SOC_TOP $SOC_DEFS $SOC_FILES $BB > "$OUT/verilator.log" 2>&1 ) &
( slang --top $SOC_TOP $SOC_DEFS --ignore-unknown-modules -Wextra -Wno-unused $SOC_FILES > "$OUT/slang.log" 2>&1 ) &
wait
[ -s "$OUT/verilator.log" ] || { result FAIL "Verilator produced no output"; exit 1; }
verr=$(grep -c '^%Error' "$OUT/verilator.log"); serr=$(grep -cE ': error:' "$OUT/slang.log")
grep -E '^%Warning' "$OUT/verilator.log" | grep -E "$OWN" | grep -vE "$GEN" > "$OUT/own_warnings.txt"
own=$(wc -l < "$OUT/own_warnings.txt"); all=$(grep -c '^%Warning' "$OUT/verilator.log")
# classes that are usually real bugs, not style
grep -E 'LATCH|MULTIDRIVEN|UNOPTFLAT|CASEINCOMPLETE|CASEOVERLAP|COMBDLY|BLKSEQ|PINMISSING|UNDRIVEN|IMPLICIT|SELRANGE|SYNCASYNCNET|WIDTHTRUNC' "$OUT/own_warnings.txt" > "$OUT/own_serious.txt"
grep -oE '^%Warning-[A-Z]+' "$OUT/verilator.log" | sort | uniq -c | sort -rn > "$OUT/classes.txt"
ser=$(wc -l < "$OUT/own_serious.txt"); s=PASS; [ "$ser" -gt 0 ] && s=WARN; [ $((verr+serr)) -gt 0 ] && s=FAIL
result $s "$verr Verilator errors, $serr slang errors, $ser serious warnings in our own files" own_warnings=$own own_serious=$ser all_warnings=$all
