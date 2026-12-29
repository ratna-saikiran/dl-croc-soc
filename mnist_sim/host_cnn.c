// Croc host program: start the CNN on the Coral NPU, wait, check and print the result.
// Weights, image and NPU code are preloaded over JTAG into the NPU memories.
#include "util.h"
#include "print.h"
#include "uart.h"
#include "mailbox.h"

#define NPU_BASE     0x21000000u
#define NPU_REG(off) (*(volatile uint32_t *)(NPU_BASE + (off)))
#define CSR_RESET    0x200000u
#define CSR_PC       0x200004u
#define CSR_STATUS   0x200008u

static volatile struct npu_result res;

static void print_dec(uint32_t v) {
    static const uint32_t p[] = {100000000, 10000000, 1000000, 100000, 10000, 1000, 100, 10, 1};
    int on = 0;
    for (int i = 0; i < 9; i++) {
        char d = '0';
        while (v >= p[i]) { v -= p[i]; d++; }
        if (d != '0' || on || i == 8) { putchar(d); on = 1; }
    }
}

int main(void) {
    uart_init();
    res.magic = 0;
    NPU_REG(NPU_LOCAL_MBOX) = (uint32_t)&res;
    uint32_t t0 = get_mcycle();
    NPU_REG(CSR_PC) = 0;
    NPU_REG(CSR_RESET) = 1;     // clock on, still in reset
    NPU_REG(CSR_RESET) = 0;     // go
    uint32_t t;
    while (!(NPU_REG(CSR_STATUS) & 1))
        if ((uint32_t)get_mcycle() - t0 > 4000000u) { printf("NPU timeout\n"); uart_write_flush(); return 2; }
    t = (uint32_t)get_mcycle() - t0;

    int bad = res.magic != NPU_MAGIC;
    for (int i = 0; i < 10; i++)
        if (res.logits[i] != (int32_t)NPU_REG(NPU_LOCAL_MBOX + 8 + 4 * i)) bad++;
    uint32_t label = NPU_REG(NPU_LOCAL_MBOX + 4);
    printf("digit %x label %x\ncycles", res.digit, label);
    for (int i = 0; i < 3; i++) { putchar(' '); print_dec(res.cycles[i]); }
    printf(" total ");
    print_dec(t);
    printf(bad ? "\nLOGITS MISMATCH\n" : "\nLOGITS OK\n");
    uart_write_flush();
    return bad;
}
