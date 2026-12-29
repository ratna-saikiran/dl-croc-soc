# Handwritten-digit CNN on the Croc + Coral NPU SoC (RTL simulation)

The Verilator model of the whole SoC (Croc RISC-V core, scalar Coral NPU with 4 KB ITCM and
8 KB DTCM, JTAG, UART) classifies MNIST digits. The testbench loads everything over JTAG, the
Croc core starts the NPU, the NPU runs the network and writes 10 scores into Croc SRAM, and the
Croc core compares them with the expected scores and prints the result on the UART.

Network: 28x28x1 -> conv 5x5 stride 2, 8 ch -> conv 3x3 stride 2, 16 ch -> fully connected, 10.
5,386 parameters, int8 weights and activations, int32 accumulators, about 61.6k MACs.

| | Result |
|---|---|
| Integer model, all 10,000 test images | 98.52 % (NPU C source built natively = numpy model on all) |
| RTL simulation, 40 images | all 10 scores bit-exact on 40 of 40 images |
| RTL digits correct | 37 of 40; the other 3 (259, 324, 340) were picked because the model itself gets them wrong |
| Corrupted-weight test | detected (LOGITS MISMATCH), so the check can fail |
| NPU cycles, conv1 / conv2 / FC | 176k / 189k / 25k |
| Start to finish, seen by Croc | about 391k cycles = 19.5 ms at 20 MHz |

Memory: NPU code 3.3 KB of 4 KB ITCM; weights, image and feature maps 7.4 KB of 8 KB DTCM.
This is simulation of the RTL, not of the routed chip: it says nothing about timing closure.
The network was sized to fit the NPU's local memory.

## Run it
Needs Python with numpy, and Verilator, bender and riscv64-unknown-elf-gcc
(all in hpretl/iic-osic-tools:2026.09).

    (cd ../verilator && CROC_SKIP_TECH_SETUP=1 ./run_verilator.sh --build)
    ./build.sh
    ./simulate.sh 0 1 2        # MNIST test image numbers, about 15 s each

Optional retraining (needs jax and mnist.npz here): `train.py`, then `quantize.py`, then
`gcc -O2 -DNATIVE native.c -o native && ./native` to check the C code on all test images.
