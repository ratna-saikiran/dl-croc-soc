# NPU side of test_npu_fault.c: runs one small operation chosen by the mailbox, then stops with mpause.
# Position independent and self contained; the host places it at ITCM address 0.
# Mailbox (DTCM 0x101F00): +0 operation, +4 address, +8 trap handler (0 = leave mtvec at its reset value),
#   +12 starts counted, +16 mcause, +20 mepc, +24 mtval, +28 done marker, +32.. results
    .section .text._start
    .globl _start
_start:
    li   s0, 0x00101F00
    lw   t0, 12(s0)
    addi t0, t0, 1
    sw   t0, 12(s0)
    lw   t0, 8(s0)
    beqz t0, 1f
    la   t0, trap
    csrw mtvec, t0
1:  lw   a0, 0(s0)
    lw   a1, 4(s0)
    beqz a0, op_copy
    addi a0, a0, -1
    beqz a0, op_illegal
    addi a0, a0, -1
    beqz a0, op_load
    addi a0, a0, -1
    beqz a0, op_store
    addi a0, a0, -1
    beqz a0, op_ecall
    addi a0, a0, -1
    beqz a0, op_jump
    ebreak

op_copy:                          # every load and store size on all byte lanes of host memory
    li   t2, 0                    # 32 bytes: byte loads -> rotate-add checksum, byte stores to +32
    li   t3, 0
2:  add  t4, a1, t2
    lbu  t5, 0(t4)
    slli t6, t3, 5
    srli t3, t3, 27
    or   t3, t3, t6
    add  t3, t3, t5
    sb   t5, 32(t4)
    addi t2, t2, 1
    li   t6, 32
    bltu t2, t6, 2b
    sw   t3, 32(s0)
    li   t2, 0                    # halfwords: sum of signed loads, stores to +64
    li   t3, 0
3:  add  t4, a1, t2
    lh   t5, 0(t4)
    add  t3, t3, t5
    sh   t5, 64(t4)
    addi t2, t2, 2
    li   t6, 32
    bltu t2, t6, 3b
    sw   t3, 36(s0)
    li   t2, 0                    # words: xor-add, stores to +96
    li   t3, 0
4:  add  t4, a1, t2
    lw   t5, 0(t4)
    xor  t3, t3, t5
    add  t3, t3, t5
    sw   t5, 96(t4)
    addi t2, t2, 4
    li   t6, 32
    bltu t2, t6, 4b
    sw   t3, 40(s0)
    j    done
op_illegal:
    .word 0xffffffff
    j    done
op_load:
    lw   t0, 0(a1)
    sw   t0, 32(s0)
    j    done
op_store:
    sw   s0, 0(a1)
    fence
    lw   t0, 0(s0)
    j    done
op_ecall:
    ecall
    j    done
op_jump:
    jr   a1
done:
    li   t0, 0x600D
    sw   t0, 28(s0)
    fence
    .word 0x08000073              # mpause: halt, no fault
5:  j    5b

    .balign 4
trap:                             # report the cause, then ebreak: halted = 1 and fault = 1
    csrr t0, mcause
    sw   t0, 16(s0)
    csrr t0, mepc
    sw   t0, 20(s0)
    csrr t0, mtval
    sw   t0, 24(s0)
    fence
    ebreak
6:  j    6b
