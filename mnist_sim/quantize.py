"""Quantize the trained CNN to int8 and write C headers + an independent numpy integer model."""
import numpy as np
f=np.load('float.npz'); d=np.load('mnist.npz')
Xt=(d['x_test']>>1).astype(np.int8); Yt=d['y_test'].astype(int)
sx=1/127.; sa1=f['a1']/127; sa2=f['a2']/127
def qw(w): s=np.abs(w).max()/127; return np.clip(np.round(w/s),-127,127).astype(np.int8),s
def mult(r):                       # r = m / 2^s, m a 15-bit integer
    s=0
    while r*2**s<2**14: s+=1
    return int(round(r*2**s)),s
w1,s1=qw(f['w1']);w2,s2=qw(f['w2']);w3,s3=qw(f['w3'])
b1=np.round(f['b1']/(sx*s1)).astype(np.int32);b2=np.round(f['b2']/(sa1*s2)).astype(np.int32);b3=np.round(f['b3']/(sa2*s3)).astype(np.int32)
M1,S1=mult(sx*s1/sa1);M2,S2=mult(sa1*s2/sa2)
o1=w1.transpose(3,0,1,2); o2=w2.transpose(3,0,1,2); o3=w3.T    # [out][ky][kx][in]
def conv(x,w,b,m,s):
    k=w.shape[1]; n=(x.shape[1]-k)//2+1
    p=np.stack([np.stack([x[:,2*i:2*i+k,2*j:2*j+k,:].reshape(len(x),-1) for j in range(n)],1) for i in range(n)],1).astype(np.int64)
    acc=p@w.reshape(len(w),-1).T.astype(np.int64)+b
    return np.clip((acc*m+(1<<(s-1)))>>s,0,127)
def model(x):
    a=conv(conv(x[...,None],o1,b1,M1,S1),o2,b2,M2,S2)
    return a.reshape(len(x),-1)@o3.T.astype(np.int64)+b3
L=np.concatenate([model(Xt[i:i+1000]) for i in range(0,10000,1000)])
print('int8 test accuracy (numpy model): %.4f'%(L.argmax(1)==Yt).mean())
np.savez('golden.npz',logits=L.astype(np.int32),x=Xt,y=Yt)
def arr(t,n,a): return '%s %s[%d] SEC(".data") __attribute__((aligned(4))) = {%s};\n'%(t,n,a.size,','.join(map(str,a.ravel())))
open('npu/cnn_params.h','w').write('#define C1 %d\n#define C2 %d\n#define M1 %d\n#define S1 %d\n#define M2 %d\n#define S2 %d\n'%(len(b1),len(b2),M1,S1,M2,S2))
open('npu/cnn_weights.h','w').write(''.join(arr('const int8_t' if t=='b' else 'const int32_t',n,a) for t,n,a in [('b','w1',o1),('i','b1',b1),('b','w2',o2),('i','b2',b2),('b','w3',o3),('i','b3',b3)]))
Xt.tofile('x.bin'); L.astype(np.int32).tofile('l.bin')
print('parameters',sum(a.size for a in (w1,w2,w3,b1,b2,b3)))
