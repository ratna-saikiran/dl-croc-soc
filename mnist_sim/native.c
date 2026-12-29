// Runs the NPU's own C source on all 10,000 test images and compares with the numpy model
#include <stdio.h>
#include <string.h>
#include "npu/cnn.c"
int main(void){ FILE*x=fopen("x.bin","rb"),*l=fopen("l.bin","rb"); int bad=0,n=0; int32_t g[10],o[10]; uint32_t t[4];
 while(fread(image,1,784,x)==784&&fread(g,4,10,l)==10){cnn_run(o,t); bad+=memcmp(g,o,40)!=0; n++;}
 printf("images %d, C vs numpy logit mismatches %d\n",n,bad); return bad; }
