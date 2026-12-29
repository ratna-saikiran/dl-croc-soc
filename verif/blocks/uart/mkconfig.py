#!/usr/bin/env python3
"""Write config.json for the UART block from the chip's own Sky130 file list."""
import json, os
here = os.path.dirname(os.path.abspath(__file__))
fl = [l.strip() for l in open(f'{here}/../../../sky130/croc_sky130.flist')]
keep = ('common_cells/', '/obi/', '/apb/', 'obi_uart/', 'croc_pkg.sv', 'tc_clk.sv')
r = 'dir::../../../sky130/'
json.dump({
 'DESIGN_NAME': 'uart_block', 'USE_SLANG': True, 'SLANG_ARGUMENTS': ['--ignore-assertions'],
 'VERILOG_FILES': [r + l for l in fl if l.endswith('.sv') and any(k in l for k in keep)] + ['dir::uart_block.sv'],
 'VERILOG_INCLUDE_DIRS': [r + l[8:] for l in fl if l.startswith('+incdir+')],
 'VERILOG_DEFINES': ['TARGET_ASIC', 'TARGET_SKY130', 'TARGET_SYNTHESIS', 'SYNTHESIS=1', 'COMMON_CELLS_ASSERTS_OFF=1'],
 'CLOCK_PORT': 'clk_i', 'CLOCK_PERIOD': 50, 'PNR_SDC_FILE': 'dir::uart_block.sdc', 'SIGNOFF_SDC_FILE': 'dir::uart_block.sdc',
 'FP_CORE_UTIL': 40, 'PL_TARGET_DENSITY_PCT': 50, 'VDD_NETS': ['vccd1'], 'GND_NETS': ['vssd1'], 'ROUTING_CORES': 3,
}, open(f'{here}/config.json', 'w'), indent=1)
