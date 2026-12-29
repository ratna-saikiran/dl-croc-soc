#!/bin/bash
# Synthesis: whole SoC to Sky130 gates (hierarchy kept, about 4 min), then netlist sanity; arg "reuse" only re-checks
. "$(dirname "$0")/../lib/common.sh" synth; tool yosys; . "$VERIF/lib/flist.sh"
NL=$OUT/croc_soc.nl.v
if [ "${1:-}" != reuse ] || [ ! -s "$NL" ]; then
  cat > "$OUT/s.ys" <<Y
read_liberty -overwrite -setattr liberty_cell -lib $LIB_TT
read_liberty -overwrite -setattr liberty_cell -lib $SRAM/lib/sky130_sram_1kbyte_1rw1r_32x256_8_TT_1p8V_25C.lib
read_liberty -overwrite -setattr liberty_cell -lib $SRAM/lib/sky130_sram_2kbyte_1rw1r_32x512_8_TT_1p8V_25C.lib
read_slang --top $SOC_TOP --keep-hierarchy --ignore-assertions $SOC_DEFS $SOC_FILES
hierarchy -check -top $SOC_TOP
write_rtlil $OUT/elab.il
synth -top $SOC_TOP -run begin:fine
opt_clean -purge
synth -top $SOC_TOP -run fine:check
dfflibmap -liberty $LIB_TT
abc -liberty $LIB_TT -D 40000
hilomap -hicell sky130_fd_sc_hd__conb_1 HI -locell sky130_fd_sc_hd__conb_1 LO
clean -purge
tee -o $OUT/check.rpt check -mapped
tee -o $OUT/stat.json stat -json -liberty $LIB_TT
write_verilog -noattr -noexpr $NL
Y
  yosys -m slang -l "$OUT/yosys.log" "$OUT/s.ys" > /dev/null 2>&1 || { result FAIL "synthesis stopped: $(grep -m1 ERROR "$OUT/yosys.log")"; exit 1; }
fi
prob=$(sed -n 's/^Found and reported \([0-9]*\) problems.*/\1/p' "$OUT/check.rpt" | tail -1)
latch=$(grep -cE 'sky130_fd_sc_hd__(dlxt|dlxb|dlrt|dlrb)' "$NL"); gate=$(grep -cE 'sky130_fd_sc_hd__(dlclk|sdlclk)' "$NL")
sram=$(grep -cE '^ +sky130_sram_' "$NL"); generic=$(grep -cE '^ +\\?\$_' "$NL")
read cells area ff < <(python3 - "$OUT/stat.json" <<'P'
import json,sys
t=open(sys.argv[1]).read(); d=json.loads(t[t.index('{'):t.rindex('}')+1])['design']
print(d['num_cells'], round(d.get('area',0)), sum(v if isinstance(v,(int,float)) else v.get('count',0) for k,v in d['num_cells_by_type'].items() if '__df' in k or '__edf' in k))
P
)
where=$(awk '/^module /{m=$2} /^ +sky130_fd_sc_hd__(dlxt|dlxb|dlrt|dlrb)/{sub(/\(.*/,"",m); print m}' "$NL" | sort | uniq -c | awk '{print $2"x"$1}' | paste -sd,)
s=PASS; [ "$latch" -gt 0 ] && s=WARN; { [ "${prob:-1}" != 0 ] || [ "$generic" -gt 0 ]; } && s=FAIL
[ "$sram" -gt 0 ] || s=FAIL   # no SRAM macro means the memories became flops or vanished
result $s "${prob:-?} netlist problems, $latch latches, $generic unmapped cells, $cells cells, $area um2 logic" problems=${prob:-none} latches=$latch latch_modules=${where:-none} clock_gates=$gate flops=$ff cells=$cells area_um2=$area sram_instances_in_text=$sram
