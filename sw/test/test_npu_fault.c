// What the CPU sees when the NPU works, faults, or is given a bad address.
//  * loads and stores of every size from the NPU to Croc SRAM, on every byte lane
//  * illegal instruction, failing load, failing store, ecall, ebreak: each must reach the CPU as an
//    interrupt with status = 3 (halted + fault) and the right cause, when the NPU firmware sets mtvec
//  * the same illegal instruction without a handler: the NPU restarts from address 0 and never halts
// Returns 0, or the number of the check that failed.
#include "util.h"
#include "config.h"
#include "npu_probe.h"

#define NPU_BASE       0x21000000u
#define NPU_REG(off)   (*(volatile uint32_t *)(NPU_BASE + (off)))
#define NPU_CSR_RESET  0x200000u
#define NPU_CSR_PC     0x200004u
#define NPU_CSR_STATUS 0x200008u
#define MBOX(i)        NPU_REG(0x101F00u + 4 * (i))
#define IRQ_NPU        20            // first user-domain interrupt
#define BAD_ADDR       0x20000040u   // user domain, error subordinate answers

enum { OP_COPY, OP_ILLEGAL, OP_LOAD, OP_STORE, OP_ECALL, OP_JUMP, OP_EBREAK };
enum { M_OP, M_ADDR, M_TRAP, M_STARTS, M_CAUSE, M_EPC, M_TVAL, M_DONE, M_RES };

static volatile int irqs;
static uint32_t buf[32] __attribute__((aligned(16)));   // 4 x 32 bytes: source, byte copy, half copy, word copy

void croc_interrupt_handler(uint32_t cause) {
    if (cause == IRQ_NPU) irqs++;
    set_interrupt_enable(0, IRQ_NPU);                   // level interrupt: stays up until the next NPU reset
}

static volatile uint32_t bus_errors;
void croc_exception_handler(void) {                     // a failing CPU access: count it and step over it
    uint32_t pc;
    bus_errors++;
    asm volatile("csrr %0, mepc" : "=r"(pc));
    asm volatile("csrw mepc, %0" ::"r"(pc + 4));
}

// run one operation; 1 = the NPU halted and raised the interrupt, 0 = it did not
static int run(int op, uint32_t addr, int trap) {
    NPU_REG(NPU_CSR_RESET) = 1;                         // stop the core first; also drops halted and the interrupt
    for (int i = M_STARTS; i < M_RES + 3; i++) MBOX(i) = 0;
    MBOX(M_OP) = op; MBOX(M_ADDR) = addr; MBOX(M_TRAP) = trap;
    irqs = 0;
    NPU_REG(NPU_CSR_PC) = 0;
    NPU_REG(NPU_CSR_RESET) = 0;
    set_interrupt_enable(1, IRQ_NPU);
    for (int t = 0; t < 400 && !irqs; t++) asm volatile("nop");
    set_interrupt_enable(0, IRQ_NPU);
    return irqs;
}

// expect a trap that stops the NPU: interrupt, halted + fault, cause and faulting address
static int expect(int op, uint32_t addr, uint32_t cause, uint32_t tval) {
    if (run(op, addr, 1) != 1)              return 1;
    if (NPU_REG(NPU_CSR_STATUS) != 3)       return 2;
    if (MBOX(M_CAUSE) != cause)             return 3;
    if (MBOX(M_TVAL) != tval)               return 4;
    if (MBOX(M_DONE) != 0)                  return 5;
    return 0;
}

int main() {
    int r;
    for (int i = 0; i < NPU_PROBE_WORDS; i++) NPU_REG(4 * i) = npu_probe[i];
    set_global_irq_enable(1);

    // 1x: data path, all sizes and lanes, checked against the same arithmetic on the CPU
    for (int i = 0; i < 8; i++) buf[i] = 0x81C2A3E4u + 0x1357ACEBu * i;
    for (int i = 8; i < 32; i++) buf[i] = 0;
    CHECK_ASSERT(10, run(OP_COPY, (uint32_t)buf, 1) == 1);
    CHECK_ASSERT(11, NPU_REG(NPU_CSR_STATUS) == 1 && MBOX(M_DONE) == 0x600D);
    uint32_t b = 0, h = 0, w = 0;
    for (int i = 0; i < 32; i++) b = ((b << 5) | (b >> 27)) + ((uint8_t *)buf)[i];
    for (int i = 0; i < 16; i++) h += ((int16_t *)buf)[i];
    for (int i = 0; i < 8; i++) w = (w ^ buf[i]) + buf[i];
    CHECK_ASSERT(12, MBOX(M_RES) == b);
    CHECK_ASSERT(13, MBOX(M_RES + 1) == h);
    CHECK_ASSERT(14, MBOX(M_RES + 2) == w);
    for (int i = 0; i < 24; i++) CHECK_ASSERT(15 + i / 8, buf[8 + i] == buf[i % 8]);

    // 2x..6x: faults reach the CPU
    if ((r = expect(OP_ILLEGAL, 0, 2, 0xffffffffu)))  return 20 + r;
    if ((r = expect(OP_LOAD, BAD_ADDR, 5, BAD_ADDR)))  return 30 + r;
    if ((r = expect(OP_STORE, BAD_ADDR, 7, BAD_ADDR))) return 40 + r;
    if ((r = expect(OP_ECALL, 0, 11, 0)))              return 50 + r;
    CHECK_ASSERT(60, run(OP_EBREAK, 0, 0) == 1 && NPU_REG(NPU_CSR_STATUS) == 3);
    // a good run after a fault: the fault flag must clear
    CHECK_ASSERT(61, run(OP_LOAD, (uint32_t)buf, 1) == 1 && NPU_REG(NPU_CSR_STATUS) == 1);
    CHECK_ASSERT(62, MBOX(M_RES) == buf[0]);

    // 7x: no handler. The fault is silent: no interrupt, status 0, and the program has started again
    CHECK_ASSERT(70, run(OP_ILLEGAL, 0, 0) == 0);
    CHECK_ASSERT(71, NPU_REG(NPU_CSR_STATUS) == 0);
    CHECK_ASSERT(72, MBOX(M_STARTS) > 1);
    NPU_REG(NPU_CSR_RESET) = 1;

    // 8x: a CPU access to a hole in the NPU window must come back as a bus error, not hang
    CHECK_ASSERT(80, bus_errors == 0);
    (void)NPU_REG(0x300000u);
    CHECK_ASSERT(81, bus_errors == 1);
    NPU_REG(0x300000u) = 1;
    CHECK_ASSERT(82, bus_errors == 2);
    set_global_irq_enable(0);
    return 0;
}
