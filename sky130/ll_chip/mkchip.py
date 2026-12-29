#!/usr/bin/env python3
"""Build LibreLane config for the full Croc + scalar Coral NPU chip (flat, 26 SRAM macros)."""
import json
BASE = {'DESIGN_NAME': 'croc_soc', 'VERILOG_DEFINES': ['TARGET_ASIC', 'TARGET_FLIST', 'TARGET_SKY130', 'TARGET_RTL', 'TARGET_SYNTHESIS', 'SYNTHESIS=1', 'COMMON_CELLS_ASSERTS_OFF=1'], 'USE_SLANG': True, 'SLANG_ARGUMENTS': ['--ignore-assertions'], 'CLOCK_PORT': 'clk_i', 'FP_SIZING': 'absolute', 'SYNTH_HIERARCHY_MODE': 'flatten', 'VDD_NETS': ['vccd1'], 'GND_NETS': ['vssd1'], 'PL_MACRO_HALO': '20 20', 'GRT_ALLOW_CONGESTION': True, 'RUN_HEURISTIC_DIODE_INSERTION': True, 'DESIGN_REPAIR_MAX_WIRE_LENGTH': 800, 'RUN_KLAYOUT_XOR': False, 'ROUTING_CORES': 4, 'MAGIC_DRC_USE_GDS': False}
flist = [l.strip() for l in open('../croc_sky130.flist')]
cfg = dict(BASE)
vf = ['dir::../' + l for l in flist if l.endswith('.sv')]
cfg['VERILOG_INCLUDE_DIRS'] = ['dir::../' + l[8:] for l in flist if l.startswith('+incdir+')]
i = vf.index('dir::../../rtl/user_domain.sv')
vf[i:i] = ['dir::../coral_sram_sky130.sv',
           'dir::../../rtl/user_domain/coral/CoreMiniAxi_small.sv',
           'dir::../../rtl/user_domain/coral/coral_npu_obi.sv']
cfg['VERILOG_FILES'] = vf
cfg['VERILOG_DEFINES'] = BASE['VERILOG_DEFINES'] + ['USE_GENERIC']
cfg['CLOCK_PERIOD'] = 50
cfg['PNR_SDC_FILE'] = cfg['SIGNOFF_SDC_FILE'] = 'dir::chip.sdc'
W, H = 3900, 3900
cfg['DIE_AREA'] = [0, 0, W, H]
cfg['PL_TARGET_DENSITY_PCT'] = 20

K1 = 'sky130_sram_1kbyte_1rw1r_32x256_8'
K2 = 'sky130_sram_2kbyte_1rw1r_32x512_8'
w1, h1, w2, h2 = 479.78, 397.5, 683.1, 416.54
npu = 'i_user.i_coral_npu.i_npu.'
srams = ['bankedItcm.banks_0.sram.sramModules_0', 'bankedItcm.banks_0.sram.sramModules_1',
         'bankedDtcm.banks_0.sram.sramModules_0', 'bankedDtcm.banks_0.sram.sramModules_1',
         'bankedDtcm.banks_1.sram.sramModules_0', 'bankedDtcm.banks_1.sram.sramModules_1']
cuts = [f'{npu}{s}.gen_256.gen_lane[{l}].i_cut' for s in srams for l in range(4)]
# Ring floorplan: all SRAMs on the die edge, one open logic region in the middle.
# Bottom row 7 (S, pins up), top row 7 (N, pins down), left/right columns 5x1KB + 1x2KB each (N).
M, GAP, CH = 100, 40, 62
pitch = w1 + GAP
x0 = (W - (7 * w1 + 6 * GAP)) / 2
slots = []
for c in range(7):
    slots.append((x0 + c * pitch, M, 'S'))
for c in range(7):
    slots.append((x0 + c * pitch, H - M - h1, 'N'))
ybot = M + h1 + CH
vp = h1 + CH
for r in range(5):
    slots.append((M, ybot + r * vp, 'N'))
for r in range(5):
    slots.append((W - M - w1, ybot + r * vp, 'N'))
inst1, inst2 = {}, {}
for k, (x, y, o) in enumerate(slots):
    inst1[cuts[k]] = {'location': [round(x, 2), round(y, 2)], 'orientation': o}
y2 = ybot + 5 * vp
assert y2 + h2 + CH <= H - M - h1 + 1, y2
for b, x in enumerate([M, W - M - w2]):
    inst2[f'i_croc.gen_sram_bank[{b}].i_sram.gen_512x32.i_cut'] = {
        'location': [round(x, 2), round(y2, 2)], 'orientation': 'N'}

def mac(n, insts):
    p = '/foss/pdks/sky130A/libs.ref/sky130_sram_macros'
    return {'gds': [f'{p}/gds/{n}.gds'], 'lef': [f'{p}/lef/{n}.lef'],
            'lib': {'*': [f'{p}/lib/{n}_TT_1p8V_25C.lib']},
            'nl': [f'{p}/verilog/{n}.v'], 'instances': insts}
cfg['MACROS'] = {K1: mac(K1, inst1), K2: mac(K2, inst2)}
cfg['PDN_MACRO_CONNECTIONS'] = ['i_croc.gen_sram_bank.*i_cut vccd1 vssd1 vccd1 vssd1',
                                'i_user.i_coral_npu.i_npu.*i_cut vccd1 vssd1 vccd1 vssd1']
cfg['PL_MACRO_HALO'] = '20 20'
# Routing-room settings used for run full4
cfg['GPL_CELL_PADDING'] = 2
cfg['DPL_CELL_PADDING'] = 1
cfg['CTS_APPLY_NDR'] = 'none'
cfg['GRT_OVERFLOW_ITERS'] = 10
json.dump(cfg, open('config.json', 'w'), indent=1)
print('die', W, H, 'macros', len(inst1) + len(inst2))
