# Minimal Coral NPU startup: code in ITCM (0x0), data/stack in DTCM (0x100000-0x102000)
# Mailbox words written here on a fault: 0x101F10 mcause, 0x101F14 mepc, 0x101F18 mtval
    .section .text._start
    .globl _start
_start:
    la   t0, _trap               # mtvec is 0 after reset: without this a fault restarts the program silently
    csrw mtvec, t0
    li   sp, 0x00101F00          # stack below the mailbox
    call main
    .word 0x08000073             # mpause -> NPU halts, raises io_halted (interrupt, status = 1)
1:  j 1b

    .balign 4
_trap:
    li   t0, 0x00101F00
    csrr t1, mcause
    sw   t1, 16(t0)
    csrr t1, mepc
    sw   t1, 20(t0)
    csrr t1, mtval
    sw   t1, 24(t0)
    fence
    ebreak                       # NPU halts with the fault flag (interrupt, status = 3)
2:  j 2b
