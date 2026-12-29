# Croc + Coral NPU on the ZCU102

FPGA port of the current SoC (repository root, scalar Coral NPU, 4 KB ITCM, 8 KB DTCM), 20 MHz.
**Status: prepared, not built.** No Vivado run and no board test has been done yet.

## Does it fit?

Yosys 0.69 synthesis of the whole SoC for UltraScale+ (`logs/yosys_soc.txt`), against the XCZU9EG:

| | SoC | ZCU102 | Used |
|---|---|---|---|
| LUTs (incl. 368 as LUT RAM) | 51,639 | 274,080 | 18.8 % |
| Flip-flops | 12,161 | 548,160 | 2.2 % |
| Block RAM (36 Kb) | 13 | 912 | 1.4 % |
| DSP | 4 | 2,520 | 0.2 % |

Vivado will give different numbers. Timing at 20 MHz has not been checked; the Vivado script stops
with an error if it is not met.

## What was checked

- The complete board top with its Vivado file list elaborates in Yosys without errors
  (Xilinx cells and IP as black boxes).
- RTL simulation with the FPGA memories and clock cells: `test_coral_npu` passes, and digits
  0, 1, 2 and 259 give the same UART output and cycle counts as the original RTL. JTAG there is the
  normal TAP; the board's BSCANE2 debug path is not simulated.
- `openocd.zcu102.tcl` loads in OpenOCD 0.12 up to the point where it needs the board.

## Build (Linux, Vivado with a licence that covers XCZU9EG)

    git worktree add ../croc_fpga   # separate copy, so the ASIC tree stays unpatched
    cd ../croc_fpga && patch -p1 < fpga_zcu102/zcu102.patch
    cd xilinx
    ./run_xilinx.sh --target zcu102 --clkwiz --vio --croc     # writes out/croc.zcu102.bit

Do not use `--all` unless `bender` is installed; the file list is already generated.
If Vivado rejects the board version, edit `bpart(zcu102)` in `scripts/common.tcl`.

## Run

1. Boot mode switch SW6 to JTAG (check UG1182; mode pins 0000). Connect the USB-JTAG and USB-UART ports.
2. Program `out/croc.zcu102.bit` in the Vivado hardware manager, then close it.
3. Open the serial port wired to the FPGA (UART2 of the four that appear) at 115200 baud.
4. Load and run, pressing CPU_RESET between programs:

       openocd -f scripts/openocd.zcu102.tcl -c "run_hex ../fpga_zcu102/ihex/test_coral_npu.ihex"
       openocd -f scripts/openocd.zcu102.tcl -c "run_hex ../fpga_zcu102/ihex/digit_0.ihex"

Expected: `CORAL NPU PASS`; then `digit 7 label 7`, `cycles 176015 188879 25422 total 390644`, `LOGITS OK`.
More digits: `mnist_sim/mkhex.py`, then `scripts/hex2ihex.py`.

## What a pass proves for the ASIC

Covered: the RTL logic, Croc/NPU integration, boot, debug, UART and software, on real hardware and
for far longer runs than simulation.

Not covered, because these parts are replaced on the FPGA: Sky130 SRAM macros and their wrappers,
clock gates, clock tree, pads, timing, power, and routing DRC/LVS. The ASIC still needs a clean
route with DRC and LVS, sign-off timing in all corners, and a gate-level simulation of the final netlist.
