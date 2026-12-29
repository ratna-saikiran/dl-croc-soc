#!/bin/bash
set -e
cd "$(dirname "$0")"
CC=riscv64-unknown-elf-gcc
# gen <name> <sources...>: link for the NPU and write ../lib/inc/<name>.h
gen() {
    local n=$1; shift
    $CC -O2 -march=rv32im_zicsr -mabi=ilp32 -nostdlib -ffreestanding -fno-builtin -static \
        -T npu_link.ld "$@" -o $n.elf
    riscv64-unknown-elf-objcopy -O binary -j .text $n.elf $n.bin
    riscv64-unknown-elf-objdump -d $n.elf > $n.dump
    python3 -c "
import struct,sys
n=sys.argv[1]
d=open(n+'.bin','rb').read(); d+=b'\0'*((-len(d))%4)
w=struct.unpack('<%dI'%(len(d)//4),d)
print('// generated from sw/npu/%s by build.sh'%sys.argv[2])
print('#define %s_WORDS %d'%(n.upper(),len(w)))
print('static const unsigned int %s[%s_WORDS] = {'%(n,n.upper()))
print(',\n'.join('  0x%08x'%x for x in w))
print('};')" $n "${@: -1}" > ../lib/inc/$n.h
    echo "$n: $(stat -c %s $n.bin) bytes"
}
gen npu_kernel npu_crt.S npu_kernel.c
gen npu_probe npu_probe.S
