#!/bin/bash
set -e
cd "$(dirname "$0")"
CC=riscv64-unknown-elf-gcc
$CC -O2 -march=rv32im_zve32x_zicsr -mabi=ilp32 -nostdlib -ffreestanding -fno-builtin -static \
    -T npu_link.ld npu_crt.S npu_kernel.c -o npu_kernel.elf
riscv64-unknown-elf-objcopy -O binary -j .text npu_kernel.elf npu_kernel.bin
riscv64-unknown-elf-objdump -d npu_kernel.elf > npu_kernel.dump
python3 -c "
import struct
d=open('npu_kernel.bin','rb').read(); d+=b'\0'*((-len(d))%4)
w=struct.unpack('<%dI'%(len(d)//4),d)
print('// generated from npu_kernel.c by build.sh')
print('#define NPU_KERNEL_WORDS %d'%len(w))
print('static const unsigned int npu_kernel[NPU_KERNEL_WORDS] = {')
print(',\n'.join('  0x%08x'%x for x in w))
print('};')" > ../lib/inc/npu_kernel.h
echo "kernel: $(stat -c %s npu_kernel.bin) bytes"
