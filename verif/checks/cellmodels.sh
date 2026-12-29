#!/bin/bash
# Trust check: our formal/Verilator stand-ins for the sky130 primitives behave like the foundry primitives (random test)
. "$(dirname "$0")/../lib/common.sh" cellmodels; tool iverilog
python3 - "$SCL/verilog/primitives.v" "$VERIF/lib/udp_formal.v" "$OUT" <<'P'
import re,sys,random
prim=open(sys.argv[1]).read(); ours=open(sys.argv[2]).read(); out=sys.argv[3]
names=re.findall(r'^module (\S+)',ours,re.M); body=''; inst=''; chk=''
for i,n in enumerate(names):
    m=re.search(r'^primitive '+re.escape(n)+r'\s*\((.*?)\);.*?^endprimitive',prim,re.S|re.M); assert m,n
    k=len(m[1].split(',')); body+=m[0]+'\n'
    seq='dff' in n or 'dlatch' in n
    inst+=f'  wire a{i},b{i}; {n} u{i}(a{i}'+''.join(f',v[{j}]' for j in range(k-1))+f'); m_{i} w{i}(b{i}'+''.join(f',v[{j}]' for j in range(k-1))+');\n'
    chk+=f'      if (a{i}!==1\'bx && a{i}!==b{i}) begin bad=bad+1; $display("MISMATCH {n} v=%b vendor=%b ours=%b",v,a{i},b{i}); end if (a{i}!==1\'bx) seen[{i}]=1;\n'
    ours=re.sub(r'^module '+re.escape(n)+r'(?=\s)',f'module m_{i}',ours,flags=re.M)
open(out+'/t.v','w').write('`timescale 1ns/1ps\n'+body+ours+f'''
module t; reg [7:0] v; integer n,bad=0,b; reg [{len(names)-1}:0] seen=0;
{inst}  initial begin v=0; for(n=0;n<20000;n=n+1) begin b=$urandom%7; #1 v[b]=~v[b]; if (v[0]&v[1]) v[b]=0; #1;
{chk}    end if (&seen) $display("SEEN ALL"); $display("BAD %0d",bad); $finish; end
endmodule''')
print(len(names))
P
iverilog -g2012 -o "$OUT/t.vvp" "$OUT/t.v" > "$OUT/build.log" 2>&1 || { result FAIL "did not compile, see build.log"; exit 1; }
vvp "$OUT/t.vvp" > "$OUT/run.log"; bad=$(sed -n 's/^BAD //p' "$OUT/run.log")
s=PASS; { [ "$bad" = 0 ] && grep -q 'SEEN ALL' "$OUT/run.log"; } || s=FAIL
result $s "${bad:-?} mismatches in 20000 random steps over $(grep -c '^module' "$VERIF/lib/udp_formal.v") primitives" mismatches=${bad:-none}
