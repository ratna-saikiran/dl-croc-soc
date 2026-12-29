"""mkhex.py <test image index> <out.hex>: one hex file with host code, NPU code, weights, image, expected logits"""
import sys, numpy as np, os
H=os.path.dirname(os.path.abspath(__file__))+'/'
i=int(sys.argv[1]); g=np.load(H+'golden.npz')
sym={l.split()[2]:int(l.split()[0],16) for l in open(H+'npu/syms.txt')}
N=0x21000000; rd=lambda p:open(H+p,'rb').read()
seg=[(0x10000000,rd('host_cnn.bin')),(N,rd('npu/text.bin')),(N+sym['_data_start'],rd('npu/data.bin')),
     (N+sym['image'],g['x'][i].tobytes()),
     (N+0x101F04,np.array([g['y'][i],*g['logits'][i]],dtype='<i4').tobytes())]
with open(sys.argv[2],'w') as f:
    for a,b in seg:
        b+=b'\0'*(-len(b)%4); f.write('@%08X\n'%a)
        for k in range(0,len(b),16): f.write(' '.join('%02X'%x for x in b[k:k+16])+' \n')
