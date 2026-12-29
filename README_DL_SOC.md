# DL accelerator SoC: Croc + Google Coral NPU on Sky130

This repository is the PULP Croc SoC (pulp-platform/croc @ e9a7744) extended with
Google's open-source Coral NPU (google-coral/coralnpu @ 3ec25b1, scalar core
`CoreMini_ITCM4KB_DTCM8KBAxi`) and taken through the open-source LibreLane flow on
the SkyWater Sky130 PDK (sky130_fd_sc_hd).

## What was added

| Path | What it is |
|------|------------|
| `rtl/user_domain/coral/CoreMiniAxi_small.sv` | Generated Coral NPU RTL (scalar, 4 KB ITCM, 8 KB DTCM), with its behavioural `Sram` removed |
| `rtl/user_domain/coral/coral_npu_obi.sv` | OBI <-> AXI4 bridge: Croc core loads/controls the NPU through a 4 MB window at `0x2100_0000`; the NPU's AXI master reaches Croc memory as an OBI manager; NPU "halted" drives user IRQ 0 |
| `rtl/user_domain/coral/coral_sram.sv` | Simulation model of the NPU memory leaf |
| `rtl/user_domain.sv`, `rtl/user_pkg.sv` | NPU instance and address map in the Croc user domain |
| `sw/npu/` | NPU-side test kernel (int8 vector add + dot product), built for rv32im |
| `sw/test/test_coral_npu.c` | Croc-side test: loads the kernel into ITCM, starts the NPU, checks results |
| `sky130/` | Sky130 port: clock cells, Croc SRAM mapping, Coral SRAM mapping (`coral_sram_sky130.sv`, 128x128 banks -> 4x `sky130_sram_1kbyte_1rw1r_32x256_8`) |
| `sky130/ll/` | LibreLane config for plain Croc (reference run) |
| `sky130/ll_chip/` | LibreLane config for the full chip: `mkchip.py` writes `config.json` from `croc_sky130.flist` |

## Verification

Verilator RTL simulation of the whole SoC runs `test_coral_npu`: the NPU computes the
int8 kernel and writes results back into Croc SRAM through its AXI master
(`CORAL NPU PASS`, dot product 740 = reference).

## Physical implementation (in progress)

- Flat chip `croc_soc`, die 3.9 x 3.9 mm, 20 MHz, 26 SRAM macros
  (24x 1 KB for the NPU, 2x 2 KB for Croc) placed in a ring around a central logic area.
- Run `full4`: placement density 20 %, cell padding 2/1, no clock NDR. Timing closes after
  repair (setup and hold met in the typical corner). Detailed routing ends with ~1.3k
  routing DRC violations still to be removed before a clean GDS.

## Reproduce

```
# RTL sim (Verilator >= 5.038)
make -C sw bin/test/test_coral_npu.hex
cd verilator && ./run_verilator.sh --build && ./run_verilator.sh --run ../sw/bin/test/test_coral_npu.hex

# Physical (inside hpretl/iic-osic-tools:2026.09)
cd sky130/ll_chip && python3 mkchip.py
librelane --manual-pdk --pdk-root $PDK_ROOT --pdk sky130A --scl sky130_fd_sc_hd --run-tag full4 config.json
```

Upstream Croc documentation is in `README.md`. Coral NPU is Apache-2.0.
