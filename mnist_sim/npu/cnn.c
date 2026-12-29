// Quantized MNIST CNN for the scalar Coral NPU (rv32im, 4 KB ITCM, 8 KB DTCM).
//   28x28x1 -> conv 5x5 /2, 8 ch -> conv 3x3 /2, 16 ch -> fully connected -> 10 logits
// int8 weights and activations, int32 accumulators. Also builds natively (-DNATIVE)
// so the same source is the reference model for the full test set.
#include <stdint.h>
#include "cnn_params.h"

#ifdef NATIVE
#define SEC(s)
#define CYC() 0u
#else
#define SEC(s) __attribute__((section(s)))
static inline uint32_t CYC(void) { uint32_t c; asm volatile("csrr %0, mcycle" : "=r"(c)); return c; }
#endif

#include "cnn_weights.h"   // w1 b1 w2 b2 w3 b3, all in DTCM .data

// The image is dead after conv1, so conv2 writes its output over it.
int8_t image[28 * 28] SEC(".image") __attribute__((aligned(4)));
static int8_t fm1[12 * 12 * C1] __attribute__((aligned(4)));
#define fm2 image

static inline __attribute__((always_inline)) int32_t dot(const int8_t *a, const int8_t *b, int n) {
  int32_t s = 0;
  for (; n >= 4; n -= 4, a += 4, b += 4) {   // loads first: avoids load-use stalls
    int a0 = a[0], a1 = a[1], a2 = a[2], a3 = a[3];
    int b0 = b[0], b1 = b[1], b2 = b[2], b3 = b[3];
    s += a0 * b0 + a1 * b1 + a2 * b2 + a3 * b3;
  }
  for (; n > 0; n--) s += *a++ * *b++;
  return s;
}

// scale by m/2^s with rounding, then ReLU and saturate to 0..127
static inline int8_t requant(int32_t acc, int32_t m, int s) {
  int32_t v = (int32_t)(((int64_t)acc * m + ((int64_t)1 << (s - 1))) >> s);
  return v < 0 ? 0 : v > 127 ? 127 : v;
}

static inline __attribute__((always_inline)) void conv(const int8_t *in, int iw, int ic, const int8_t *w, const int32_t *b,
                 int k, int oc, int ow, int32_t m, int s, int8_t *out) {
  for (int y = 0; y < ow; y++)
    for (int x = 0; x < ow; x++) {
      const int8_t *p = in + (2 * y * iw + 2 * x) * ic, *wp = w;
      for (int c = 0; c < oc; c++) {
        int32_t acc = b[c];
        for (int r = 0; r < k; r++, wp += k * ic) acc += dot(p + r * iw * ic, wp, k * ic);
        *out++ = requant(acc, m, s);
      }
    }
}

void cnn_run(int32_t *logits, uint32_t *t) {
  t[0] = CYC();
  conv(image, 28, 1, w1, b1, 5, C1, 12, M1, S1, fm1);
  t[1] = CYC();
  conv(fm1, 12, C1, w2, b2, 3, C2, 5, M2, S2, fm2);
  t[2] = CYC();
  for (int c = 0; c < 10; c++) logits[c] = b3[c] + dot(fm2, w3 + c * 25 * C2, 25 * C2);
  t[3] = CYC();
}

#ifndef NATIVE
#include "mailbox.h"
int main(void) {
  int32_t logits[10]; uint32_t t[4];
  cnn_run(logits, t);
  volatile struct npu_result *r = *(struct npu_result *volatile *)NPU_LOCAL_MBOX;  // in Croc SRAM
  int best = 0;
  for (int c = 0; c < 10; c++) { r->logits[c] = logits[c]; if (logits[c] > logits[best]) best = c; }
  for (int i = 0; i < 3; i++) r->cycles[i] = t[i + 1] - t[i];
  r->digit = best;
  r->magic = NPU_MAGIC;
  return 0;
}
#endif
