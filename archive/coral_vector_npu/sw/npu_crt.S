# Minimal Coral NPU startup: code in ITCM (0x0), data/stack in DTCM (0x10000-0x12000)
    .section .text._start
    .globl _start
_start:
    li   sp, 0x00101F00          # stack below the mailbox
    li   t0, 0x6600              # mstatus.FS/VS = dirty (enable FP and vector units)
    csrs mstatus, t0
    call main
    .word 0x08000073             # mpause -> NPU halts, raises io_halted
1:  j 1b
