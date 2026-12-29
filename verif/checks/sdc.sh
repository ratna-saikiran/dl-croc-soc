#!/bin/bash
# Timing constraints: is every flop clocked and every path constrained? (args: soc = synthesized SoC with chip.sdc, block = RUN=)
. "$(dirname "$0")/../lib/common.sh" sdc; tool sta
M=${1:-soc}
if [ "$M" = soc ]; then
  NL=${SOC_NL:-$VERIF/out/synth/croc_soc.nl.v}; SDC=${SDC:-$ROOT/sky130/ll_chip/chip.sdc}; TOP=croc_soc; need "$NL" "$SDC"
  LIBS="$LIB_TT $SRAM/lib/sky130_sram_1kbyte_1rw1r_32x256_8_TT_1p8V_25C.lib $SRAM/lib/sky130_sram_2kbyte_1rw1r_32x512_8_TT_1p8V_25C.lib"
else . "$VERIF/lib/block.sh"; NL=${SYNTH_NL:-$(step yosys-synthesis)/$D.nl.v}; SDC=${SDC:-$BLK/$D.sdc}; TOP=$D; LIBS="$LIB_TT $(macro_libs nom_tt_025C_1v80)"; need "$NL" "$SDC"; fi
{ for l in $LIBS; do echo "read_liberty $l"; done
cat <<T
read_verilog $NL
link_design $TOP
puts "@@SDC"
read_sdc -echo $SDC
puts "@@SETUP"
check_setup -verbose
puts "@@CLOCKS"
foreach c [all_clocks] { puts "clock [get_property \$c full_name] flops [llength [all_registers -clock \$c -cells]]" }
puts "@@UNCLOCKED"
set t [llength [all_registers -cells]]; puts "registers \$t"
puts "@@END"
T
} > "$OUT/$M.tcl"
sta -no_splash -exit "$OUT/$M.tcl" > "$OUT/$M.log" 2>&1; grep -q '^@@END' "$OUT/$M.log" || { result FAIL "OpenSTA stopped: $(grep -m1 -i error "$OUT/$M.log")"; exit 1; }
eval "$(python3 - "$OUT/$M.log" "$OUT/$M.findings" "$NL" "$SDC" <<'P'
import re,sys
t=open(sys.argv[1]).read(); part=lambda a,b: t.split('@@'+a+'\n')[1].split('@@'+b)[0]
sdc=[l for l in part('SDC','SETUP').splitlines() if re.match(r'(Warning|Error|\[WARN|\[ERR)',l)]
setup=part('SETUP','CLOCKS'); n={}
for k,p in dict(no_input_delay=r'(\d+) input ports? missing set_input_delay',no_output_delay=r'(\d+) output ports? missing set_output_delay',multiple_clock=r'(\d+) register/latch pins? with multiple clocks',no_clock=r'(\d+) unclocked register/latch pins?',unconstrained=r'(\d+) unconstrained endpoints?',loops=r'(\d+) combinational loops?').items():
    m=re.search(p,setup); n[k]=int(m[1]) if m else 0
# a clock pin tied to a constant (the unused read port of the SRAM macros) needs no clock; an async reset or test pin
# under set_false_path needs no input delay. Both are counted apart, and named in the findings file.
nl=open(sys.argv[3]).read(); sdct=open(sys.argv[4]).read()
def names(title):
    m=re.search(title+r'.*\n((?:  .*\n)*)',setup); return [x.strip() for x in m[1].splitlines()] if m else []
tie=set(re.findall(r'sky130_fd_sc_hd__conb_1 +\S+ +\([^;]*?\.(?:LO|HI)\((\S+?)\)',nl))
def tied(pin):
    inst,p=pin.rsplit('/',1); leaf=inst.split('/')[-1]
    ms=[m for i in re.finditer(r'(?:\\)?'+re.escape(leaf)+r' +\((.*?)\);',nl,re.S) for m in re.findall(r'\.'+p+r'\(\s*(.*?)\s*\)',i[1])]
    return bool(ms) and all(re.fullmatch(r"\d+'[bh][01]",m) or m in tie for m in ms)
tp=[p for p in names('unclocked register/latch pin') if tied(p)]; n['no_clock']-=len(tp)
fp=' '.join(re.findall(r'set_false_path +-from[^\n]*',sdct)); f=[p for p in names('missing set_input_delay') if re.search(r'\b'+re.escape(p)+r'\b',fp)]; n['no_input_delay']-=len(f); n['tied_clock_pins']=len(tp); n['false_path_inputs']=len(f)
open(sys.argv[2],'w').write('\n'.join(sdc)+'\n'+setup)
dead=[l.split()[1] for l in part('CLOCKS','UNCLOCKED').splitlines() if l.startswith('clock') and l.endswith('flops 0')]
print(f'sdcw={len(sdc)}; dead="{",".join(dead)}"; '+'; '.join(f'{k}={v}' for k,v in n.items())); print('clocks="%s"'%', '.join(' '.join(l.split()[1:]) for l in part('CLOCKS','UNCLOCKED').splitlines() if l.startswith('clock')))
P
)"
s=PASS; [ $((sdcw+no_input_delay+no_output_delay+multiple_clock+unconstrained)) -gt 0 ] && s=WARN; [ $((no_clock+loops)) -gt 0 ] && s=FAIL
result $s "$TOP constraints: $no_clock unclocked pins, $unconstrained unconstrained endpoints, $loops loops, $sdcw constraints that matched nothing" no_clock=$no_clock unconstrained=$unconstrained loops=$loops no_input_delay=$no_input_delay no_output_delay=$no_output_delay multiple_clock=$multiple_clock tied_clock_pins=$tied_clock_pins false_path_inputs=$false_path_inputs sdc_warnings=$sdcw clocks="$clocks" clocks_without_flops="${dead:-none}" sdc=$SDC
