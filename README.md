# DL accelerator SoC: Croc + Google Coral NPU on Sky130

A RISC-V system-on-chip with a deep-learning accelerator, built with open-source tools for the SkyWater 130 nm process. It is the PULP [Croc](https://github.com/pulp-platform/croc) SoC (commit e9a7744) with the scalar core of Google's [Coral NPU](https://github.com/google-coral/coralnpu) (commit 3ec25b1, 4 KB instruction and 8 KB data memory).

## Status (29 December 2026)

| Part | State |
|---|---|
| RTL | Done. 11 of 11 test programs pass in Verilator (the optional iDMA test is skipped) |
| Neural network | A 5,386-parameter int8 CNN reads handwritten digits. RTL simulation is bit-exact on 40 of 40 images, about 391k cycles each (19.5 ms at 20 MHz). Measured before the two patches in `rtl_patches/` were applied |
| Full chip layout | **Not finished.** Run `full9` is in detailed routing; there is no final GDS. The previous layout (`full7`) failed LVS and slow-corner timing |
| Base Croc layout (no NPU) | GDS in `layouts/base_croc`. LVS and antenna pass, KLayout DRC 0. Magic DRC reports 1,490 errors, believed to come from checking abstract views, not confirmed. Slow-corner timing is not met at 40 MHz, and metal density needs fill |
| ZCU102 FPGA port | Prepared and simulated. Not built in Vivado or tried on a board |

## Where things are

| Path | Contents |
|---|---|
| `rtl/` | Croc RTL. The NPU is in `rtl/user_domain/coral/`; `coral_npu_obi.sv` is the OBI-AXI bridge |
| `sw/` | Croc programs and tests; `sw/npu/` holds the NPU test kernel |
| `sky130/` | Sky130 port and LibreLane configs: `ll/` base Croc, `ll_chip/` full chip |
| `verif/`, `.claude/agents/` | Check scripts and Claude Code agents from RTL to GDS, see `verif/README.md` |
| `mnist_sim/` | The digit CNN: training, quantisation, NPU code, logs |
| `fpga_zcu102/` | FPGA port as a patch, with programs and logs |
| `rtl_patches/` | Write-up of two fixes, already applied here |
| `waves/` | Waveforms of a digit run (open the `.surf.ron` files with Surfer) and the testbench that made them |
| `layouts/base_croc/` | GDS and picture of the base Croc chip |
| `archive/` | Abandoned attempts: the vector NPU (could not be routed), its MAC block, and a MathWorks processor script |

`sky130/ll_chip/config.json` holds the settings of run `full9`. It was edited by hand after `mkchip.py` wrote it, and running `mkchip.py` again overwrites those edits. `helpers/` has small scripts used during that run. The NPU test start-up code used on the Mac for `full9` does not have the fault handler that `sw/npu/` has here; that is software only and does not change the chip.

The NPU appears to the Croc core as a 4 MB window at `0x2100_0000`. The NPU reaches Croc memory through its own bus port, and raises user interrupt 0 when it halts.

## Run it

Use the Docker image `hpretl/iic-osic-tools:2026.09`.

```
# RTL simulation
make -C sw bin/test/test_coral_npu.hex
cd verilator && ./run_verilator.sh --build && ./run_verilator.sh --run ../sw/bin/test/test_coral_npu.hex

# Layout
cd sky130/ll_chip
librelane --manual-pdk --pdk-root $PDK_ROOT --pdk sky130A --scl sky130_fd_sc_hd --run-tag <tag> config.json
```

## Origin and licences

The Croc documentation is in `README_CROC.md` and its licences in `LICENSE.md`. Coral NPU is Apache-2.0. The upstream GitHub Actions workflows were left out, so pushes do not start Croc's own CI.
