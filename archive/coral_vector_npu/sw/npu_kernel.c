// Coral NPU test kernel: int8 vector add (widening) and int8 dot product (widening MAC)
#include <riscv_vector.h>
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
  // widening add, vector
  for (int i = 0; i < N;) {
    size_t vl = __riscv_vsetvl_e8m4(N - i);
    vint8m4_t va = __riscv_vle8_v_i8m4(a + i, vl);
    vint8m4_t vb = __riscv_vle8_v_i8m4(b + i, vl);
    __riscv_vse16_v_i16m8(o + i, __riscv_vwadd_vv_i16m8(va, vb, vl), vl);
    i += vl;
  }
  // dot product: widening multiply then widening reduction sum
  int32_t dot = 0;
  for (int i = 0; i < N;) {
    size_t vl = __riscv_vsetvl_e8m2(N - i);
    vint8m2_t va = __riscv_vle8_v_i8m2(a + i, vl);
    vint8m2_t vb = __riscv_vle8_v_i8m2(b + i, vl);
    vint16m4_t p = __riscv_vwmul_vv_i16m4(va, vb, vl);
    vint32m1_t s = __riscv_vwredsum_vs_i16m4_i32m1(p, __riscv_vmv_s_x_i32m1(0, 1), vl);
    dot += __riscv_vmv_x_s_i32m1_i32(s);
    i += vl;
  }
  // results to Croc SRAM through the NPU's AXI master
  volatile int16_t *dst = (volatile int16_t *)MBOX[0];
  for (int i = 0; i < N; i++) dst[i] = o[i];
  MBOX[2] = (uint32_t)dot;
  MBOX[3] = 0xC0A1C0DE;
  return 0;
}
