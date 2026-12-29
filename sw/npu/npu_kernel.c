// Coral NPU (scalar CoreMini) test kernel: int8 widening add and int8 dot product
#include <stdint.h>
#define N 64
#define MBOX ((volatile uint32_t *)0x00101F00)   // [0]=dst (Croc addr) [1]=seed [2]=dot [3]=magic
static int8_t  a[N], b[N];
static int16_t o[N];

int main(void) {
  int32_t seed = (int32_t)MBOX[1];
  for (int i = 0; i < N; i++) {
    a[i] = (int8_t)(((i * 7 + seed) & 0x7f) - 64);
    b[i] = (int8_t)(((i * 13 + 2 * seed) & 0x7f) - 64);
  }
  int32_t dot = 0;
  for (int i = 0; i < N; i++) {
    o[i] = (int16_t)a[i] + (int16_t)b[i];
    dot += (int32_t)a[i] * (int32_t)b[i];
  }
  volatile int16_t *dst = (volatile int16_t *)MBOX[0];
  for (int i = 0; i < N; i++) dst[i] = o[i];
  MBOX[2] = (uint32_t)dot;
  MBOX[3] = 0xC0A1C0DE;
  return 0;
}
