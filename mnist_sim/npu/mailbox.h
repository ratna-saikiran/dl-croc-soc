// Shared between the Croc host program and the NPU program
#pragma once
#include <stdint.h>
#define NPU_LOCAL_MBOX 0x00101F00u   // last 256 bytes of DTCM, NPU view
#define NPU_MAGIC      0xC0A1C0DEu
struct npu_result { int32_t logits[10]; uint32_t cycles[3]; uint32_t digit; uint32_t magic; };
// mailbox: +0 pointer to npu_result in Croc SRAM; +4 expected digit label;
//          +8..+47 expected logits from the reference model (for the bit-exact check)
