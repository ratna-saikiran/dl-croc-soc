import numpy as np, jax, jax.numpy as jnp, time
d=np.load('mnist.npz')   # storage.googleapis.com/tensorflow/tf-keras-datasets/mnist.npz
q=lambda x:(x>>1).astype(np.float32)/127.   # same 7-bit input the NPU sees
X,Y,Xt,Yt=q(d['x_train']),d['y_train'].astype(int),q(d['x_test']),d['y_test'].astype(int)
C1,C2=8,16
def init(k):
    k=jax.random.split(k,3); he=lambda k,s,f:jax.random.normal(k,s)*np.sqrt(2/f)
    return dict(w1=he(k[0],(5,5,1,C1),25),b1=jnp.zeros(C1),w2=he(k[1],(3,3,C1,C2),9*C1),b2=jnp.zeros(C2),
                w3=he(k[2],(25*C2,10),25*C2),b3=jnp.zeros(10))
def conv(x,w): return jax.lax.conv_general_dilated(x,w,(2,2),'VALID',dimension_numbers=('NHWC','HWIO','NHWC'))
def acts(p,x):
    a1=jax.nn.relu(conv(x[...,None],p['w1'])+p['b1']); a2=jax.nn.relu(conv(a1,p['w2'])+p['b2'])
    return a1,a2,a2.reshape(len(x),-1)@p['w3']+p['b3']
def loss(p,x,y): return -jnp.mean(jax.nn.log_softmax(acts(p,x)[2])[jnp.arange(len(y)),y])
E_=12;B=128;N=len(X)//B
@jax.jit
def step(p,m,v,t,x,y):
    g=jax.grad(loss)(p,x,y); lr=2e-3*0.5*(1+jnp.cos(jnp.pi*t/(E_*N)))
    tm=jax.tree_util.tree_map
    m=tm(lambda a,b:.9*a+.1*b,m,g); v=tm(lambda a,b:.999*a+.001*b*b,v,g)
    p=tm(lambda p,m,v:p-lr*(m/(1-.9**(t+1)))/(jnp.sqrt(v/(1-.999**(t+1)))+1e-8),p,m,v); return p,m,v
p=init(jax.random.PRNGKey(0)); m=v=jax.tree_util.tree_map(jnp.zeros_like,p); t=0; r=np.random.default_rng(0)
f=jax.jit(lambda p,x:acts(p,x)[2])
for e in range(E_):
    o=r.permutation(len(X)); s=time.time()
    for i in range(N):
        j=o[i*B:(i+1)*B]; p,m,v=step(p,m,v,t,X[j],Y[j]); t+=1
    print(e,'float test acc',(np.argmax(f(p,Xt),1)==Yt).mean(),round(time.time()-s,1),'s',flush=True)
a1,a2,_=jax.jit(acts)(p,X[:4000])
np.savez('float.npz',a1=np.percentile(a1,99.95),a2=np.percentile(a2,99.95),**{k:np.array(x) for k,x in p.items()})
