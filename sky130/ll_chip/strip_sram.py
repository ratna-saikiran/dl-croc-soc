#!/usr/bin/env python3
"""strip_sram.py <generated CoreMiniAxi_small.sv> <out.sv>: drop the generated `module Sram` (replaced by coral_sram*.sv)."""
import re, sys
s = open(sys.argv[1]).read()
s2, n = re.subn(r'^module Sram\b.*?^endmodule\s*\n', '', s, flags=re.S | re.M)
assert n == 1, n
open(sys.argv[2], 'w').write(s2)
