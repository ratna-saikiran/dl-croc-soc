#!/usr/bin/env python3
"""gen_stub.py <CoreMiniAxi.sv> [body.svh] : print an empty CoreMini module whose outputs are undriven, i.e. free once setundef -anyseq has run.
With a body file the outputs are variables and the module includes that file: a bus model with exactly the NPU's ports, for simulation."""
import re, sys
s = open(sys.argv[1]).read()
body = sys.argv[2] if len(sys.argv) > 2 else ''
m = re.search(r'module (CoreMini_ITCM4KB_DTCM8KBAxi)\(\s*(.*?)\);', s, re.S)
d = w = ''; ins, outs = [], []
for line in m[2].split('\n'):
    line = re.sub(r'//.*', '', line).strip().rstrip(',')
    if not line: continue
    t = re.match(r'(input|output)?\s*(\[[^\]]+\])?\s*(\w+)$', line)
    if t[1]: d, w = t[1], t[2] or ''
    elif t[2]: w = t[2]
    (ins if d == 'input' else outs).append((w, t[3]))
print(f'module {m[1]}(\n' + ',\n'.join([f'  input {w} {n}' for w, n in ins] + [f'  output {"logic" if body else ""} {w} {n}' for w, n in outs]) + '\n);')
if body: print(f'`include "{body}"')
else:
  for w, n in outs: print(f'  wire {w} f_{n}; assign {n} = f_{n};   // undriven: made free by setundef -anyseq')
print('endmodule')
