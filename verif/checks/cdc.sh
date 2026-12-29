#!/bin/bash
# Clock and reset domain crossings: every flop-to-flop path between unrelated clocks, and flops with no reset
. "$(dirname "$0")/../lib/common.sh" cdc; tool yosys; . "$VERIF/lib/flist.sh"
IL=$VERIF/out/synth/elab.il
if [ ! -s "$IL" ] || [ -n "$(find "$ROOT/rtl" "$ROOT/sky130" -maxdepth 4 -name '*.sv' -newer "$IL" -print -quit)" ]; then
  yosys -m slang -q -p "read_liberty -lib $LIB_TT; read_liberty -lib $SRAM/lib/sky130_sram_1kbyte_1rw1r_32x256_8_TT_1p8V_25C.lib; read_liberty -lib $SRAM/lib/sky130_sram_2kbyte_1rw1r_32x512_8_TT_1p8V_25C.lib; read_slang --top $SOC_TOP --keep-hierarchy --ignore-assertions $SOC_DEFS $SOC_FILES; hierarchy -check -top $SOC_TOP; write_rtlil $OUT/elab.il" > "$OUT/elab.log" 2>&1 || { result FAIL "elaboration failed, see elab.log"; exit 1; }
  IL=$OUT/elab.il
fi
# flatten to simple gates but leave flops whole-bit, so names still point at the RTL
yosys -q -p "read_rtlil $IL; proc; flatten; opt_clean; memory_map; opt -fast; simplemap; opt_clean; write_json $OUT/flat.json" > "$OUT/flat.log" 2>&1 || { result FAIL "flattening failed, see flat.log"; exit 1; }
python3 "$VERIF/lib/cdc.py" "$OUT/flat.json" $SOC_TOP "$OUT" "$VERIF/cdc_allow.txt" clk_i,jtag_tck_i,ref_clk_i uart_rx_i,gpio_i,ref_clk_i | tee "$OUT/domains.txt" || { result FAIL "analysis crashed"; exit 1; }
. "$OUT/cdc.env"; s=PASS; [ "$unsafe" -gt 0 ] && s=WARN
result $s "$unsafe_groups unreviewed crossing groups ($unsafe bits) across $domains clocks; $synced bits properly synchronised" unsafe_bits=$unsafe groups=$unsafe_groups synced_bits=$synced allowed_bits=$allowed flops_without_reset=$noreset
