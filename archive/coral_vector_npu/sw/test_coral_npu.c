// Croc + Google Coral NPU integration test.
// The CVE2 core loads a vector kernel into the NPU's ITCM over the user-domain bus,
// starts it, waits for it to halt, and checks the results the NPU wrote into Croc SRAM.
#include "util.h"
#include "print.h"
#include "uart.h"
#include "config.h"
#include "npu_kernel.h"

#define NPU_BASE     0x21000000u
#define NPU_REG(off) (*(volatile unsigned int *)(NPU_BASE + (off)))
#define NPU_CSR_RESET  0x200000u
#define NPU_CSR_PC     0x200004u
#define NPU_CSR_STATUS 0x200008u
#define NPU_MBOX       0x101F00u
#define N 64

static volatile short res[N];

int main() {
    uart_init();
    printf("Coral NPU test\n");

    // 1. load kernel into ITCM
    for (int i = 0; i < NPU_KERNEL_WORDS; i++) NPU_REG(4 * i) = npu_kernel[i];
    for (int i = 0; i < NPU_KERNEL_WORDS; i++) {
        if (NPU_REG(4 * i) != npu_kernel[i]) { printf("ITCM mismatch\n"); return 1; }
    }
    // 2. mailbox: destination buffer in Croc SRAM and a seed
    int seed = 5;
    NPU_REG(NPU_MBOX + 0) = (unsigned int)res;
    NPU_REG(NPU_MBOX + 4) = seed;
    NPU_REG(NPU_MBOX + 12) = 0;
    // 3. start: PC = 0, pulse reset CSR
    NPU_REG(NPU_CSR_PC) = 0;
    NPU_REG(NPU_CSR_RESET) = 1;
    NPU_REG(NPU_CSR_RESET) = 0;
    // 4. wait for halt
    int t = 0;
    while (!(NPU_REG(NPU_CSR_STATUS) & 1)) { if (++t > 200000) { printf("NPU timeout\n"); return 2; } }
    printf("NPU halted, status %x\n", NPU_REG(NPU_CSR_STATUS));
    // 5. check results against a scalar reference on the CVE2 core
    int errors = 0, dot = 0;
    for (int i = 0; i < N; i++) {
        int a = ((i * 7 + seed) & 0x7f) - 64;
        int b = ((i * 13 + 2 * seed) & 0x7f) - 64;
        dot += a * b;
        if (res[i] != (short)(a + b)) errors++;
    }
    int npu_dot = (int)NPU_REG(NPU_MBOX + 8);
    if (NPU_REG(NPU_MBOX + 12) != 0xC0A1C0DEu) errors += 1000;
    if (npu_dot != dot) errors += 100;
    printf("vadd errors %x, dot npu %x ref %x\n", errors, npu_dot, dot);
    printf(errors ? "CORAL NPU FAIL\n" : "CORAL NPU PASS\n");
    uart_write_flush();
    return errors;
}
