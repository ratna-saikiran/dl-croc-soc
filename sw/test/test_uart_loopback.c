// UART loopback: what is sent must come back, for every bit pattern class, for several word formats, in order.
// Unlike the loopback step in test_uart.c this fails when nothing is received.
#include "util.h"
#include "uart.h"
#include "config.h"

static const uint8_t pat[] = {0x00, 0xFF, 0x55, 0xAA, 0x01, 0x80, 0x7E, 0xC3};

static int recv(void) {
    for (int t = 0; t < 20000; t++) if (uart_read_ready()) return uart_read();
    return -1;
}

int main() {
    uart_init();
    *reg8(UART_BASE_ADDR, UART_LINE_CONTROL_REG_OFFSET) = 0x83;    // divisor 2: the fastest this UART accepts (1 turns it off)
    *reg8(UART_BASE_ADDR, UART_DLAB_LSB_REG_OFFSET)     = 2;
    *reg8(UART_BASE_ADDR, UART_DLAB_MSB_REG_OFFSET)     = 0;
    *reg8(UART_BASE_ADDR, UART_LINE_CONTROL_REG_OFFSET) = 0x03;
    uart_loopback_enable();
    // 1x-3x: 8N1, 8E1, 7O2, one byte at a time
    static const uint8_t fmt[] = {0x03, 0x1B, 0x0E};
    for (int f = 0; f < 3; f++) {
        *reg8(UART_BASE_ADDR, UART_LINE_CONTROL_REG_OFFSET) = fmt[f];
        for (unsigned i = 0; i < sizeof(pat); i++) {
            uart_write(pat[i]);
            int r = recv();
            CHECK_ASSERT(10 * (f + 1), r >= 0);
            CHECK_ASSERT(10 * (f + 1) + 1, r == (pat[i] & (f == 2 ? 0x7F : 0xFF)));
            CHECK_ASSERT(10 * (f + 1) + 2, (*reg8(UART_BASE_ADDR, UART_LINE_STATUS_REG_OFFSET) & 0x1E) == 0);
        }
    }
    // 40: a burst through the FIFO keeps its order
    *reg8(UART_BASE_ADDR, UART_LINE_CONTROL_REG_OFFSET) = 0x03;
    for (unsigned i = 0; i < sizeof(pat); i++) uart_write(pat[i]);
    for (unsigned i = 0; i < sizeof(pat); i++) CHECK_ASSERT(40, recv() == pat[i]);
    uart_loopback_disable();
    return 0;
}
