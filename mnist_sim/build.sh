#!/bin/bash
# Build the NPU and host programs (run inside the EDA image)
set -e
cd "$(dirname "$0")"
P=riscv64-unknown-elf-
${P}gcc ${NPU_OPT:--O3 -funroll-loops} -march=rv32im_zicsr -mabi=ilp32 -nostdlib -ffreestanding -static -Wl,--no-relax \
  -T npu/link.ld npu/crt.S npu/cnn.c -o npu/cnn.elf -lgcc
${P}objdump -d npu/cnn.elf > npu/cnn.dump
${P}size -A npu/cnn.elf | grep -E "text|image|data|bss"
CROC=${CROC:-..}
${P}gcc -march=rv32i_zicsr -mabi=ilp32 -mcmodel=medany -static -std=gnu99 -Os -nostdlib -fno-builtin -ffreestanding \
  -I$CROC/sw/lib/inc -I$CROC/sw -Inpu -Wl,--no-relax -T$CROC/sw/link.ld $CROC/sw/crt0.S $CROC/sw/lib/src/{print,uart}.c host_cnn.c -o host_cnn.elf -lgcc
${P}size host_cnn.elf
${P}objcopy -O binary host_cnn.elf host_cnn.bin
${P}objcopy -O binary -j .text npu/cnn.elf npu/text.bin
${P}objcopy -O binary -j .data npu/cnn.elf npu/data.bin
${P}nm npu/cnn.elf | grep -E " (image|_data_start|_bss_end)$" > npu/syms.txt
